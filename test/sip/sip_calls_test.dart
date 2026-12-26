// Настоящий движок (SipEngine): машина состояний одного и двух звонков. Сети и АТС нет — вместо библиотеки
// звонков стоит подделка (test/support/sip), тест сам присылает события «от АТС» и смотрит, что движок
// показал приложению (call, other, failures) и что попросил у библиотеки (ответить, удержать, положить трубку).
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sado/sip/call_engine.dart';
import 'package:sado/sip/models/audio_route.dart';
import 'package:sado/sip/models/call_failure.dart';
import 'package:sado/sip/models/call_info.dart';
import 'package:sado/sip/models/link_status.dart';
import 'package:sado/sip/real/sip_media.dart';
import 'package:sip_ua/sip_ua.dart' as sip;

import '../support/sip/engine_rig.dart';
import '../support/sip/fake_sip.dart';

void main() {
  group('исходящий звонок', () {
    engineTest('проходит стадии: вызов → разговор → конец', (tester, rig) async {
      await rig.online();

      rig.engine.dial('1002', name: 'Склад');
      // Экран вызова появляется сразу, до ответа сети.
      expect(rig.call?.phase, CallPhase.outgoing);
      expect(rig.call?.number, '1002');
      expect(rig.call?.name, 'Склад');
      expect(rig.call?.incoming, isFalse);
      expect(rig.call?.since, isNull);

      await tester.pump();
      expect(rig.helper.dials.single.target, '1002');
      expect(rig.helper.dials.single.voiceOnly, isTrue, reason: 'обычный звонок — без видео');

      final call = rig.helper.outgoing();
      rig.helper.callEvent(call, sip.CallStateEnum.CONNECTING);
      rig.helper.callEvent(call, sip.CallStateEnum.PROGRESS, originator: sip.Originator.remote);
      expect(rig.call?.phase, CallPhase.outgoing, reason: 'пока идут гудки, это всё ещё вызов');

      rig.helper.callEvent(call, sip.CallStateEnum.ACCEPTED);
      expect(rig.call?.phase, CallPhase.active);
      final since = rig.call?.since;
      expect(since, isNotNull, reason: 'таймер разговора пошёл');
      rig.helper.callEvent(call, sip.CallStateEnum.CONFIRMED);
      expect(rig.call?.since, since, reason: 'подтверждение не запускает таймер заново');

      rig.engine.hangUp();
      expect(call.log, contains('terminate'));
      expect(rig.call, isNotNull, reason: 'экран уходит, когда библиотека подтвердит конец');
      rig.helper.end(call, originator: sip.Originator.local);
      expect(rig.call, isNull);
      expect(rig.engine.routes.value, isEmpty, reason: 'список устройств звука после звонка не нужен');
      await tester.pump();
      expect(rig.failures, isEmpty);
    });

    for (final (typed, target) in [
      ('+998 90 123 45 67', '+998901234567'),
      ('+998 (90) 123-45-67', '+998901234567'),
      ('(90) 123-45-67', '901234567'),
      ('*55', '*55'),
      ('**12', '**12'),
      ('reception', 'reception'),
    ]) {
      engineTest('в номере остаётся только то, что может быть номером: «$typed» → «$target»', (tester, rig) async {
        await rig.online();
        rig.engine.dial(typed);
        await tester.pump();
        expect(rig.helper.dials.single.target, target);
        expect(rig.call?.number, typed, reason: 'на экране — номер, как его набрали');
      });
    }

    engineTest('пустой номер и набор во время звонка ничего не делают', (tester, rig) async {
      await rig.online();
      rig.engine.dial(' @ ');
      await tester.pump();
      expect(rig.call, isNull);
      expect(rig.helper.dials, isEmpty);

      await rig.talkOut(tester);
      rig.engine.dial('1003');
      await tester.pump();
      expect(rig.call?.number, '1002');
      expect(rig.helper.dials, hasLength(1));
    });

    engineTest('библиотека не начала вызов (соединение только что пропало) — «нет связи»', (tester, rig) async {
      await rig.online();
      rig.helper.online = false;
      rig.engine.dial('1002');
      await tester.pump();
      expect(rig.call, isNull);
      expect(rig.failures, [CallFailure.offline]);
    });

    engineTest('сокет оборвался, пока открывалась камера, — вызов не начался: «нет связи», 10 секунд не ждём', (
      tester,
      rig,
    ) async {
      await rig.online();
      rig.camera.slow = true;
      rig.engine.dial('1002', video: true);
      await tester.pump();
      rig.helper.transport(sip.TransportStateEnum.DISCONNECTED);

      // Как helper.call() в sip_ua: без сокета библиотека вызов не начинает и отвечает false.
      rig.camera.finishOpening();
      await tester.pump();
      expect(rig.helper.dials, isEmpty);
      expect(rig.call, isNull);
      expect(rig.failures, [CallFailure.offline]);
    });

    engineTest('библиотека упала при начале вызова — экран убран, сбой показан', (tester, rig) async {
      await rig.online();
      rig.helper.callError = StateError('упала');
      rig.engine.dial('1002');
      await tester.pump();
      expect(rig.call, isNull);
      expect(rig.failures, [CallFailure.other]);
    });

    for (final (cause, code, expected) in [
      ('Busy', 486, CallFailure.busy),
      ('Rejected', 603, CallFailure.rejected),
      ('No Answer', 408, CallFailure.noAnswer),
      ('Unavailable', 480, CallFailure.unavailable),
    ]) {
      engineTest('собеседник: «$cause» — звонок убран, причина ${expected.name}', (tester, rig) async {
        await rig.online();
        rig.engine.dial('1002');
        await tester.pump();
        final call = rig.helper.outgoing();
        rig.helper.fail(call, cause: cause, code: code);
        await tester.pump();
        expect(rig.call, isNull);
        expect(rig.failures, [expected]);
      });
    }

    engineTest('сами отменили вызов — сбоя «для показа» нет', (tester, rig) async {
      await rig.online();
      rig.engine.dial('1002');
      await tester.pump();
      final call = rig.helper.outgoing();
      rig.engine.hangUp();
      rig.helper.fail(call, cause: 'Canceled', originator: sip.Originator.local);
      await tester.pump();
      expect(rig.call, isNull);
      expect(rig.failures, isEmpty);
    });

    engineTest('трубку удаётся положить, даже если остановка звука сорвалась или встретила пустой поток', (
      tester,
      rig,
    ) async {
      await rig.online();
      // В sip_ua готовая «положить трубку» в обоих случаях до завершения звонка не доходит — движок завершает сам.
      final broken = await rig.talkOut(tester);
      broken.peerConnection = FakePeerConnection()..streamsThrow = true;
      rig.engine.hangUp();
      expect(broken.log, ['terminate']);
      await tester.pump();
      expect(rig.call, isNull);

      final holey = await rig.talkOut(tester, '1003');
      final mic = FakeMediaStream('mic', video: false);
      final voice = FakeMediaStream('voice', video: false);
      holey.peerConnection = FakePeerConnection()
        ..local = [null, mic]
        ..remote = [voice];
      rig.engine.hangUp();
      expect(holey.log, ['terminate']);
      expect(mic.audio.stopped, isTrue, reason: 'дорожки останавливаем сами, пустой поток пропускаем');
      expect(voice.audio.stopped, isTrue);
      await tester.pump();
      expect(rig.call, isNull);
    });

    engineTest('звонок в библиотеке уже завершён, а событие о конце не дошло — «Завершить» всё равно убирает экран', (
      tester,
      rig,
    ) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      legs.held.log.clear();
      legs.current.session.ended = true;

      rig.engine.hangUp();
      expect(legs.current.log, isNot(contains('terminate')), reason: 'класть трубку уже не на чем');
      // Как при обычном конце текущего звонка: удержанный возвращается в разговор.
      expect(rig.call?.number, '1002');
      expect(rig.call?.held, isFalse);
      expect(legs.held.log, ['unhold']);
      expect(rig.other, isNull);
    });

    engineTest('у каждого исходящего свой номер звонка — и при повторном наборе', (tester, rig) async {
      await rig.online();
      rig.engine.dial('1002');
      final first = rig.call!.id;
      expect(first, isNot(0), reason: 'ноль — это «номер не выдан»');
      rig.engine.hangUp();

      // Тот же номер набрали снова — для системы звонков телефона это уже другой звонок.
      rig.engine.dial('1002');
      final second = rig.call!.id;
      expect(second, isNot(first));
      await tester.pump();
      rig.helper.fail(rig.helper.outgoing(), cause: 'Busy', code: 486);

      rig.helper.incoming('1001');
      expect({first, second, rig.call!.id}, hasLength(3), reason: 'входящие и исходящие считаются вместе');
    });

    for (final (stage, incoming, prepare, expected) in <(String, bool, void Function(Rig, FakeCall), String)>[
      ('набор (сеть ещё не ответила)', false, (rig, call) {}, 'terminate'),
      ('звонит', false, (rig, call) => rig.helper.callEvent(call, sip.CallStateEnum.PROGRESS), 'terminate'),
      ('разговор', false, (rig, call) => rig.helper.confirm(call), 'terminate'),
      (
        'удержание',
        false,
        (rig, call) {
          rig.helper.confirm(call);
          rig.engine.setHeld(true);
          call.log.clear();
        },
        'terminate',
      ),
      ('входящий до ответа', true, (rig, call) {}, 'terminate:603'),
    ]) {
      engineTest('«Завершить» — ровно одно завершение: $stage', (tester, rig) async {
        await rig.online();
        final FakeCall call;
        if (incoming) {
          call = rig.helper.incoming('1001');
        } else {
          rig.engine.dial('1002');
          await tester.pump();
          call = rig.helper.outgoing();
        }
        prepare(rig, call);

        rig.engine.hangUp();
        // В соединённом разговоре библиотека объявляет звонок завершённым не сразу — даём ей на это время.
        await tester.pump();
        expect(call.log, [expected], reason: 'второе завершение — это второй BYE на АТС');
        expect(rig.call, isNull);
        expect(rig.failures, isEmpty);
      });
    }

    engineTest('пропала сеть, пока шёл вызов, — человек видит «нет связи», а не молча пропавший экран', (
      tester,
      rig,
    ) async {
      await rig.online();
      // Соединение с сервером оборвалось (код 500) или сервер не ответил на вызов за 32 секунды (408):
      // библиотека отменяет вызов сама — «Canceled» от нашего имени.
      for (final timeout in [false, true]) {
        rig.engine.dial('1002');
        await tester.pump();
        rig.helper.lostNetwork(rig.helper.outgoing(), timeout: timeout);
        await tester.pump();
        expect(rig.call, isNull);
      }
      expect(rig.failures, [CallFailure.offline, CallFailure.offline]);

      // Своя отмена приходит той же причиной, но с кодом 100 — это не сбой.
      rig.engine.dial('1002');
      await tester.pump();
      final mine = rig.helper.outgoing();
      rig.engine.hangUp();
      await tester.pump();
      expect(mine.log, ['terminate']);
      expect(rig.call, isNull);
      expect(rig.failures, hasLength(2));
    });

    engineTest('разговор оборвался по сбою — человек узнаёт почему; обычный конец — без сообщения', (
      tester,
      rig,
    ) async {
      await rig.online();
      // Пропала сеть посреди обмена с АТС.
      rig.helper.lostNetwork(await rig.talkOut(tester));
      await tester.pump();
      expect(rig.call, isNull);
      expect(rig.failures, [CallFailure.offline]);

      // Звук перестал доходить — библиотека кладёт трубку сама.
      rig.helper.end(await rig.talkOut(tester), originator: sip.Originator.local, cause: 'RTP Timeout', code: 408);
      await tester.pump();
      expect(rig.failures, [CallFailure.offline, CallFailure.offline]);

      // Не удалось удержать — библиотека завершила разговор.
      rig.helper.end(await rig.talkOut(tester), originator: sip.Originator.local, cause: 'WebRTC Error', code: 500);
      await tester.pump();
      expect(rig.failures, [CallFailure.offline, CallFailure.offline, CallFailure.other]);

      // Собеседник положил трубку; мы положили трубку.
      rig.helper.end(await rig.talkOut(tester));
      await tester.pump();
      final mine = await rig.talkOut(tester);
      rig.engine.hangUp();
      await tester.pump();
      expect(mine.log, ['terminate']);
      expect(rig.call, isNull);
      expect(rig.failures, hasLength(3), reason: 'обычный конец разговора — не сбой');
    });
  });

  group('входящий звонок', () {
    engineTest('показывается с номером и именем, ответ — только звуком', (tester, rig) async {
      await rig.online();
      final call = rig.helper.incoming('1001', name: 'Алишер');
      expect(rig.call?.phase, CallPhase.incoming);
      expect(rig.call?.number, '1001');
      expect(rig.call?.name, 'Алишер');
      expect(rig.call?.incoming, isTrue);
      expect(rig.call?.video, isFalse);

      rig.engine.accept();
      expect(call.log, ['answer']);
      expect(call.answers.single.$1['voiceonly'], isTrue);
      expect(call.answers.single.$2, isNull, reason: 'камеру не открывали');
      expect(rig.call?.phase, CallPhase.incoming, reason: 'разговор начнётся, когда АТС подтвердит ответ');

      rig.helper.confirm(call);
      expect(rig.call?.phase, CallPhase.active);
      expect(rig.call?.incoming, isTrue, reason: 'входящий остаётся входящим и в разговоре');
      expect(rig.call?.since, isNotNull);
      await tester.pump();
    });

    engineTest('без номера («anonymous») — пустой номер; имя, равное номеру, не показываем', (tester, rig) async {
      await rig.online();
      final hidden = rig.helper.incoming('Anonymous', name: 'anonymous');
      expect(rig.call?.number, '');
      expect(rig.call?.name, isNull);
      rig.helper.fail(hidden, cause: 'Canceled');

      rig.helper.incoming('1001', name: '1001');
      expect(rig.call?.number, '1001');
      expect(rig.call?.name, isNull);
    });

    engineTest('у каждого входящего свой номер звонка', (tester, rig) async {
      await rig.online();
      final first = rig.helper.incoming('1001');
      final id = rig.call!.id;
      rig.helper.fail(first, cause: 'Canceled');
      rig.helper.incoming('1001');
      expect(rig.call!.id, isNot(id));
    });

    engineTest('«Отклонить» отвечает 603, «Не беспокоить» — 486', (tester, rig) async {
      await rig.online();
      final declined = rig.helper.incoming('1001');
      rig.engine.hangUp();
      expect(declined.log.first, 'terminate:603');
      rig.helper.fail(declined, cause: 'Rejected', code: 603, originator: sip.Originator.local);
      expect(rig.call, isNull);

      final busy = rig.helper.incoming('1001');
      rig.engine.reject();
      expect(busy.log.first, 'terminate:486');
      await tester.pump();
      expect(rig.failures, isEmpty, reason: 'свой отказ — не сбой');
    });

    engineTest('«Не беспокоить» действует только на неотвеченный входящий', (tester, rig) async {
      await rig.online();
      final call = await rig.talkIn(tester);
      rig.engine.reject();
      expect(call.log, ['answer']);
      expect(rig.call?.phase, CallPhase.active);
    });

    engineTest('звонящий не дождался ответа — экран убран без сообщения о сбое', (tester, rig) async {
      await rig.online();
      final call = rig.helper.incoming('1001');
      rig.helper.fail(call, cause: 'Canceled');
      await tester.pump();
      expect(rig.call, isNull);
      expect(rig.failures, isEmpty);
    });

    engineTest('ответили, а звук на телефоне не собрался (сбой WebRTC) — человек видит причину, а не пустой экран', (
      tester,
      rig,
    ) async {
      await rig.online();
      final call = rig.helper.incoming('1001');
      rig.engine.accept();
      // rtc_session.dart, answer(): «SetRemoteDescription(offer) failed» — сбой на нашей стороне, от имени системы.
      rig.helper.fail(call, cause: 'WebRTC Error', code: 488, originator: sip.Originator.system);
      await tester.pump();
      expect(rig.call, isNull);
      expect(rig.failures, [CallFailure.other]);
    });

    engineTest('входящий, на который не ответили, о сбое не сообщает; отказ в микрофоне — сообщает', (
      tester,
      rig,
    ) async {
      await rig.online();
      // Так библиотека сообщает о неотвеченном входящем (rtc_session.dart): звонящий передумал (CANCEL), не ответили
      // вовремя, истёк срок приглашения.
      for (final (cause, code, originator) in [
        ('Canceled', 487, sip.Originator.remote),
        ('No Answer', 408, sip.Originator.local),
        ('Expires', 487, sip.Originator.local),
      ]) {
        final missed = rig.helper.incoming('1001');
        rig.helper.fail(missed, cause: cause, code: code, originator: originator);
        await tester.pump();
        expect(rig.call, isNull);
        expect(rig.failures, isEmpty, reason: cause);
      }

      final noMic = rig.helper.incoming('1001');
      rig.engine.accept();
      rig.helper.fail(noMic, cause: 'User Denied Media Access', code: 480, originator: sip.Originator.local);
      await tester.pump();
      expect(rig.failures, [CallFailure.micDenied]);
    });

    engineTest('ответили, а ответ не ушёл — пропала сеть: человек видит «нет связи»', (tester, rig) async {
      await rig.online();
      final call = rig.helper.incoming('1001');
      rig.engine.accept();
      rig.helper.lostNetwork(call);
      await tester.pump();
      expect(rig.call, isNull);
      expect(rig.failures, [CallFailure.offline]);
    });

    engineTest('второе «Ответить», пока АТС ещё не подтвердила первый ответ, ничего не делает', (tester, rig) async {
      await rig.online();
      final call = rig.helper.incoming('1001');
      rig.engine.accept();
      expect(rig.call?.phase, CallPhase.incoming, reason: 'подтверждения АТС ещё нет');
      // Библиотека на повторный ответ бросает ошибку, которую не поймать (подделка — тоже).
      rig.engine.accept();
      expect(call.log, ['answer']);

      rig.helper.confirm(call);
      expect(rig.call?.phase, CallPhase.active);
      await tester.pump();
    });

    engineTest('на следующий звонок после отвеченного и сорвавшегося ответить можно', (tester, rig) async {
      await rig.online();
      final lost = rig.helper.incoming('1001');
      rig.engine.accept();
      // Звонящий положил трубку раньше, чем АТС подтвердила ответ.
      rig.helper.fail(lost, cause: 'Canceled');
      expect(rig.call, isNull);

      final next = rig.helper.incoming('1001');
      rig.engine.accept();
      expect(next.log, ['answer']);
      await tester.pump();
    });

    engineTest('повторное «Ответить» и «Ответить» без входящего ничего не ломают', (tester, rig) async {
      await rig.online();
      rig.engine.accept();
      final call = await rig.talkIn(tester);
      rig.engine.accept();
      expect(call.log, ['answer'], reason: 'на уже принятый звонок второй раз не отвечаем');
    });

    engineTest('входящий, пока мы сами звоним, получает «занято»', (tester, rig) async {
      await rig.online();
      rig.engine.dial('1002');
      await tester.pump();
      // Библиотека наш вызов ещё не создала — входящий успел раньше.
      final early = rig.helper.incoming('1001');
      expect(early.log.first, 'terminate:486');
      expect(rig.call?.number, '1002');

      rig.helper.outgoing();
      final late = rig.helper.incoming('1003');
      expect(late.log.first, 'terminate:486');
      expect(rig.call?.number, '1002');
      expect(rig.other, isNull);
    });

    engineTest('второй входящий, пока на первый не ответили, получает «занято»', (tester, rig) async {
      await rig.online();
      rig.helper.incoming('1001');
      final second = rig.helper.incoming('1005');
      expect(second.log.first, 'terminate:486');
      expect(rig.other, isNull);
      expect(rig.call?.number, '1001');
    });
  });

  group('второй звонок во время разговора', () {
    engineTest('ждёт ответа рядом с текущим, текущий не трогается', (tester, rig) async {
      await rig.online();
      final first = await rig.talkOut(tester);
      final before = rig.call;

      final second = rig.helper.incoming('1005', name: 'Склад');
      expect(rig.other?.phase, CallPhase.incoming);
      expect(rig.other?.number, '1005');
      expect(rig.other?.name, 'Склад');
      expect(rig.other?.id, isNot(before!.id));
      expect(rig.call, before);
      expect(first.log, isEmpty);
      expect(second.log, isEmpty, reason: 'не отвечаем и не отклоняем, пока человек не решил');
    });

    engineTest('видео у второго звонка не предлагаем, даже если оно разрешено', (tester, rig) async {
      rig.engine.videoAllowed = true;
      await rig.online();
      await rig.talkOut(tester);
      rig.helper.incoming('1005', video: true);
      expect(rig.other?.video, isFalse);
    });

    engineTest('третий звонок получает «занято»', (tester, rig) async {
      await rig.online();
      await rig.talkOut(tester);
      rig.helper.incoming('1005');
      final third = rig.helper.incoming('1006');
      expect(third.log.first, 'terminate:486');
      expect(rig.other?.number, '1005');
    });

    engineTest('ожидающий не дождался — пропадает, разговор продолжается', (tester, rig) async {
      await rig.online();
      await rig.talkOut(tester);
      final before = rig.call;
      final second = rig.helper.incoming('1005');
      rig.helper.fail(second, cause: 'Canceled');
      await tester.pump();
      expect(rig.other, isNull);
      expect(rig.call, before);
      expect(rig.failures, isEmpty);
    });

    engineTest('«Отклонить» второй — 603, «занято» — 486; текущий не трогаем', (tester, rig) async {
      await rig.online();
      final first = await rig.talkOut(tester);
      final declined = rig.helper.incoming('1005');
      rig.engine.rejectOther();
      expect(declined.log.first, 'terminate:603');
      rig.helper.fail(declined, cause: 'Rejected', originator: sip.Originator.local);
      expect(rig.other, isNull);

      final busy = rig.helper.incoming('1006');
      rig.engine.rejectOther(busy: true);
      expect(busy.log.first, 'terminate:486');
      expect(first.log, isEmpty);
      expect(rig.call?.number, '1002');
    });

    engineTest('удержанный второй отклонить нельзя', (tester, rig) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      final before = legs.held.log.length;
      rig.engine.rejectOther();
      expect(legs.held.log, hasLength(before));
      expect(rig.other, isNotNull);
    });

    engineTest('текущий закончился — ожидающий становится обычным входящим', (tester, rig) async {
      await rig.online();
      final first = await rig.talkOut(tester);
      final second = rig.helper.incoming('1005');
      final waiting = rig.other!;
      rig.timeline.clear();

      rig.helper.end(first);
      expect(rig.call?.phase, CallPhase.incoming);
      expect(rig.call?.id, waiting.id);
      expect(rig.other, isNull);
      expect(second.log, isEmpty, reason: 'сам на него не отвечаем');
      // Живой звонок ни на миг не пропадает из обоих полей сразу: сначала call, потом other.
      expect(rig.timeline.every((s) => s.$1 != null || s.$2 != null), isTrue);
      expect(rig.timeline.first.$1?.id, waiting.id);

      // Дальше — как обычный входящий.
      rig.engine.accept();
      expect(second.log, ['answer']);
    });
  });

  group('acceptOther: ответ на второй звонок', () {
    engineTest('первый уходит на удержание, второй становится текущим', (tester, rig) async {
      await rig.online();
      final first = await rig.talkOut(tester);
      final firstInfo = rig.call!;
      final second = rig.helper.incoming('1005');
      final secondInfo = rig.other!;
      rig.timeline.clear();

      rig.engine.acceptOther();
      expect(first.log, ['hold']);
      expect(second.log, ['answer']);
      expect(second.answers.single.$1['voiceonly'], isTrue);
      expect(rig.call?.id, secondInfo.id);
      expect(rig.call?.phase, CallPhase.active);
      expect(rig.call?.since, isNull, reason: 'таймер пойдёт, когда звонок соединится');
      expect(rig.other?.id, firstInfo.id);
      expect(rig.other?.held, isTrue);
      expect(rig.other?.since, firstInfo.since, reason: 'таймер первого разговора не сбрасывается');
      expect(rig.timeline.every((s) => s.$1 != null), isTrue);

      rig.helper.confirm(second);
      expect(rig.call?.since, isNotNull);
      await tester.pump();
    });

    engineTest('звук второго идёт туда же, куда шёл первый', (tester, rig) async {
      await rig.online();
      await rig.talkOut(tester);
      rig.engine.setSpeaker(true);
      await tester.pump();
      expect(rig.call?.route, AudioKind.speaker);
      final second = rig.helper.incoming('1005');

      rig.engine.acceptOther();
      expect(rig.call?.route, AudioKind.speaker);
      rig.helper.confirm(second);
      await tester.pump();
      expect(rig.call?.route, AudioKind.speaker);
    });

    engineTest('не удалось удержать первый — на второй не отвечаем вовсе', (tester, rig) async {
      await rig.online();
      final first = await rig.talkOut(tester);
      final before = rig.call;
      final second = rig.helper.incoming('1005');
      first.session.holdOk = false;

      rig.engine.acceptOther();
      expect(second.log, isEmpty, reason: 'иначе оба разговора шли бы вживую');
      expect(rig.call, before);
      expect(rig.other?.phase, CallPhase.incoming);

      // Движок несколько секунд пробует снова; так и не вышло — человек узнаёт о сбое, второй звонит дальше.
      await tester.pump(const Duration(seconds: 6));
      expect(second.log, isEmpty);
      expect(rig.other?.phase, CallPhase.incoming);
      expect(rig.failures, [CallFailure.other]);
    });

    engineTest('по первому ещё идёт обмен с АТС — движок пробует снова и отвечает на второй', (tester, rig) async {
      await rig.online();
      final first = await rig.talkOut(tester);
      final second = rig.helper.incoming('1005');
      // АТС ещё не ответила на прошлый обмен по первому звонку — удерживать библиотека пока не даёт.
      first.session.reofferPending = true;

      rig.engine.acceptOther();
      expect(first.log, isEmpty);
      expect(second.log, isEmpty);
      expect(rig.other?.phase, CallPhase.incoming);

      first.session.answerReoffer();
      await tester.pump(const Duration(milliseconds: 500));
      expect(first.log, ['hold']);
      expect(second.log, ['answer']);
      expect(rig.call?.number, '1005');
      expect(rig.other?.held, isTrue);
      expect(rig.failures, isEmpty);
    });

    engineTest('пока движок пробовал удержать первый, второй сдался — на следующий входящий не отвечаем', (
      tester,
      rig,
    ) async {
      await rig.online();
      final first = await rig.talkOut(tester);
      final second = rig.helper.incoming('1005');
      first.session.holdOk = false;
      rig.engine.acceptOther();

      rig.helper.fail(second, cause: 'Canceled', code: 487);
      final third = rig.helper.incoming('1006');
      first.session.holdOk = true;
      await tester.pump(const Duration(seconds: 6));
      expect(third.log, isEmpty, reason: '«Ответить» нажимали для другого звонка');
      expect(first.log, isEmpty);
      expect(rig.other?.number, '1006');
      expect(rig.failures, isEmpty);
    });

    engineTest('первый уже на удержании — второй раз его не удерживаем', (tester, rig) async {
      await rig.online();
      final first = await rig.talkOut(tester);
      rig.engine.setHeld(true);
      final second = rig.helper.incoming('1005');

      rig.engine.acceptOther();
      expect(first.log, ['hold']);
      expect(second.log, ['answer']);
      expect(rig.other?.held, isTrue);
    });

    engineTest('без ожидающего звонка ничего не делает', (tester, rig) async {
      await rig.online();
      rig.engine.acceptOther();
      final first = await rig.talkOut(tester);
      rig.engine.acceptOther();
      expect(first.log, isEmpty);
      expect(rig.other, isNull);

      // Второй уже принят — повторный ответ ничего не меняет.
      final second = rig.helper.incoming('1005');
      rig.engine.acceptOther();
      rig.engine.acceptOther();
      // И обычное «Ответить» до подтверждения АТС — тоже: библиотека на повторный ответ бросает ошибку.
      rig.engine.accept();
      expect(second.log, ['answer']);
      expect(first.log, ['hold']);
    });

    engineTest('донабор сразу после ответа, пока АТС его не подтвердила, ничего не ломает', (tester, rig) async {
      await rig.online();
      await rig.talkOut(tester);
      final second = rig.helper.incoming('1005');
      rig.engine.acceptOther();
      expect(rig.call?.phase, CallPhase.active, reason: 'кнопки разговора, и донабор тоже, уже на экране');

      // Пока разговор не соединён, библиотека бросает ошибку прямо из sendDTMF() (rtc_session.dart:
      // «Check Session Status»). Раньше она вылетала наружу из нажатия кнопки.
      rig.engine.sendDtmf('5');
      expect(second.dtmf, isEmpty);

      rig.helper.confirm(second);
      rig.engine.sendDtmf('5');
      expect(second.dtmf.map((d) => d.$1), ['5'], reason: 'ушёл один донабор — второй, после подтверждения');
      await tester.pump();
    });

    engineTest('пока АТС переводит текущий звонок, на второй не отвечаем; перевод кончился — отвечаем', (
      tester,
      rig,
    ) async {
      await rig.online();
      final first = await rig.talkOut(tester);
      rig.engine.transfer('1003');
      final second = rig.helper.incoming('1005');
      expect(rig.other?.phase, CallPhase.incoming);

      rig.engine.acceptOther();
      expect(second.log, isEmpty, reason: 'ответ начинается с удержания текущего — оно помешало бы переводу');
      expect(first.log.where((e) => e == 'hold'), isEmpty);
      expect(rig.other?.phase, CallPhase.incoming, reason: 'второй звонок продолжает звонить');

      // АТС перевести не смогла — разговор остался с нами, теперь на второй звонок ответить можно.
      first.session.referFailed();
      await tester.pump();
      expect(rig.failures, [CallFailure.transfer]);
      rig.engine.acceptOther();
      expect(first.log.last, 'hold');
      expect(second.log, ['answer']);
    });
  });

  group('два разговора', () {
    engineTest('swap: текущий на удержание, удержанный — в разговор', (tester, rig) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      final currentInfo = rig.call!;
      final heldInfo = rig.other!;
      legs.held.log.clear();
      legs.current.log.clear();
      rig.timeline.clear();

      rig.engine.swap();
      expect(legs.current.log, ['hold']);
      expect(legs.held.log, ['unhold']);
      expect(rig.call?.id, heldInfo.id);
      expect(rig.call?.held, isFalse);
      expect(rig.other?.id, currentInfo.id);
      expect(rig.other?.held, isTrue);
      expect(rig.timeline.every((s) => s.$1 != null), isTrue);

      // АТС ответила на удержание и снятие — менять местами можно снова (до ответа библиотека отказала бы).
      await tester.pump();
      rig.engine.swap();
      expect(rig.call?.id, currentInfo.id);
      expect(rig.call?.held, isFalse);
      expect(rig.other?.id, heldInfo.id);
      expect(rig.other?.held, isTrue);
    });

    engineTest('swap: не удалось удержать текущий — ничего не меняется', (tester, rig) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      final before = (rig.call, rig.other);
      legs.held.log.clear();
      legs.current.session.holdOk = false;

      rig.engine.swap();
      expect((rig.call, rig.other), before);
      expect(legs.held.log, isEmpty, reason: 'второй не снимаем с удержания — иначе оба шли бы вживую');

      await tester.pump(const Duration(seconds: 6));
      expect((rig.call, rig.other), before);
      expect(legs.held.log, isEmpty);
      expect(rig.failures, [CallFailure.other]);
    });

    engineTest('swap: по текущему ещё идёт обмен с АТС — движок пробует снова и меняет местами', (tester, rig) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      legs.held.log.clear();
      legs.current.log.clear();
      legs.current.session.reofferPending = true;

      rig.engine.swap();
      expect(rig.call?.number, '1005');
      expect(legs.current.log, isEmpty);

      legs.current.session.answerReoffer();
      await tester.pump(const Duration(milliseconds: 500));
      expect(legs.current.log, ['hold']);
      expect(legs.held.log, ['unhold']);
      expect(rig.call?.number, '1002');
      expect(rig.call?.held, isFalse);
      expect(rig.other?.held, isTrue);
      expect(rig.failures, isEmpty);
    });

    engineTest('swap: удержанный не снялся с удержания — оба на удержании, но не оба вживую', (tester, rig) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      legs.held.session.unholdOk = false;

      rig.engine.swap();
      expect(rig.call?.number, '1002');
      expect(rig.call?.held, isTrue, reason: 'человек снимет его кнопкой «Удержать»');
      expect(rig.other?.held, isTrue);
    });

    engineTest('swap работает только с двумя соединёнными разговорами', (tester, rig) async {
      await rig.online();
      rig.engine.swap();
      final first = await rig.talkOut(tester);
      rig.engine.swap();
      rig.helper.incoming('1005');
      rig.engine.swap();
      expect(first.log, isEmpty);
      expect(rig.call?.number, '1002');
      expect(rig.other?.phase, CallPhase.incoming);
    });

    engineTest('текущий закончился — удержанный возвращается в разговор, звук остаётся где был', (tester, rig) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      final heldInfo = rig.other!;
      rig.engine.setSpeaker(true);
      await tester.pump();
      legs.held.log.clear();
      rig.timeline.clear();

      rig.helper.end(legs.current);
      expect(legs.held.log, ['unhold']);
      expect(rig.call?.id, heldInfo.id);
      expect(rig.call?.held, isFalse);
      expect(rig.call?.since, heldInfo.since);
      expect(rig.call?.route, AudioKind.speaker);
      expect(rig.other, isNull);
      expect(rig.timeline.every((s) => s.$1 != null || s.$2 != null), isTrue);
    });

    engineTest('удержанный не снялся с удержания — остаётся текущим на удержании', (tester, rig) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      legs.held.session.unholdOk = false;

      rig.helper.end(legs.current);
      expect(rig.call?.number, '1002');
      expect(rig.call?.held, isTrue);

      // Человек снимает его кнопкой «Удержать», когда библиотека снова может.
      legs.held.session.unholdOk = true;
      rig.engine.setHeld(false);
      expect(rig.call?.held, isFalse);
    });

    engineTest('удержанный не снялся сразу (АТС ещё не ответила на удержание) — движок сам пробует снова', (
      tester,
      rig,
    ) async {
      await rig.online();
      rig.helper.pbxAnswersReoffers = false;
      final legs = await rig.twoCalls(tester);
      legs.held.log.clear();
      // Второй разговор закончился сразу после ответа на него: ответа АТС на удержание первого ещё нет,
      // и снимать с удержания библиотека отказывается (rtc_session.dart, unhold(): _isReadyToReOffer()).
      rig.helper.end(legs.current);
      expect(rig.call?.number, '1002');
      expect(rig.call?.held, isTrue);
      expect(legs.held.log, isEmpty);

      // Ответ АТС пришёл — следующая попытка удаётся без участия человека.
      legs.held.session.answerReoffer();
      await tester.pump(const Duration(milliseconds: 500));
      expect(legs.held.log, ['unhold']);
      expect(rig.call?.held, isFalse);
    });

    engineTest('повтор снятия с удержания — не дольше нескольких секунд и не вопреки человеку', (tester, rig) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      legs.held.log.clear();
      legs.held.session.unholdOk = false;
      rig.helper.end(legs.current);

      // Библиотека так и не смогла — попытки прекращаются, звонок остаётся на удержании, а человек узнаёт о сбое:
      // он слышит тишину и должен понимать почему.
      await tester.pump(const Duration(seconds: 4));
      expect(rig.failures, isEmpty, reason: 'пока движок пробует снова');
      await tester.pump(const Duration(seconds: 2));
      expect(rig.failures, [CallFailure.other]);
      legs.held.session.unholdOk = true;
      await tester.pump(const Duration(seconds: 5));
      expect(legs.held.log, isEmpty);
      expect(rig.call?.held, isTrue, reason: 'человек снимет его кнопкой «Удержать»');

      // Человек нажал «снять», библиотека отказала, и тут же — «удержать»: повтор его решение не отменяет.
      legs.held.session.unholdOk = false;
      rig.engine.setHeld(false);
      rig.engine.setHeld(true);
      legs.held.session.unholdOk = true;
      await tester.pump(const Duration(seconds: 6));
      expect(legs.held.log, isEmpty);
      expect(rig.call?.held, isTrue);
      expect(rig.failures, [CallFailure.other], reason: 'передумал сам — это не сбой');
    });

    engineTest('«Вернуть» так и не удалось — через несколько секунд человек узнаёт о сбое', (tester, rig) async {
      await rig.online();
      final call = await rig.talkOut(tester);
      rig.engine.setHeld(true);
      await tester.pump();
      call.session.unholdOk = false;

      rig.engine.setHeld(false);
      await tester.pump(const Duration(seconds: 4));
      expect(rig.failures, isEmpty, reason: 'пока движок пробует снова');
      await tester.pump(const Duration(seconds: 2));
      expect(rig.failures, [CallFailure.other], reason: 'раньше движок сдавался молча');
      expect(rig.call?.held, isTrue);
      expect(call.log, ['hold']);
    });

    engineTest('удержанный положил трубку — текущий разговор не трогаем', (tester, rig) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      final before = rig.call;

      rig.helper.end(legs.held);
      expect(rig.other, isNull);
      expect(rig.call, before);

      // Второй звонок, на который не ответили (звонящий передумал), о сбое не сообщает.
      final again = rig.helper.incoming('1006');
      rig.helper.fail(again, cause: 'Canceled', code: 487);
      await tester.pump();
      expect(rig.failures, isEmpty);
    });

    engineTest('удержанный разговор оборвался по сбою — сообщаем, текущий не трогаем', (tester, rig) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      final before = rig.call;

      rig.helper.lostNetwork(legs.held);
      await tester.pump();
      expect(rig.other, isNull);
      expect(rig.call, before);
      expect(rig.failures, [CallFailure.offline]);
    });

    engineTest('оба закончились — звонков нет', (tester, rig) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      rig.helper.end(legs.current);
      rig.helper.end(legs.held);
      expect(rig.call, isNull);
      expect(rig.other, isNull);
      expect(rig.engine.routes.value, isEmpty);
    });

    engineTest('кнопки экрана относятся к текущему звонку', (tester, rig) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      legs.held.log.clear();
      legs.current.log.clear();

      rig.engine.setMuted(true);
      rig.engine.sendDtmf('5');
      rig.engine.hangUp();
      // Порядок здесь не важен — важно, какому звонку достались нажатия.
      expect(legs.current.log, unorderedEquals(['mute', 'dtmf:5', 'terminate']));
      expect(legs.held.log, isEmpty);
    });
  });

  group('consult: «Сначала поговорить»', () {
    engineTest('первый на удержание, второй — исходящий вызов', (tester, rig) async {
      await rig.online();
      final first = await rig.talkOut(tester);
      final firstInfo = rig.call!;
      rig.timeline.clear();

      rig.engine.consult('1003', name: 'Бухгалтерия');
      expect(first.log, ['hold']);
      expect(rig.other?.id, firstInfo.id);
      expect(rig.other?.held, isTrue);
      expect(rig.call?.phase, CallPhase.outgoing);
      expect(rig.call?.number, '1003');
      expect(rig.call?.name, 'Бухгалтерия');
      expect(rig.call?.id, isNot(firstInfo.id));
      // Первый звонок ни на миг не пропадает из обоих полей.
      expect(rig.timeline.every((s) => s.$1?.id == firstInfo.id || s.$2?.id == firstInfo.id), isTrue);

      await tester.pump();
      expect(rig.helper.dials.last.target, '1003');
      final second = rig.helper.outgoing();
      rig.helper.confirm(second);
      await tester.pump();
      expect(rig.call?.phase, CallPhase.active);
      expect(rig.call?.since, isNotNull);
      expect(rig.other?.held, isTrue);
    });

    engineTest('второй не ответил — первый возвращается и снимается с удержания', (tester, rig) async {
      await rig.online();
      final first = await rig.talkOut(tester);
      final firstInfo = rig.call!;
      rig.engine.consult('1003');
      await tester.pump();
      final second = rig.helper.outgoing();

      rig.helper.fail(second, cause: 'Busy', code: 486);
      await tester.pump();
      expect(rig.failures, [CallFailure.busy]);
      expect(rig.call?.id, firstInfo.id);
      expect(rig.call?.held, isFalse);
      expect(first.log, ['hold', 'unhold'], reason: 'порядок важен: удержали на время вызова, потом сняли');
      expect(rig.other, isNull);
    });

    engineTest('отмена до того, как библиотека создала вызов, — первый возвращается, вызов снят', (tester, rig) async {
      await rig.online();
      final first = await rig.talkOut(tester);
      rig.engine.consult('1003');
      await tester.pump();

      rig.engine.hangUp();
      expect(rig.call?.number, '1002');
      expect(rig.call?.held, isFalse);
      expect(rig.other, isNull);
      expect(first.log, ['hold', 'unhold'], reason: 'порядок важен: удержали на время вызова, потом сняли');

      final late = rig.helper.outgoing();
      expect(late.log, contains('terminate'), reason: 'иначе у собеседника зазвонил бы телефон без нашего экрана');
      expect(rig.call?.number, '1002');
    });

    engineTest('библиотека не начала вызов — первый возвращается, сбой показан', (tester, rig) async {
      await rig.online();
      await rig.talkOut(tester);
      rig.helper.online = false;
      rig.engine.consult('1003');
      await tester.pump();
      expect(rig.call?.number, '1002');
      expect(rig.call?.held, isFalse);
      expect(rig.other, isNull);
      expect(rig.failures, [CallFailure.offline]);
    });

    engineTest('входящий во время консультации получает «занято»', (tester, rig) async {
      await rig.online();
      await rig.talkOut(tester);
      rig.engine.consult('1003');
      await tester.pump();
      final early = rig.helper.incoming('1005');
      expect(early.log.first, 'terminate:486');
      rig.helper.outgoing();
      final late = rig.helper.incoming('1006');
      expect(late.log.first, 'terminate:486');
      expect(rig.call?.number, '1003');
      expect(rig.other?.number, '1002');
    });

    engineTest('не начинается: без разговора, при двух звонках, без связи, если не удалось удержать', (
      tester,
      rig,
    ) async {
      await rig.online();
      rig.engine.consult('1003');
      expect(rig.call, isNull);

      final first = await rig.talkOut(tester);
      rig.engine.consult(' ');
      expect(first.log, isEmpty);

      first.session.holdOk = false;
      rig.engine.consult('1003');
      expect(rig.other, isNull, reason: 'иначе первый собеседник слышал бы разговор со вторым');
      first.session.holdOk = true;

      rig.helper.incoming('1005');
      rig.engine.consult('1003');
      expect(first.log, isEmpty, reason: 'звонков не больше двух');
      expect(rig.other?.number, '1005');
      await tester.pump();
      expect(rig.helper.dials, hasLength(1));
      expect(rig.failures, isEmpty);
    });

    engineTest('по первому ещё идёт обмен с АТС — движок пробует снова и звонит второму', (tester, rig) async {
      await rig.online();
      final first = await rig.talkOut(tester);
      first.session.reofferPending = true;

      rig.engine.consult('1003', name: 'Бухгалтерия');
      expect(first.log, isEmpty);
      expect(rig.call?.number, '1002');
      expect(rig.other, isNull);

      first.session.answerReoffer();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      expect(first.log, ['hold']);
      expect(rig.other?.number, '1002');
      expect(rig.call?.number, '1003');
      expect(rig.call?.name, 'Бухгалтерия');
      expect(rig.helper.dials.last.target, '1003');
      expect(rig.failures, isEmpty);
    });

    engineTest('пока ждали удержания первого, пришёл второй звонок — вызова нет, но человек видит сбой', (
      tester,
      rig,
    ) async {
      await rig.online();
      final first = await rig.talkOut(tester);
      first.session.reofferPending = true;
      rig.engine.consult('1003');
      expect(first.log, isEmpty);

      final waiting = rig.helper.incoming('1005');
      expect(rig.other?.number, '1005');
      first.session.answerReoffer();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      // Звонков не больше двух — консультация не начинается. Раньше она пропадала молча.
      expect(rig.failures, [CallFailure.other]);
      expect(first.log, isEmpty, reason: 'удерживать незачем: вызова не будет');
      expect(rig.helper.dials, hasLength(1));
      expect(rig.call?.number, '1002');
      expect(rig.other?.phase, CallPhase.incoming, reason: 'второй продолжает звонить');
      expect(waiting.log, isEmpty);

      // Повтор отменён насовсем: больше ничего не происходит.
      await tester.pump(const Duration(seconds: 6));
      expect(rig.failures, [CallFailure.other]);
      expect(first.log, isEmpty);
    });

    engineTest('без связи с АТС консультация не начинается, человек видит причину', (tester, rig) async {
      await rig.online();
      final first = await rig.talkOut(tester);
      rig.helper.transport(sip.TransportStateEnum.DISCONNECTED);
      rig.engine.consult('1003');
      await tester.pump();
      expect(rig.failures, [CallFailure.offline]);
      expect(first.log, isEmpty);
      expect(rig.other, isNull);
    });
  });

  group('удержание, микрофон, донабор, перевод', () {
    engineTest('«Удержать» и снова в разговор', (tester, rig) async {
      await rig.online();
      final call = await rig.talkOut(tester);

      rig.engine.setHeld(true);
      expect(call.log, ['hold']);
      expect(rig.call?.held, isTrue);
      await tester.pump(); // АТС ответила на удержание

      // Библиотека не говорит, кто снял удержание, — движок сам помнит, что снимал он.
      rig.engine.setHeld(false);
      // Порядок важен: снимаем то, что удержали.
      expect(call.log, ['hold', 'unhold']);
      expect(rig.call?.held, isFalse);
    });

    engineTest('«Удержать» и сразу «снять», пока АТС не ответила, — снимается, когда она ответит', (tester, rig) async {
      await rig.online();
      rig.helper.pbxAnswersReoffers = false;
      final call = await rig.talkOut(tester);

      rig.engine.setHeld(true);
      // Библиотека отказывает: ещё нет ответа на удержание (rtc_session.dart, unhold(): _isReadyToReOffer()).
      rig.engine.setHeld(false);
      expect(call.log, ['hold']);
      expect(rig.call?.held, isTrue, reason: 'экран не врёт: звонок пока на удержании');

      call.session.answerReoffer();
      await tester.pump(const Duration(milliseconds: 500));
      expect(call.log.last, 'unhold');
      expect(rig.call?.held, isFalse);

      // Повторное «Удержать» до ответа на снятие библиотека тоже отклоняет — кнопка пока «не удержан»,
      // а движок пробует снова и удерживает, когда АТС ответит.
      rig.engine.setHeld(true);
      expect(call.log.last, 'unhold');
      expect(rig.call?.held, isFalse);
      call.session.answerReoffer();
      await tester.pump(const Duration(milliseconds: 500));
      expect(call.log.last, 'hold');
      expect(rig.call?.held, isTrue);
      expect(rig.failures, isEmpty);
    });

    engineTest('«Удержать» так и не удалось — через несколько секунд человек узнаёт о сбое', (tester, rig) async {
      await rig.online();
      final call = await rig.talkOut(tester);
      call.session.holdOk = false;

      rig.engine.setHeld(true);
      await tester.pump(const Duration(seconds: 4));
      expect(rig.failures, isEmpty, reason: 'пока движок пробует снова');
      await tester.pump(const Duration(seconds: 2));
      expect(rig.failures, [CallFailure.other], reason: 'раньше кнопка молча ничего не делала');
      expect(rig.call?.held, isFalse);

      // Попытки кончились: позже библиотека согласилась бы, но удерживать без нового нажатия нельзя.
      call.session.holdOk = true;
      await tester.pump(const Duration(seconds: 5));
      expect(call.log, isEmpty);
      expect(rig.failures, [CallFailure.other]);
    });

    engineTest('«Удержать» не вышло, и человек тут же передумал — повтор не удерживает вопреки ему', (
      tester,
      rig,
    ) async {
      await rig.online();
      final call = await rig.talkOut(tester);
      call.session.holdOk = false;
      rig.engine.setHeld(true);
      rig.engine.setHeld(false);
      call.session.holdOk = true;

      await tester.pump(const Duration(seconds: 6));
      expect(call.log, isEmpty);
      expect(rig.call?.held, isFalse);
      expect(rig.failures, isEmpty);
    });

    engineTest('повтор «Удержать» не трогает звонок, который пришёл на смену прежнему', (tester, rig) async {
      await rig.online();
      final first = await rig.talkOut(tester);
      first.session.holdOk = false;
      rig.engine.setHeld(true);
      rig.helper.end(first);

      final next = await rig.talkIn(tester);
      await tester.pump(const Duration(seconds: 6));
      expect(next.log, isNot(contains('hold')), reason: '«Удержать» нажимали для прежнего разговора');
      expect(rig.call?.held, isFalse);
      expect(rig.failures, isEmpty);
    });

    engineTest('повтор «Удержать» не пропадает, если пришёл второй звонок', (tester, rig) async {
      await rig.online();
      final call = await rig.talkOut(tester);
      call.session.holdOk = false;
      rig.engine.setHeld(true);
      final waiting = rig.helper.incoming('1005');
      expect(rig.other?.phase, CallPhase.incoming);

      // Раньше повтор молча отменялся: второй звонок — не повод забыть нажатие.
      call.session.holdOk = true;
      await tester.pump(const Duration(milliseconds: 600));
      expect(call.log, ['hold']);
      expect(rig.call?.held, isTrue);
      expect(rig.other?.phase, CallPhase.incoming, reason: 'второй звонит дальше, на него не отвечали');
      expect(waiting.log, isEmpty);
      expect(rig.failures, isEmpty);
    });

    engineTest('донабор в удержанный разговор не уходит', (tester, rig) async {
      await rig.online();
      final call = await rig.talkOut(tester);
      rig.engine.setHeld(true);
      rig.engine.sendDtmf('5');
      rig.engine.sendDtmf('*1');
      expect(call.dtmf, isEmpty);

      await tester.pump(); // АТС ответила на удержание
      rig.engine.setHeld(false);
      rig.engine.sendDtmf('5');
      expect(call.dtmf.map((d) => d.$1), ['5']);
    });

    engineTest('удержание со стороны собеседника нашу кнопку не трогает', (tester, rig) async {
      await rig.online();
      final call = await rig.talkOut(tester);
      rig.helper.callEvent(call, sip.CallStateEnum.HOLD, originator: sip.Originator.remote);
      expect(rig.call?.held, isFalse);

      rig.engine.setHeld(true);
      // Собеседник снял своё удержание — наше остаётся.
      rig.helper.callEvent(call, sip.CallStateEnum.UNHOLD);
      expect(rig.call?.held, isTrue);
    });

    engineTest('удержать можно только соединённый разговор', (tester, rig) async {
      await rig.online();
      rig.engine.setHeld(true);
      final call = rig.helper.incoming('1001');
      rig.engine.setHeld(true);
      expect(call.log, isEmpty);
      expect(rig.call?.held, isFalse);
    });

    engineTest('микрофон выключается и включается', (tester, rig) async {
      await rig.online();
      rig.engine.setMuted(true);
      final call = await rig.talkOut(tester);

      rig.engine.setMuted(true);
      expect(call.log, ['mute']);
      expect(rig.call?.muted, isTrue);
      rig.engine.setMuted(false);
      expect(call.log, ['mute', 'unmute']);
      expect(rig.call?.muted, isFalse);
    });

    engineTest('микрофон включили на удержании: события нет, но отметка «выключен» снимается', (tester, rig) async {
      await rig.online();
      final call = await rig.talkOut(tester);
      final mic = rig.helper.localStream(call);

      // «Микрофон» → «Удержать» → «Микрофон» → «Удержать».
      rig.engine.setMuted(true);
      rig.engine.setHeld(true);
      expect(rig.call?.muted, isTrue);
      rig.engine.setMuted(false);
      // Библиотека на удержанном звонке о включении микрофона не сообщает — движок спрашивает её сам.
      expect(rig.call?.muted, isFalse);
      await tester.pump(); // АТС ответила на удержание
      rig.engine.setHeld(false);
      expect(mic.audio.enabled, isTrue, reason: 'собеседник нас слышит');
      expect(rig.call?.muted, isFalse, reason: 'и экран показывает то же самое');

      // Кнопка работает и дальше.
      rig.engine.setMuted(true);
      expect(rig.call?.muted, isTrue);
      expect(mic.audio.enabled, isFalse);
    });

    engineTest('микрофон выключили на удержании: после снятия с удержания он остаётся выключенным', (
      tester,
      rig,
    ) async {
      await rig.online();
      final call = await rig.talkOut(tester);
      final mic = rig.helper.localStream(call);
      rig.engine.setHeld(true);
      rig.engine.setMuted(true);
      expect(rig.call?.muted, isTrue);
      rig.engine.setHeld(false);
      expect(rig.call?.muted, isTrue);
      expect(mic.audio.enabled, isFalse);
    });

    engineTest('«Микрофон» до того, как библиотека открыла микрофон: дорожка выключается, когда появится', (
      tester,
      rig,
    ) async {
      await rig.online();
      rig.engine.dial('1002');
      await tester.pump();
      final call = rig.helper.outgoing();
      // Вызов уже создан, но микрофон библиотека ещё открывает.
      rig.engine.setMuted(true);
      expect(rig.call?.muted, isTrue);

      final mic = rig.helper.localStream(call);
      expect(mic.audio.enabled, isFalse, reason: 'иначе экран показывал бы «выключен», а собеседник нас слышал');

      rig.helper.confirm(call);
      rig.engine.setMuted(false);
      expect(rig.call?.muted, isFalse);
      expect(mic.audio.enabled, isTrue);
      await tester.pump();
    });

    engineTest('«Микрофон» до того, как библиотека создала вызов: отметка переходит на появившийся звонок', (
      tester,
      rig,
    ) async {
      await rig.online();
      rig.engine.dial('1002');
      rig.engine.setMuted(true);
      expect(rig.call?.muted, isTrue, reason: 'кнопка отзывается сразу');
      await tester.pump();

      final call = rig.helper.outgoing();
      expect(call.session.audioMuted, isTrue);
      expect(rig.call?.muted, isTrue);
      final mic = rig.helper.localStream(call);
      expect(mic.audio.enabled, isFalse);
    });

    engineTest('«Микрофон» нажали и отжали до появления вызова — звонок начинается с включённым микрофоном', (
      tester,
      rig,
    ) async {
      await rig.online();
      rig.engine.dial('1002');
      rig.engine.setMuted(true);
      rig.engine.setMuted(false);
      await tester.pump();

      final call = rig.helper.outgoing();
      expect(call.log, isEmpty);
      expect(rig.call?.muted, isFalse);
      expect(rig.helper.localStream(call).audio.enabled, isTrue);
    });

    engineTest('включённый микрофон появившийся поток не трогает; чужой поток — тоже', (tester, rig) async {
      await rig.online();
      final call = await rig.talkOut(tester);
      expect(rig.helper.localStream(call).audio.enabled, isTrue);

      rig.engine.setMuted(true);
      // Поток собеседника — не микрофон: его не глушим.
      final theirs = FakeMediaStream('remote', video: false);
      rig.helper.callEvent(call, sip.CallStateEnum.STREAM, originator: sip.Originator.remote, stream: theirs);
      expect(theirs.audio.enabled, isTrue);
    });

    engineTest('донабор: клавиша — как есть, служебный код — плотной пачкой', (tester, rig) async {
      await rig.online();
      final ringing = rig.helper.incoming('1001');
      rig.engine.sendDtmf('1');
      expect(ringing.dtmf, isEmpty, reason: 'до разговора донабора нет');
      rig.helper.fail(ringing, cause: 'Canceled');

      final call = await rig.talkOut(tester);
      rig.engine.sendDtmf('5');
      rig.engine.sendDtmf('*1#');
      expect(call.dtmf[0].$1, '5');
      expect(call.dtmf[0].$2, isNull);
      expect(call.dtmf[1].$1, '*1#');
      expect(call.dtmf[1].$2, {'duration': 160, 'interToneGap': 120});
    });

    engineTest('перевод без консультации уходит REFER по текущему звонку', (tester, rig) async {
      await rig.online();
      rig.engine.transfer('1003');
      final ringing = rig.helper.incoming('1001');
      rig.engine.transfer('1003');
      expect(ringing.log, isEmpty, reason: 'переводить можно только соединённый разговор');
      rig.helper.fail(ringing, cause: 'Canceled');

      final call = await rig.talkOut(tester);
      rig.engine.transfer(' ');
      expect(call.log, isEmpty);
      rig.engine.transfer('10 03');
      expect(call.log, ['refer:1003']);
    });
  });

  group('отмена вызова до того, как библиотека его создала', () {
    engineTest('экран убирается сразу, появившийся вызов снимается', (tester, rig) async {
      await rig.online();
      rig.engine.dial('1002');
      await tester.pump();
      rig.engine.hangUp();
      expect(rig.call, isNull);

      final late = rig.helper.outgoing();
      expect(late.log, ['terminate']);
      expect(rig.call, isNull);
      await tester.pump();
      expect(rig.failures, isEmpty);
    });

    engineTest('отменили раньше, чем просьба дошла до библиотеки, — вызов не начинается вовсе', (tester, rig) async {
      await rig.online();
      rig.engine.dial('1002');
      rig.engine.hangUp();
      expect(rig.call, isNull);
      await tester.pump();
      expect(rig.helper.dials, isEmpty, reason: 'иначе у собеседника коротко звякнул бы телефон');
      expect(rig.failures, isEmpty);
    });

    engineTest('библиотека не начала отменённый вызов — о сбое не сообщаем: человек сам от него отказался', (
      tester,
      rig,
    ) async {
      await rig.online();
      rig.camera.slow = true;
      rig.engine.dial('1002', video: true);
      await tester.pump();
      rig.engine.hangUp();
      // Связь пропала, пока открывалась камера: раньше отменённый вызов всё равно уходил в библиотеку,
      // она отвечала «нет соединения», и человек видел сбой звонка, который сам отменил.
      rig.helper.online = false;
      rig.camera.finishOpening();
      await tester.pump();
      expect(rig.failures, isEmpty);
      expect(rig.call, isNull);
    });

    engineTest('отменённый вызов не гасит экран следующего и не сообщает о сбое за него', (tester, rig) async {
      await rig.online();
      rig.camera.slow = true;
      rig.engine.dial('1002', video: true);
      await tester.pump();
      rig.engine.hangUp();
      // Камера первого вызова ещё открывается, а человек уже набрал следующий номер.
      rig.engine.dial('1003');
      await tester.pump();
      expect(rig.helper.dials.single.target, '1003');

      rig.helper.online = false;
      rig.camera.finishOpening();
      await tester.pump();
      expect(rig.call?.number, '1003', reason: 'экран принадлежит второму вызову');
      expect(rig.failures, isEmpty);
      expect(rig.helper.dials, hasLength(1), reason: 'отменённый вызов в библиотеку не уходит');

      rig.helper.online = true;
      final second = rig.helper.outgoing();
      rig.helper.confirm(second);
      expect(rig.call?.phase, CallPhase.active);
      await tester.pump();
    });

    engineTest('библиотека ответила «нет соединения» уже после отмены: чужой экран не гасим, о сбое молчим', (
      tester,
      rig,
    ) async {
      await rig.online();
      rig.helper.slowCalls = true;
      rig.engine.dial('1002');
      await tester.pump();
      rig.engine.hangUp();
      // Библиотека ещё думает над первым вызовом, а человек уже набрал следующий номер.
      rig.engine.dial('1003');
      await tester.pump();

      rig.helper.online = false;
      rig.helper.finishCall();
      await tester.pump();
      expect(rig.call?.number, '1003', reason: 'раньше сбой отменённого вызова убирал экран следующего');
      expect(rig.failures, isEmpty);

      // А вот второй вызов не начался по-настоящему — его экран убираем и говорим почему. Ровно один раз.
      rig.helper.finishCall();
      await tester.pump();
      expect(rig.call, isNull);
      expect(rig.failures, [CallFailure.offline]);
    });

    engineTest('библиотека упала уже после отмены вызова — о сбое молчим', (tester, rig) async {
      await rig.online();
      rig.helper.slowCalls = true;
      rig.engine.dial('1002');
      await tester.pump();
      rig.engine.hangUp();
      rig.helper.callError = StateError('упала');
      rig.helper.finishCall();
      await tester.pump();
      expect(rig.failures, isEmpty, reason: 'человек сам отказался от вызова — сбой ему не интересен');
    });

    engineTest('библиотека сказала «начала», а вызов так и не создала — через 10 секунд сбой, экран убран', (
      tester,
      rig,
    ) async {
      await rig.online();
      rig.engine.dial('1002');
      await tester.pump();
      expect(rig.helper.dials, hasLength(1));

      await tester.pump(const Duration(seconds: 9));
      expect(rig.call?.phase, CallPhase.outgoing, reason: 'срок ещё не вышел');
      expect(rig.failures, isEmpty);

      // Раньше экран вызова висел до ручного «Завершить», а входящие всё это время получали «занято».
      await tester.pump(const Duration(seconds: 2));
      expect(rig.call, isNull);
      expect(rig.failures, [CallFailure.other]);

      // Вызов всё-таки появился, но уже никому не нужен — снимаем, чтобы у собеседника не звонил телефон.
      final late = rig.helper.outgoing();
      expect(late.log, ['terminate']);
      expect(rig.call, isNull);

      // Входящие снова принимаются.
      rig.helper.incoming('1001');
      expect(rig.call?.phase, CallPhase.incoming);
    });

    engineTest('вызов создан вовремя — срок ожидания больше ни на что не влияет', (tester, rig) async {
      await rig.online();
      rig.engine.dial('1002');
      await tester.pump(const Duration(seconds: 9));
      rig.helper.outgoing();
      // Гудки могут идти сколько угодно: за ними следит уже сама библиотека.
      await tester.pump(const Duration(seconds: 30));
      expect(rig.call?.phase, CallPhase.outgoing);
      expect(rig.failures, isEmpty);
    });

    engineTest('отменённый вызов по сроку ожидания о себе не напоминает', (tester, rig) async {
      await rig.online();
      rig.engine.dial('1002');
      await tester.pump();
      rig.engine.hangUp();
      rig.engine.dial('1003');
      await tester.pump(const Duration(seconds: 6));
      // Срок первого вызова (отменённого) истёк бы сейчас — экран второго он не трогает.
      await tester.pump(const Duration(seconds: 3));
      expect(rig.call?.number, '1003');
      expect(rig.failures, isEmpty);
      // А у второго срок свой, от своего начала.
      await tester.pump(const Duration(seconds: 2));
      expect(rig.call, isNull);
      expect(rig.failures, [CallFailure.other]);
    });

    engineTest('«Сначала поговорить»: вызов так и не создан — по сроку удержанный возвращается в разговор', (
      tester,
      rig,
    ) async {
      await rig.online();
      final first = await rig.talkOut(tester);
      rig.engine.consult('1003');
      await tester.pump(const Duration(seconds: 11));
      expect(rig.failures, [CallFailure.other]);
      expect(rig.call?.number, '1002');
      expect(rig.call?.held, isFalse);
      expect(first.log, ['hold', 'unhold'], reason: 'порядок важен: удержали на время вызова, потом сняли');
      expect(rig.other, isNull);
    });

    engineTest('вызов сорвался на нашей стороне (сбой WebRTC) — человек видит причину, а не пустой экран', (
      tester,
      rig,
    ) async {
      await rig.online();
      rig.engine.dial('1002');
      await tester.pump();
      final call = rig.helper.outgoing();
      // rtc_session.dart, _sendInitialRequest(): «Can't create local SDP» — от нашего имени, как и отмена вызова.
      rig.helper.fail(call, cause: 'WebRTC Error', code: 500, originator: sip.Originator.local);
      await tester.pump();
      expect(rig.call, isNull);
      expect(rig.failures, [CallFailure.other]);
    });

    engineTest('после отмены следующий вызов идёт как обычно', (tester, rig) async {
      await rig.online();
      rig.engine.dial('1002');
      await tester.pump();
      rig.engine.hangUp();
      rig.helper.outgoing();

      final next = await rig.talkOut(tester, '1003');
      expect(next.log, isEmpty);
      expect(rig.call?.number, '1003');
    });

    engineTest('отменили и сразу набрали другой номер: снимается только отменённый', (tester, rig) async {
      await rig.online();
      rig.engine.dial('1002');
      await tester.pump();
      rig.engine.hangUp();
      rig.engine.dial('1003');
      await tester.pump();
      expect(rig.helper.dials, hasLength(2));

      final first = rig.helper.outgoing(dial: rig.helper.dials[0]);
      final second = rig.helper.outgoing(dial: rig.helper.dials[1]);
      expect(first.log, ['terminate']);
      expect(second.log, isEmpty);
      rig.helper.confirm(second);
      expect(rig.call?.number, '1003');
      expect(rig.call?.phase, CallPhase.active);
      await tester.pump();
    });

    engineTest('пока отменённый вызов не появился, пришёл входящий: входящий остаётся, вызов снимается', (
      tester,
      rig,
    ) async {
      await rig.online();
      rig.engine.dial('1002');
      await tester.pump();
      rig.engine.hangUp();
      final incoming = rig.helper.incoming('1001');
      expect(rig.call?.phase, CallPhase.incoming);

      final late = rig.helper.outgoing();
      expect(late.log, ['terminate']);
      expect(incoming.log, isEmpty);
      expect(rig.call?.number, '1001');
    });

    engineTest('библиотека так и не создала отменённый вызов — следующий звонок не сбрасывается', (tester, rig) async {
      await rig.online();
      rig.engine.dial('1002');
      await tester.pump();
      // Библиотека приняла просьбу, но упала до создания вызова: событий о нём не будет никогда.
      rig.engine.hangUp();
      expect(rig.call, isNull);

      rig.engine.dial('1003');
      await tester.pump();
      final next = rig.helper.outgoing();
      expect(next.log, isEmpty, reason: 'новый вызов не должен быть принят за отменённый');
      rig.helper.confirm(next);
      expect(rig.call?.number, '1003');
      expect(rig.call?.phase, CallPhase.active);
      await tester.pump();
    });

    engineTest('библиотека упала при начале отменённого вызова — следующий звонок не сбрасывается', (
      tester,
      rig,
    ) async {
      await rig.online();
      rig.helper.callError = StateError('упала');
      rig.engine.dial('1002');
      rig.engine.hangUp();
      await tester.pump();
      rig.helper.callError = null;

      final next = await rig.talkOut(tester, '1003');
      expect(next.log, isEmpty);
      expect(rig.failures, isEmpty);
    });
  });

  group('микрофон законченного звонка (SipMedia)', () {
    engineTest('чужой перевод снят, а библиотека всё равно открыла микрофон — закрываем', (tester, rig) async {
      await rig.online();
      final foreign = rig.helper.outgoingUnasked('1009');
      final mic = FakeMediaStream('late', video: false);
      foreign.session.streamOpened(mic);
      await tester.pump();
      expect(mic.audio.stopped, isTrue);
      expect(mic.disposed, isTrue);
    });

    engineTest('поток идущего звонка и поток собеседника не трогаем', (tester, rig) async {
      await rig.online();
      final talk = await rig.talkOut(tester);
      final mic = FakeMediaStream('own', video: false);
      talk.session.streamOpened(mic);
      final foreign = rig.helper.outgoingUnasked('1009');
      final theirs = FakeMediaStream('theirs', video: false);
      foreign.session.streamOpened(theirs, originator: sip.Originator.remote);
      await tester.pump();
      expect(mic.audio.stopped, isFalse);
      expect(theirs.audio.stopped, isFalse);
    });

    engineTest('звонок закончился — микрофон закрыт, даже если библиотека его не закрыла', (tester, rig) async {
      await rig.online();
      final talk = await rig.talkOut(tester);
      final mic = FakeMediaStream('own', video: false);
      talk.session.streamOpened(mic);
      rig.helper.end(talk);
      await tester.pump();
      expect(mic.audio.stopped, isTrue);
      expect(mic.disposed, isTrue);
    });

    engineTest('пришёл другой звонок с тем же номером звонка: с экрана прежний без микрофона не уходит', (
      tester,
      rig,
    ) async {
      await rig.online();
      final talk = await rig.talkOut(tester);
      final mic = FakeMediaStream('own', video: false);
      talk.session.streamOpened(mic);
      final twin = rig.helper.incomingTwin(talk);
      if (!twin.session.ended) rig.helper.fail(twin, cause: 'Canceled');
      await tester.pump(SipMedia.endTimeout);
      await tester.pump();
      expect(twin.session.ended, isTrue, reason: 'второй на экран не попал и снят');
      expect(rig.engine.call.value, isNull);
      expect(talk.session.ended, isTrue, reason: 'ушёл с экрана — закончен и у библиотеки');
      expect(mic.audio.stopped, isTrue);
    });

    engineTest('звонок, созданный после остановки связи, снят, и его микрофон закрыт', (tester, rig) async {
      await rig.online();
      rig.disposeEngine();
      final late = rig.helper.incoming('1009');
      final mic = FakeMediaStream('late', video: false);
      late.session.streamOpened(mic);
      await tester.pump(SipMedia.endTimeout);
      await tester.pump();
      expect(late.session.ended, isTrue);
      expect(mic.audio.stopped, isTrue);
    });

    engineTest('движок закрыли посреди разговора — микрофон закрыт', (tester, rig) async {
      await rig.online();
      final talk = await rig.talkOut(tester);
      final mic = FakeMediaStream('own', video: false);
      talk.session.streamOpened(mic);
      rig.disposeEngine();
      await tester.pump();
      expect(mic.audio.stopped, isTrue);
    });
  });

  group('вызов, который библиотека начала сама (АТС прислала REFER)', () {
    engineTest('снимается сразу: экрана у него нет, человек о нём не знает', (tester, rig) async {
      await rig.online();
      final own = rig.helper.outgoingUnasked('1009');
      expect(own.log, ['terminate:487']);
      expect(rig.call, isNull);
      expect(rig.other, isNull);

      // Раньше такой вызов молча становился текущим: экрана не было, а следующий набор проходил «мимо» него.
      final next = await rig.talkOut(tester);
      expect(next.log, isEmpty);
      expect(rig.call?.number, '1002');
      expect(rig.failures, isEmpty);
    });

    engineTest('АТС получает окончательный итог: NOTIFY с кодом 487, подписка закрыта', (tester, rig) async {
      await rig.online();
      final own = rig.helper.outgoingUnasked('1009');
      // Без кода terminate() сообщила бы итог 100 «Canceled by local» (rtc_session.dart, terminate()), а его
      // ReferNotifier окончательным не считает: АТС ждала бы итога до конца подписки.
      expect(own.referNotifier!.codes.last, 487);
      expect(own.referNotifier!.finished, isTrue);
    });

    engineTest('во время разговора — тоже снимается, разговор не трогаем', (tester, rig) async {
      await rig.online();
      final talk = await rig.talkOut(tester);
      final own = rig.helper.outgoingUnasked('1009');
      expect(own.log, ['terminate:487'], reason: 'снятие вызова, а не «занято»: это не входящий');
      expect(own.referNotifier!.finished, isTrue);
      expect(talk.log, isEmpty);
      expect(rig.call?.number, '1002');
      expect(rig.other, isNull);
    });

    engineTest('за отменённый вызов не принимается: отменённый снимается сам, когда появится', (tester, rig) async {
      await rig.online();
      rig.engine.dial('1002');
      await tester.pump();
      rig.engine.hangUp();

      final own = rig.helper.outgoingUnasked('1009');
      expect(own.log, ['terminate:487']);
      final cancelled = rig.helper.outgoing();
      expect(cancelled.log, ['terminate'], reason: 'свой отменённый вызов снимается обычной отменой, без кода');
    });

    engineTest('за вызов, которого ждём, не принимается: наш вызов занимает экран, когда появится', (
      tester,
      rig,
    ) async {
      await rig.online();
      rig.engine.dial('1002');
      await tester.pump();
      final own = rig.helper.outgoingUnasked('1009');
      expect(own.log, ['terminate:487']);
      expect(rig.call?.number, '1002');

      final ours = rig.helper.outgoing();
      rig.helper.confirm(ours);
      expect(ours.log, isEmpty);
      expect(rig.call?.phase, CallPhase.active);
      await tester.pump();
    });
  });

  group('уход со связи и закрытие во время звонка', () {
    // Итога «уснуть» здесь не ждём: если движок по ошибке всё-таки уйдёт со связи, ожидание ответа АТС под
    // поддельными часами не кончится само, и тест не упал бы, а завис. Поэтому просим и смотрим, что вышло.
    Future<void> trySleep(WidgetTester tester, Rig rig) async {
      unawaited(rig.engine.sleep());
      await tester.pump();
    }

    engineTest('«уснуть» во время звонка ничего не делает', (tester, rig) async {
      await rig.online();
      final call = await rig.talkOut(tester);
      await trySleep(tester, rig);
      expect(rig.helper.stops, 0);
      expect(rig.engine.link.value, LinkStatus.online);
      expect(call.log, isEmpty);

      // И пока второй звонок только ждёт ответа — тоже.
      rig.helper.incoming('1005');
      await trySleep(tester, rig);
      expect(rig.helper.stops, 0);
    });

    engineTest('«уснуть» во время входящего, на который ещё не ответили, ничего не делает', (tester, rig) async {
      await rig.online();
      rig.helper.incoming('1001');
      await trySleep(tester, rig);
      expect(rig.helper.stops, 0);
      expect(rig.engine.link.value, LinkStatus.online);
    });

    engineTest('«уснуть», пока вызов ещё создаётся, тоже ничего не делает', (tester, rig) async {
      await rig.online();
      rig.engine.dial('1002');
      await tester.pump();
      // Библиотека вызов ещё не создала, но человек уже видит экран вызова — это звонок.
      await trySleep(tester, rig);
      expect(rig.helper.stops, 0);
      expect(rig.engine.link.value, LinkStatus.online);
      expect(rig.call?.number, '1002');
    });

    engineTest('закрытие движка во время двух звонков: трубку кладёт библиотека, ровно один раз на каждом', (
      tester,
      rig,
    ) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      legs.held.log.clear();
      legs.current.log.clear();

      rig.disposeEngine();
      await tester.pump();
      // Остановка библиотеки сама завершает звонки; второе завершение от движка — это второй BYE на АТС.
      expect(legs.current.log, ['terminate']);
      expect(legs.held.log, ['terminate']);
      expect(rig.helper.stops, 1);
    });

    engineTest('«Завершить» и сразу закрытие движка: трубку второй раз не кладём', (tester, rig) async {
      await rig.online();
      final ringing = rig.helper.incoming('1001');
      rig.engine.hangUp();
      rig.disposeEngine();
      await tester.pump();
      expect(ringing.log, ['terminate:603']);
    });

    engineTest('после закрытия запоздавшие события библиотеки ничего не трогают', (tester, rig) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      final helper = rig.helper;
      rig.disposeEngine();

      helper.end(legs.current);
      helper.end(legs.held);
      helper.incoming('1009');
      helper.transport(sip.TransportStateEnum.DISCONNECTED);
      helper.registration(sip.RegistrationStateEnum.REGISTRATION_FAILED, code: 503);
      helper.confirmRegistration();
      await tester.pump(const Duration(minutes: 2));
    });

    engineTest('закрытие посреди начала вызова: ответ библиотеки приходит уже в закрытый движок', (tester, rig) async {
      await rig.online();
      rig.helper.online = false;
      rig.engine.dial('1002');
      final shown = rig.call;
      rig.disposeEngine();
      await tester.pump();
      // Раньше здесь движок писал «звонка нет» в уже закрытое поле.
      expect(rig.call, shown, reason: 'после закрытия поля состояния никто не меняет');
      expect(rig.failures, isEmpty);
    });

    engineTest('«Завершить» в соединённом разговоре и сразу закрытие: уходит два «конца связи» — так устроена '
        'библиотека', (tester, rig) async {
      await rig.online();
      final call = await rig.talkOut(tester);
      rig.engine.hangUp();
      rig.disposeEngine();
      await tester.pump();
      // Тест не одобряет второй BYE, а записывает, что он есть, и почему движок его не убирает.
      // Первый шлёт наше «Завершить». Завершённой сессия после этого становится не сразу (rtc_session.dart,
      // terminate(): сначала BYE, потом `await _logCallStat()`, и только потом состояние «завершена»). Если
      // в этот промежуток остановить библиотеку, её UA.stop() (ua.dart) видит сессию ещё живой и зовёт terminate()
      // снова — это второй BYE, на который АТС отвечает «такого разговора нет» (481). Разговор к этому времени
      // уже завершён первым BYE, человек ничего не замечает.
      // Убрать его без правки библиотеки можно только одним способом — отложить остановку, пока не придёт событие
      // о конце звонка. Но тогда закрытие движка (а с ним снятие регистрации на АТС) зависело бы от события,
      // которое при закрытии приложения может и не успеть прийти. Лишний BYE безвреднее, чем не снятая регистрация.
      // Если библиотека это исправит (или движок научится ждать), здесь останется один 'terminate' — тест поправить.
      expect(call.log, ['terminate', 'terminate']);
    });

    engineTest('команды после закрытия ничего не делают: два звонка', (tester, rig) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      final helper = rig.helper;
      // Известен статус номера, за которым после закрытия следить «перестанут»: раньше это была запись в закрытое поле.
      rig.engine.watchPresence({'1003'});
      helper.notify(notifyAbout('1003', body: pidf(open: true)));
      expect(rig.engine.presence.value, isNotEmpty);
      rig.disposeEngine();
      await tester.pump();
      legs.current.log.clear();
      legs.held.log.clear();
      final shown = (rig.call, rig.other);
      final statuses = rig.engine.presence.value;

      await _everyCommand(rig.engine);
      await tester.pump(const Duration(seconds: 20));
      // Раньше часть команд писала в уже закрытые поля состояния (ошибка в отладочной сборке) и дёргала
      // завершённые звонки библиотеки.
      expect(legs.current.log, isEmpty);
      expect(legs.held.log, isEmpty);
      expect(helper.dials, hasLength(1));
      expect(helper.starts, 1);
      expect((rig.call, rig.other), shown, reason: 'после закрытия поля состояния никто не меняет');
      expect(rig.engine.presence.value, statuses);
      expect(rig.helpers, hasLength(1), reason: 'новое подключение не начато');
    });

    engineTest('команды после закрытия ничего не делают: звонка нет, входящий, вызов ещё создаётся', (
      tester,
      rig,
    ) async {
      await rig.online();
      rig.disposeEngine();
      await _everyCommand(rig.engine);
      await tester.pump(const Duration(seconds: 20));
      expect(rig.call, isNull);
      expect(rig.helper.dials, isEmpty);

      final ringing = Rig();
      addTearDown(ringing.close);
      await ringing.online();
      final incoming = ringing.helper.incoming('1001');
      ringing.disposeEngine();
      await tester.pump();
      incoming.log.clear();
      await _everyCommand(ringing.engine);
      await tester.pump(const Duration(seconds: 20));
      expect(incoming.log, isEmpty, reason: 'на звонок закрытого движка не отвечаем и трубку второй раз не кладём');

      final dialing = Rig();
      addTearDown(dialing.close);
      await dialing.online();
      dialing.engine.dial('1002');
      await tester.pump();
      final shown = dialing.call;
      dialing.disposeEngine();
      await _everyCommand(dialing.engine);
      await tester.pump(const Duration(seconds: 20));
      expect(dialing.call, shown);
      expect(dialing.helper.dials, hasLength(1));

      // Видеозвонок с выключенной камерой: «Камера» после закрытия её не включает и экран не трогает.
      final video = Rig();
      addTearDown(video.close);
      await video.online();
      video.engine.dial('1002', video: true);
      await tester.pump();
      video.helper.outgoing();
      video.engine.setCamera(false);
      final camera = video.camera.opened.single.camera!;
      expect(camera.enabled, isFalse);
      final muted = video.call;
      video.disposeEngine();
      await _everyCommand(video.engine);
      await tester.pump(const Duration(seconds: 20));
      expect(video.call, muted);
      expect(camera.enabled, isFalse);
    });

    engineTest('закрытие во время перевода: поздний ответ АТС и таймер ничего не трогают', (tester, rig) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      rig.engine.connectCalls();
      rig.disposeEngine();

      legs.held.session.referAccepted();
      await tester.pump(const Duration(seconds: 20));
    });
  });

  // Остановка подключения — это остановка библиотеки, а она при этом сама завершает все звонки. События об этом
  // до движка уже не доходят (подключение остановлено), поэтому звонки он убирает сам. Раньше экран разговора
  // оставался навсегда: «Завершить» его не убирал, потому что звонок в библиотеке уже был завершён.
  //
  // Отказ во входе (401, 403, 404) посреди звонков подключение сразу не останавливает: идущим звонкам регистрация
  // не нужна, а остановка положила бы на них трубку. Человек сразу видит «вход не принят», а подключение
  // останавливается, когда закончится последний звонок.
  group('подключение остановлено во время звонка', () {
    const authFailed = LinkStatus(LinkState.failed, LinkError.auth);

    engineTest(
      'отказ во входе посреди двух разговоров (пароль сменили): договорить дают, потом подключение остановлено',
      (tester, rig) async {
        await rig.online(keepTrying: true);
        final legs = await rig.twoCalls(tester);
        rig.engine.setSpeaker(true);
        await tester.pump();
        legs.held.log.clear();
        legs.current.log.clear();

        // Подделка, как sip_ua (registrator.dart, _registrationFailure()), следом шлёт «регистрация снята».
        rig.helper.registration(sip.RegistrationStateEnum.REGISTRATION_FAILED, code: 403);
        expect(rig.engine.link.value, authFailed, reason: 'об отказе человек узнаёт сразу');
        expect(rig.call?.number, '1005');
        expect(rig.other?.number, '1002');
        await tester.pump(const Duration(seconds: 5));
        expect(rig.helper.stops, 0, reason: 'остановка библиотеки положила бы трубку на обоих звонках');
        expect(legs.current.log, isEmpty);
        expect(legs.held.log, isEmpty);

        // Соединение мигнуло: библиотека переподключается сама (через 2 с — CONNECTING), соединилась и попробовала
        // войти снова, а сервер не ответил. Экран всё это время говорит «вход не принят»: это правда, пока АТС
        // не примет вход снова. Раньше CONNECTING менял его на «подключаемся».
        rig.helper.transport(sip.TransportStateEnum.DISCONNECTED);
        expect(rig.engine.link.value, authFailed);
        await tester.pump(FakeHelper.reconnectGap);
        expect(rig.engine.link.value, authFailed);
        rig.helper.transport(sip.TransportStateEnum.CONNECTED);
        rig.helper.registration(sip.RegistrationStateEnum.REGISTRATION_FAILED, code: 408);
        expect(rig.engine.link.value, authFailed);

        // Пароль не перебираем: повторов регистрации нет, сколько бы ни шёл разговор (сбой выше — тоже не повод).
        await tester.pump(const Duration(minutes: 5));
        expect(rig.helper.registers, 0);

        // Разговоры идут как обычно: кладём текущий — удержанный занимает его место и снимается с удержания.
        rig.engine.hangUp();
        await tester.pump();
        expect(legs.current.log, ['terminate']);
        expect(rig.call?.number, '1002');
        expect(rig.call?.held, isFalse);
        expect(rig.other, isNull);
        await tester.pump(const Duration(seconds: 5));
        expect(rig.helper.stops, 0, reason: 'один звонок ещё идёт');

        // Последний собеседник положил трубку — звонков нет, подключение остановлено.
        rig.helper.end(legs.held);
        await tester.pump();
        expect(rig.call, isNull);
        expect(rig.engine.routes.value, isEmpty, reason: 'список устройств звука после звонков не нужен');
        expect(rig.platform.speakerphone.last, isFalse, reason: 'громкая связь после звонка выключается');
        await tester.pump(const Duration(seconds: 1));
        expect(rig.helper.stops, 1);
        expect(rig.engine.link.value, authFailed);
        expect(rig.failures, isEmpty);
        // Класть трубку библиотеке было уже не на чем.
        expect(legs.current.log, ['terminate']);
        expect(legs.held.log, ['unhold']);

        // После этого новое подключение работает как обычно.
        await rig.online();
        final next = await rig.talkOut(tester, '1003');
        expect(next.log, isEmpty);
      },
    );

    engineTest('АТС снова приняла вход посреди разговора — подключение не останавливается', (tester, rig) async {
      await rig.online(keepTrying: true);
      final talk = await rig.talkOut(tester);

      rig.helper.registration(sip.RegistrationStateEnum.REGISTRATION_FAILED, code: 401);
      expect(rig.engine.link.value, authFailed);
      rig.helper.confirmRegistration();
      expect(rig.engine.link.value, LinkStatus.online);

      rig.helper.end(talk);
      await tester.pump(const Duration(seconds: 5));
      expect(rig.call, isNull);
      expect(rig.helper.stops, 0);
      expect(rig.engine.link.value, LinkStatus.online);
    });

    engineTest('отказ во входе, пока вызов ещё создаётся: вызов не обрываем, подключение остановится после него', (
      tester,
      rig,
    ) async {
      await rig.online(keepTrying: true);
      rig.engine.dial('1002', video: true);
      await tester.pump();
      final camera = rig.camera.opened.single;

      rig.helper.registration(sip.RegistrationStateEnum.REGISTRATION_FAILED, code: 401);
      expect(rig.engine.link.value, authFailed);
      expect(rig.call?.phase, CallPhase.outgoing);
      await tester.pump(const Duration(seconds: 5));
      expect(rig.helper.stops, 0);

      // Библиотека создала вызов, а человек передумал.
      final call = rig.helper.outgoing();
      rig.engine.hangUp();
      await tester.pump();
      expect(call.log, ['terminate']);
      expect(rig.call, isNull);
      expect(camera.disposed, isTrue, reason: 'камера вызова, который не состоялся, закрыта');
      await tester.pump(const Duration(seconds: 1));
      expect(rig.helper.stops, 1);
      expect(rig.failures, isEmpty);

      await rig.online();
      final next = await rig.talkOut(tester, '1003');
      expect(next.log, isEmpty);
    });

    engineTest('отказ во входе во время консультации: оба звонка остаются, остановка — после последнего', (
      tester,
      rig,
    ) async {
      await rig.online(keepTrying: true);
      final first = await rig.talkOut(tester);
      rig.engine.consult('1003');
      await tester.pump();
      expect(rig.other?.number, '1002');

      rig.helper.registration(sip.RegistrationStateEnum.REGISTRATION_FAILED, code: 404);
      expect(rig.call?.number, '1003');
      expect(rig.other?.number, '1002');

      // Консультация не состоялась — удержанный разговор вернулся на место.
      final consult = rig.helper.outgoing();
      rig.helper.fail(consult, cause: 'Busy', code: 486);
      await tester.pump(const Duration(seconds: 5));
      expect(rig.call?.number, '1002');
      expect(rig.helper.stops, 0);

      rig.helper.end(first);
      await tester.pump(const Duration(seconds: 1));
      expect(rig.call, isNull);
      expect(rig.helper.stops, 1);
      expect(rig.failures, [CallFailure.busy]);
    });

    engineTest('отказ во входе посреди перевода: перевод доходит до конца, трубку кладём по разу', (tester, rig) async {
      await rig.online(keepTrying: true);
      final legs = await rig.twoCalls(tester);
      rig.engine.connectCalls();

      rig.helper.registration(sip.RegistrationStateEnum.REGISTRATION_FAILED, code: 403);
      expect(rig.engine.link.value, authFailed);
      expect(rig.call?.number, '1005', reason: 'перевод идёт своим чередом');
      await tester.pump(const Duration(seconds: 5));
      expect(rig.helper.stops, 0);

      // АТС соединила собеседников: оба звонка убраны, на каждом трубку положили ровно один раз — в том числе
      // когда следом остановилось подключение (иначе на АТС ушёл бы второй «конец связи»).
      legs.held.session.referAccepted();
      await tester.pump();
      expect(rig.call, isNull);
      expect(rig.other, isNull);
      await tester.pump(const Duration(seconds: 1));
      expect(rig.helper.stops, 1);
      expect(legs.held.log.where((e) => e == 'terminate'), hasLength(1));
      expect(legs.current.log.where((e) => e == 'terminate'), hasLength(1));
      expect(rig.failures, isEmpty);
    });

    engineTest('звонки, которые остановка всё-таки застала, убраны: итога перевода не ждём, о сбое не сообщаем', (
      tester,
      rig,
    ) async {
      // Остановка поверх звонков бывает и без отказа во входе: новое подключение (ниже) или закрытие движка.
      // Здесь — перевод, начатый до нового подключения.
      await rig.online(keepTrying: true);
      final legs = await rig.twoCalls(tester);
      rig.engine.connectCalls();

      final result = rig.engine.connect(Rig.account, 'secret');
      expect(rig.call, isNull);
      expect(rig.other, isNull);
      rig.helper.confirmRegistration();
      expect(await result, LinkStatus.online);
      legs.held.session.referFailed();
      await tester.pump(const Duration(seconds: 20));
      expect(rig.failures, isEmpty, reason: 'звонков уже нет — «перевод не удался» говорить не о чем');

      // Отметка «идёт перевод» снята: в следующих звонках удержание и переводы снова работают.
      final next = await rig.twoCalls(tester);
      rig.engine.connectCalls();
      expect(next.held.session.refers, hasLength(1));
    });

    engineTest('новое подключение поверх разговора: звонок прежнего подключения убран, новое работает', (
      tester,
      rig,
    ) async {
      await rig.online();
      final talk = await rig.talkOut(tester);
      final old = rig.helper;

      final result = rig.engine.connect(Rig.account, 'secret');
      expect(old.stops, 1);
      expect(rig.call, isNull, reason: 'прежняя библиотека звонок завершила, а её событие сюда уже не дойдёт');
      await tester.pump();
      expect(talk.log, ['terminate']);

      rig.helper.confirmRegistration();
      expect(await result, LinkStatus.online);
      final next = await rig.talkOut(tester, '1003');
      expect(next.log, isEmpty);
      expect(rig.call?.number, '1003');
    });
  });
}

/// Все команды движка подряд — как если бы экран, не успевший закрыться, продолжал слать нажатия.
Future<void> _everyCommand(CallEngine engine) async {
  engine.dial('1009');
  engine.accept();
  engine.setMuted(true);
  engine.setHeld(true);
  engine.sendDtmf('1');
  engine.acceptOther();
  engine.rejectOther();
  engine.swap();
  engine.consult('1009');
  engine.transfer('1009');
  engine.connectCalls();
  engine.conference('8100');
  engine.setSpeaker(true);
  engine.setRoute(const AudioRoute(AudioKind.speaker));
  engine.setCamera(true);
  engine.switchCamera();
  engine.watchPresence({'1001'});
  engine.buildVideo(local: true);
  engine.buildVideo(local: false);
  engine.reject();
  engine.hangUp();
  await engine.sleep();
  expect(await engine.connect(Rig.account, 'secret'), LinkStatus.offline);
}

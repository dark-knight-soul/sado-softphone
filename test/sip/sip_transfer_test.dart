// Настоящий движок (SipEngine): переводы, которые делает АТС по нашей просьбе, — перевод без консультации,
// «Соединить» двух собеседников (перевод с консультацией) и объединение в конференцию. АТС играет тест:
// отвечает на REFER «перевела», «отказала» или молчит.
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sado/sip/models/audio_route.dart';
import 'package:sado/sip/models/call_failure.dart';
import 'package:sado/sip/models/call_info.dart';
import 'package:sado/sip/real/replaces.dart';
import 'package:sado/sip/real/sip_transfer.dart';
import 'package:sip_ua/sip_ua.dart' as sip;

import '../support/sip/engine_rig.dart';
import '../support/sip/fake_sip.dart';

void main() {
  group('transfer: перевод без консультации', () {
    engineTest('REFER уходит по текущему звонку; АТС перевела — кладём трубку', (tester, rig) async {
      await rig.online();
      final call = await rig.talkOut(tester);
      rig.engine.transfer('10 03');
      final (to, options) = call.session.refers.single;
      expect(to, '1003');
      expect(options?['replaces'], isNull, reason: 'обычный перевод, без Replaces');
      expect(rig.call?.phase, CallPhase.active, reason: 'пока АТС не ответила, разговор продолжается');

      call.session.referAccepted();
      await tester.pump();
      expect(call.log, ['refer:1003', 'terminate'], reason: 'порядок важен: трубку кладём только после итога АТС');
      expect(rig.call, isNull);
      expect(rig.failures, isEmpty);
    });

    for (final (name, answer) in <(String, void Function(FakeSession))>[
      ('новая сторона не ответила', (s) => s.referFailed()),
      ('АТС отказала в самом переводе', (s) => s.referRejected()),
    ]) {
      engineTest('$name — разговор продолжается, человек узнаёт о сбое', (tester, rig) async {
        await rig.online();
        final call = await rig.talkOut(tester);
        final before = rig.call;
        rig.engine.transfer('1003');

        answer(call.session);
        await tester.pump();
        expect(rig.call, before);
        expect(call.log, ['refer:1003']);
        expect(rig.failures, [CallFailure.transfer]);
      });
    }

    engineTest('АТС молчит 15 секунд — считаем, что не вышло', (tester, rig) async {
      await rig.online();
      await rig.talkOut(tester);
      rig.engine.transfer('1003');
      await tester.pump(const Duration(seconds: 14));
      expect(rig.failures, isEmpty);
      await tester.pump(const Duration(seconds: 2));
      expect(rig.failures, [CallFailure.transfer]);
      expect(rig.call?.phase, CallPhase.active);
    });

    engineTest('звонок ещё не готов к переводу или адрес не разобрался — сбой «перевод», а не исключение', (
      tester,
      rig,
    ) async {
      await rig.online();
      final call = await rig.talkOut(tester);
      call.session.referUnavailable = true;
      rig.engine.transfer('1003');
      await tester.pump();
      expect(rig.failures, [CallFailure.transfer]);

      call.session
        ..referUnavailable = false
        ..referThrows = true;
      rig.engine.transfer('1003');
      await tester.pump();
      expect(rig.failures, [CallFailure.transfer, CallFailure.transfer]);
      expect(rig.call?.phase, CallPhase.active);
    });

    engineTest('повторный перевод и консультация, пока АТС не ответила, не начинаются', (tester, rig) async {
      await rig.online();
      final call = await rig.talkOut(tester);
      rig.engine.transfer('1003');
      rig.engine.transfer('1004');
      rig.engine.consult('1005');
      await tester.pump();
      expect(call.session.refers, hasLength(1));
      expect(rig.helper.dials, hasLength(1));
      expect(rig.other, isNull);

      // После отказа АТС можно попробовать ещё раз.
      call.session.referFailed();
      await tester.pump();
      rig.engine.transfer('1004');
      expect(call.session.refers.last.$1, '1004');
    });

    engineTest('собеседник положил трубку, пока АТС переводила, — о сбое перевода не сообщаем', (tester, rig) async {
      await rig.online();
      final call = await rig.talkOut(tester);
      rig.engine.transfer('1003');
      rig.helper.end(call);
      expect(rig.call, isNull);
      await tester.pump(const Duration(seconds: 16));
      expect(rig.failures, isEmpty, reason: 'звонка уже нет — «перевод не удался» говорить не о чем');
    });

    engineTest('собеседник положил трубку посреди перевода — ответа АТС больше не ждём, кнопки работают сразу', (
      tester,
      rig,
    ) async {
      await rig.online();
      final call = await rig.talkOut(tester);
      rig.engine.transfer('1003');
      rig.helper.end(call);
      // Только очередь событий, без 15 секунд ожидания.
      await tester.pump();

      final next = await rig.talkOut(tester, '1004');
      rig.engine.setHeld(true);
      expect(next.log, ['hold'], reason: 'раньше «Удержать» молчала до 15 секунд: движок всё ещё ждал итога перевода');
      expect(rig.failures, isEmpty);
    });

    engineTest('второй разговор на удержании, текущий положил трубку посреди своего перевода — удержанный сразу '
        'возвращается в разговор', (tester, rig) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      legs.held.log.clear();
      rig.engine.transfer('1003');

      // АТС итога не прислала: собеседник просто положил трубку.
      rig.helper.end(legs.current);
      expect(rig.call?.number, '1002');
      await tester.pump();
      expect(legs.held.log, ['unhold'], reason: 'раньше он оставался на удержании, пока не истекут 15 секунд');
      expect(rig.call?.held, isFalse);
      expect(rig.failures, isEmpty, reason: 'переводить было уже некого');

      // «Удержать» и «Поменять» снова работают.
      rig.engine.setHeld(true);
      expect(legs.held.log, ['unhold', 'hold'], reason: 'порядок важен: сняли с удержания, потом удержали снова');
    });

    engineTest('второй разговор на удержании: текущий перевели — удержанный возвращается в разговор', (
      tester,
      rig,
    ) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      legs.held.log.clear();
      rig.engine.transfer('1003');

      legs.current.session.referAccepted();
      await tester.pump();
      expect(rig.call?.number, '1002');
      expect(rig.call?.held, isFalse);
      expect(legs.held.log, ['unhold']);
      expect(rig.other, isNull);
      expect(rig.failures, isEmpty);
    });
  });

  group('SipTransfer отдельно от движка', () {
    test('сбой посреди перевода не оставляет отметку «идёт перевод» навсегда', () async {
      final call = FakeCall(FakeHelper(), 'out-1', sip.Direction.outgoing, '1002');
      // Разговор соединён: иначе библиотека (и подделка) перевести его не даст.
      call.session.established = true;
      final info = ValueNotifier<CallInfo?>(const CallInfo(phase: CallPhase.active, number: '1002', incoming: false));
      var failures = 0;
      final transfer = SipTransfer(
        call: info,
        other: ValueNotifier<CallInfo?>(null),
        current: () => call,
        held: () => null,
        // Движок не смог убрать переведённый звонок.
        drop: (_) => throw StateError('сбой'),
        resume: (_) {},
        dial: (_, {name, required route}) {},
        connected: () => true,
        failed: (_) => failures++,
        done: () {},
      );

      transfer.blind('1003');
      expect(transfer.busy, isTrue);
      call.session.referAccepted();
      await pumpEventQueue();
      // Иначе «Удержать», «Поменять» и новые переводы не работали бы до перезапуска приложения.
      expect(transfer.busy, isFalse);
      expect(failures, 1);
      transfer.close();
    });

    test('отказ, пришедший прямо во время refer() (сокет оборвался), не теряется — 15 секунд не ждём', () async {
      final helper = FakeHelper()..transport(sip.TransportStateEnum.DISCONNECTED);
      final call = FakeCall(helper, 'out-1', sip.Direction.outgoing, '1002');
      call.session.established = true;
      final failures = <CallFailure>[];
      final transfer = SipTransfer(
        call: ValueNotifier<CallInfo?>(const CallInfo(phase: CallPhase.active, number: '1002', incoming: false)),
        other: ValueNotifier<CallInfo?>(null),
        current: () => call,
        held: () => null,
        drop: (_) {},
        resume: (_) {},
        dial: (_, {name, required route}) {},
        // Сокет считается живым, а отправка всё равно не удалась (умер прямо в этот миг): REFER уходит в библиотеку.
        connected: () => true,
        failed: failures.add,
        done: () {},
      );

      transfer.blind('1003');
      await pumpEventQueue();
      // Раньше подписка ставилась после refer() и отказ пропускала: «идёт перевод» держалось 15 секунд.
      expect(transfer.busy, isFalse);
      expect(failures, [CallFailure.transfer]);
      expect(call.session.refers, hasLength(1));
      transfer.close();
    });

    test('REFER при оборванном сокете не отправляется: сразу «нет связи», 15 секунд не ждём', () async {
      final helper = FakeHelper();
      final first = FakeCall(helper, 'out-1', sip.Direction.outgoing, '1002');
      final second = FakeCall(helper, 'in-2', sip.Direction.incoming, '1005');
      first.session.established = true;
      second.session.established = true;
      sip.Call? parked = first;
      final other = ValueNotifier<CallInfo?>(
        const CallInfo(phase: CallPhase.active, number: '1002', incoming: false, held: true),
      );
      final failures = <CallFailure>[];
      var dials = 0;
      final transfer = SipTransfer(
        call: ValueNotifier<CallInfo?>(
          CallInfo(phase: CallPhase.active, number: '1005', incoming: true, since: DateTime(2026)),
        ),
        other: other,
        current: () => second,
        held: () => parked,
        // Движок убирает переведённый удержанный звонок.
        drop: (legs) {
          if (!legs.contains(parked)) return;
          parked = null;
          other.value = null;
        },
        resume: (_) {},
        dial: (_, {name, required route}) => dials++,
        connected: () => helper.transportUp,
        failed: failures.add,
        done: () {},
      );

      // Первого АТС перевела в комнату, и тут же оборвался сокет — второй REFER ушёл бы в мёртвый сокет.
      transfer.conference('8100');
      first.session.referAccepted();
      helper.transport(sip.TransportStateEnum.DISCONNECTED);
      await pumpEventQueue();
      // Библиотеку не звали: она отказала бы прямо внутри refer(), а подписку на ход перевода оставила бы висеть.
      expect(second.session.refers, isEmpty);
      expect(failures, [CallFailure.offline]);
      expect(transfer.busy, isFalse);
      expect(dials, 0, reason: 'второй не в комнате — сами туда не идём');
      transfer.close();
    });
  });

  group('connectCalls: «Соединить»', () {
    engineTest('REFER уходит по удержанному звонку: адрес текущего собеседника и метки разговора с ним', (
      tester,
      rig,
    ) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      legs.current.session
        ..callId = 'abc'
        ..fromTag = 'their-tag'
        ..toTag = 'our-tag';

      rig.engine.connectCalls();
      expect(legs.current.session.refers, isEmpty, reason: 'по текущему звонку REFER не шлём');
      final (to, options) = legs.held.session.refers.single;
      expect(to, 'sip:1005@pbx.test');
      final replaces = options!['replaces'] as ReplacesOf;
      expect(replaces.call_id, 'abc');
      // Текущий звонок пришёл к нам, поэтому наша метка стоит в To, а метка АТС — во From (RFC 3891).
      expect(replaces.to_tag, 'their-tag');
      expect(replaces.from_tag, 'our-tag');
      // Пока АТС не ответила, оба звонка на месте.
      expect(rig.call?.number, '1005');
      expect(rig.other?.number, '1002');
    });

    engineTest('АТС соединила — оба звонка убраны с этого телефона, сбоя нет', (tester, rig) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      legs.held.log.clear();
      legs.current.log.clear();
      rig.engine.connectCalls();

      legs.held.session.referAccepted();
      await tester.pump();
      expect(rig.call, isNull);
      expect(rig.other, isNull);
      expect(legs.held.log, contains('terminate'));
      expect(legs.current.log, contains('terminate'));
      expect(legs.held.log, isNot(contains('unhold')), reason: 'удержанного не «оживляем» перед завершением');
      expect(rig.failures, isEmpty);
      expect(rig.engine.routes.value, isEmpty);
    });

    engineTest('АТС уже сама завершила звонки — второй раз трубку не кладём', (tester, rig) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      legs.held.log.clear();
      legs.current.log.clear();
      rig.engine.connectCalls();

      legs.held.session.referAccepted();
      // АТС закрыла оба разговора раньше, чем движок разобрал её итог: событий о конце до него ещё не дошло.
      legs.held.session.ended = true;
      legs.current.session.ended = true;
      await tester.pump();
      expect(rig.call, isNull);
      expect(rig.other, isNull);
      expect(legs.held.log, isNot(contains('terminate')));
      expect(legs.current.log, isEmpty);
    });

    for (final (name, answer) in <(String, void Function(FakeSession))>[
      ('новая сторона не ответила', (s) => s.referFailed()),
      ('АТС отказала в самом переводе', (s) => s.referRejected()),
    ]) {
      engineTest('$name — оба звонка остаются как были, сбой «перевод»', (tester, rig) async {
        await rig.online();
        final legs = await rig.twoCalls(tester);
        final before = (rig.call, rig.other);
        legs.held.log.clear();
        legs.current.log.clear();
        rig.engine.connectCalls();

        answer(legs.held.session);
        await tester.pump();
        expect((rig.call, rig.other), before);
        expect(legs.held.log, ['refer:sip:1005@pbx.test']);
        expect(legs.current.log, isEmpty);
        expect(rig.failures, [CallFailure.transfer]);
      });
    }

    engineTest('АТС молчит 15 секунд — считаем, что не вышло; раньше срока не сдаёмся', (tester, rig) async {
      await rig.online();
      await rig.twoCalls(tester);
      final before = (rig.call, rig.other);
      rig.engine.connectCalls();

      await tester.pump(const Duration(seconds: 14));
      expect(rig.failures, isEmpty);
      await tester.pump(const Duration(seconds: 2));
      expect(rig.failures, [CallFailure.transfer]);
      expect((rig.call, rig.other), before);
    });

    engineTest('ответ АТС после истечения срока уже ничего не меняет', (tester, rig) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      rig.engine.connectCalls();
      await tester.pump(const Duration(seconds: 16));
      expect(rig.failures, [CallFailure.transfer]);

      legs.held.session.referAccepted();
      await tester.pump();
      expect(rig.call?.number, '1005');
      expect(rig.other?.number, '1002');
      expect(rig.failures, [CallFailure.transfer]);
    });

    engineTest('REFER не удалось отправить — сбой сразу, звонки на месте', (tester, rig) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      legs.held.session.referUnavailable = true;
      rig.engine.connectCalls();
      await tester.pump();
      expect(rig.failures, [CallFailure.transfer]);

      legs.held.session
        ..referUnavailable = false
        ..referThrows = true;
      rig.engine.connectCalls();
      await tester.pump();
      expect(rig.failures, [CallFailure.transfer, CallFailure.transfer]);
      expect(rig.call?.number, '1005');
      expect(rig.other?.number, '1002');

      // После сбоя можно попробовать ещё раз.
      legs.held.session.referThrows = false;
      rig.engine.connectCalls();
      expect(legs.held.session.refers, hasLength(1));
    });

    engineTest('у разговора ещё нет меток — соединять нечем, сбой сразу', (tester, rig) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      legs.current.session.toTag = null;
      rig.engine.connectCalls();
      await tester.pump();
      expect(legs.held.session.refers, isEmpty);
      expect(rig.failures, [CallFailure.transfer]);
    });

    engineTest('пока АТС не ответила, второе «Соединить», «Объединить» и консультация недоступны', (tester, rig) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      rig.engine.connectCalls();
      rig.engine.connectCalls();
      rig.engine.conference('8100');
      expect(legs.held.session.refers, hasLength(1));
      expect(legs.current.session.refers, isEmpty);

      // Текущий кончился, остался один звонок — но перевод ещё идёт, консультацию не начинаем.
      rig.helper.end(legs.current);
      rig.engine.consult('1003');
      await tester.pump();
      expect(rig.helper.dials, hasLength(1));
      expect(rig.other, isNull);
    });

    engineTest('пока АТС не ответила, удержание не трогаем: «Поменять» и «Удержать» ничего не делают', (
      tester,
      rig,
    ) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      final before = (rig.call, rig.other);
      legs.held.log.clear();
      legs.current.log.clear();
      rig.engine.connectCalls();

      // Снятие удержанного с удержания посреди перевода ему помешало бы.
      rig.engine.swap();
      rig.engine.setHeld(true);
      rig.engine.setHeld(false);
      expect(legs.current.log, isEmpty);
      expect(legs.held.log, ['refer:sip:1005@pbx.test']);
      expect((rig.call, rig.other), before);

      // АТС отказала — кнопки снова работают.
      legs.held.session.referFailed();
      await tester.pump();
      rig.engine.swap();
      expect(legs.current.log, ['hold']);
      expect(legs.held.log, ['refer:sip:1005@pbx.test', 'unhold'], reason: 'снят с удержания только после отказа АТС');
      expect(rig.call?.number, '1002');
    });

    engineTest('пока ждали, текущий положил трубку: удержанного не трогаем, а после отказа АТС возвращаем в разговор', (
      tester,
      rig,
    ) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      legs.held.log.clear();
      rig.engine.connectCalls();

      rig.helper.end(legs.current);
      expect(rig.call?.number, '1002');
      expect(rig.call?.held, isTrue, reason: 'снятие с удержания помешало бы переводу');
      expect(legs.held.log, isNot(contains('unhold')));

      legs.held.session.referFailed();
      await tester.pump();
      expect(legs.held.log, contains('unhold'));
      expect(rig.call?.held, isFalse);
      expect(rig.failures, [CallFailure.transfer]);
    });

    engineTest('пока ждали, текущий положил трубку, а АТС всё же перевела — звонков не остаётся', (tester, rig) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      rig.engine.connectCalls();
      rig.helper.end(legs.current);

      legs.held.session.referAccepted();
      await tester.pump();
      expect(rig.call, isNull);
      expect(rig.other, isNull);
      expect(rig.failures, isEmpty);
    });

    engineTest('«Завершить», пока АТС соединяет: удержанный занимает место текущего, после отказа АТС — в разговор', (
      tester,
      rig,
    ) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      legs.held.log.clear();
      legs.current.log.clear();
      rig.engine.connectCalls();

      rig.engine.hangUp();
      await tester.pump();
      expect(legs.current.log, ['terminate']);
      expect(rig.call?.number, '1002');
      expect(rig.call?.held, isTrue, reason: 'его сейчас переводят — с удержания не снимаем');
      expect(legs.held.log, isNot(contains('unhold')));

      legs.held.session.referFailed();
      await tester.pump();
      expect(legs.held.log, contains('unhold'));
      expect(rig.call?.held, isFalse);
      expect(rig.failures, [CallFailure.transfer]);
      expect(rig.helper.dials, hasLength(1), reason: '«Соединить» никуда сам не звонит');
    });

    engineTest('человек положил оба звонка, пока АТС соединяла, — сбоя нет', (tester, rig) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      rig.engine.connectCalls();

      rig.engine.hangUp();
      await tester.pump();
      expect(rig.call?.number, '1002');
      // Второе «Завершить» — уже не двойной клик: человек кладёт и удержанного.
      await tester.pump(const Duration(seconds: 1));
      rig.engine.hangUp();
      await tester.pump();
      expect(rig.call, isNull);
      expect(rig.other, isNull);
      expect(legs.held.log.where((e) => e == 'terminate'), hasLength(1));
      expect(rig.failures, isEmpty, reason: 'раньше здесь показывался «перевод не удался»');

      // Запоздавший ответ АТС ничего не меняет, а следующий перевод начинается как обычно.
      legs.held.session.referFailed();
      await tester.pump(const Duration(seconds: 16));
      expect(rig.failures, isEmpty);
      final next = await rig.twoCalls(tester);
      rig.engine.connectCalls();
      expect(next.held.session.refers, hasLength(1));
    });

    engineTest('после неудачного перевода удержанный возвращается сам, когда текущий кончается', (tester, rig) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      rig.engine.connectCalls();
      legs.held.session.referFailed();
      await tester.pump();
      legs.held.log.clear();

      rig.helper.end(legs.current);
      expect(legs.held.log, ['unhold'], reason: 'перевод закончился — обычные правила двух звонков снова действуют');
      expect(rig.call?.held, isFalse);
    });

    engineTest('нужны два соединённых разговора', (tester, rig) async {
      await rig.online();
      rig.engine.connectCalls();
      final first = await rig.talkOut(tester);
      rig.engine.connectCalls();
      expect(first.session.refers, isEmpty);

      // Второй ещё только звонит.
      rig.helper.incoming('1005');
      rig.engine.connectCalls();
      expect(first.session.refers, isEmpty);

      // На второй ответили, но он ещё не соединился.
      rig.engine.acceptOther();
      rig.engine.connectCalls();
      expect(first.session.refers, isEmpty);
      await tester.pump();
      expect(rig.failures, isEmpty);
    });

    engineTest('вызов «Сначала поговорить», на который ещё не ответили, соединять нельзя', (tester, rig) async {
      await rig.online();
      final first = await rig.talkOut(tester);
      rig.engine.consult('1003');
      await tester.pump();
      final second = rig.helper.outgoing();
      rig.engine.connectCalls();
      expect(first.session.refers, isEmpty);

      rig.helper.confirm(second);
      rig.engine.connectCalls();
      final (to, options) = first.session.refers.single;
      expect(to, 'sip:1003@pbx.test');
      // Текущий звонок начали мы — метки идут как есть.
      final replaces = options!['replaces'] as ReplacesOf;
      expect(replaces.to_tag, 'to-tag');
      expect(replaces.from_tag, 'from-tag');
      await tester.pump();
    });
  });

  group('conference: объединение в конференцию', () {
    engineTest('оба собеседника уходят в комнату, потом входим сами', (tester, rig) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      legs.held.log.clear();
      legs.current.log.clear();

      rig.engine.conference('*8100', name: 'Конференция');
      // Первым уходит удержанный: текущий разговор при этом не прерывается.
      expect(legs.held.session.refers.single.$1, '*8100');
      expect(legs.held.session.refers.single.$2?['replaces'], isNull, reason: 'обычный перевод, без Replaces');
      expect(legs.current.session.refers, isEmpty);
      expect(rig.call?.number, '1005');

      legs.held.session.referAccepted();
      await tester.pump();
      expect(rig.other, isNull);
      expect(legs.held.log, contains('terminate'));
      expect(rig.call?.number, '1005');
      expect(legs.current.session.refers.single.$1, '*8100');

      legs.current.session.referAccepted();
      await tester.pump();
      expect(legs.current.log, contains('terminate'));
      // Оба в комнате — звоним туда сами.
      expect(rig.call?.phase, CallPhase.outgoing);
      expect(rig.call?.number, '*8100');
      expect(rig.call?.name, 'Конференция');
      expect(rig.other, isNull);
      expect(rig.helper.dials.last.target, '*8100');
      expect(rig.failures, isEmpty);

      final room = rig.helper.outgoing();
      rig.helper.confirm(room);
      await tester.pump();
      expect(rig.call?.phase, CallPhase.active);
    });

    engineTest('АТС не перевела первого — оба звонка как были, можно попробовать снова', (tester, rig) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      final before = (rig.call, rig.other);
      rig.engine.conference('8100');

      legs.held.session.referFailed();
      await tester.pump();
      expect((rig.call, rig.other), before);
      expect(legs.current.session.refers, isEmpty);
      expect(rig.failures, [CallFailure.transfer]);

      rig.engine.conference('8100');
      expect(legs.held.session.refers, hasLength(2));
    });

    engineTest('АТС не перевела первого, а текущий за это время положил трубку — удержанный возвращается в разговор', (
      tester,
      rig,
    ) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      rig.engine.conference('8100');
      rig.helper.end(legs.current);
      expect(rig.call?.held, isTrue, reason: 'его сейчас переводят — с удержания не снимаем');
      legs.held.log.clear();

      legs.held.session.referFailed();
      await tester.pump();
      // То же, что при «Соединить»: перевод не вышел — человек не должен остаться с молчащим звонком на удержании.
      expect(legs.held.log, ['unhold']);
      expect(rig.call?.number, '1002');
      expect(rig.call?.held, isFalse);
      expect(rig.failures, [CallFailure.transfer]);
      expect(rig.helper.dials, hasLength(1), reason: 'в комнату не идём');
    });

    engineTest('пока идёт объединение, «Поменять» и «Удержать» ничего не делают', (tester, rig) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      legs.current.log.clear();
      rig.engine.conference('8100');
      rig.engine.swap();
      rig.engine.setHeld(true);
      expect(legs.current.log, isEmpty);
      expect(rig.call?.number, '1005');

      // Идёт перевод второго собеседника — удержание по-прежнему не трогаем.
      legs.held.session.referAccepted();
      await tester.pump();
      rig.engine.setHeld(true);
      expect(legs.current.log, ['refer:8100']);
    });

    engineTest('вход в комнату — новый звонок со своим номером', (tester, rig) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      final ids = {rig.call!.id, rig.other!.id};
      expect(ids, hasLength(2));

      rig.engine.conference('8100');
      legs.held.session.referAccepted();
      await tester.pump();
      legs.current.session.referAccepted();
      await tester.pump();
      // По этому номеру система звонков телефона отличает новый звонок от только что законченных.
      expect(rig.call?.number, '8100');
      expect(ids, isNot(contains(rig.call!.id)));
      expect(rig.call!.id, isNot(0));
    });

    engineTest('громкая связь после объединения остаётся включённой — без щелчка', (tester, rig) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      rig.engine.setSpeaker(true);
      await tester.pump();
      expect(rig.call?.route, AudioKind.speaker);

      rig.engine.conference('8100');
      legs.held.session.referAccepted();
      await tester.pump();
      rig.platform.calls.clear();
      final deviceLists = <int>[];
      rig.engine.routes.addListener(() => deviceLists.add(rig.engine.routes.value.length));
      legs.current.session.referAccepted();
      await tester.pump();
      expect(rig.call?.number, '8100');
      expect(rig.call?.route, AudioKind.speaker, reason: 'раньше звук молча возвращался в трубку');
      // Раньше конец прежнего разговора выключал громкую связь, а вызов в комнату через миг включал её снова.
      expect(rig.platform.speakerphone, isNot(contains(false)));
      expect(deviceLists, isNot(contains(0)), reason: 'список устройств на экране звонка не пропадает');
      expect(rig.platform.selected, ['speaker']);

      final room = rig.helper.outgoing();
      rig.helper.confirm(room);
      await tester.pump();
      expect(rig.call?.route, AudioKind.speaker);
      expect(rig.platform.speakerphone, isNot(contains(false)));
      expect(rig.platform.speakerphone.last, isTrue, reason: 'когда звук пошёл, выбор повторяем');
    });

    engineTest('второй положил трубку посреди объединения — громкая связь в комнате остаётся, без щелчка', (
      tester,
      rig,
    ) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      rig.engine.setSpeaker(true);
      await tester.pump();
      rig.engine.conference('8100');
      legs.held.session.referAccepted();
      await tester.pump();
      rig.platform.calls.clear();

      rig.helper.end(legs.current);
      await tester.pump();
      expect(rig.call?.number, '8100');
      expect(rig.call?.route, AudioKind.speaker);
      expect(rig.platform.speakerphone, isNot(contains(false)));
    });

    engineTest('«Завершить», пока АТС переводит первого: текущий кладём, первого убираем, в комнату не звоним', (
      tester,
      rig,
    ) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      rig.engine.setSpeaker(true);
      await tester.pump();
      legs.current.log.clear();
      rig.engine.conference('8100');

      rig.engine.hangUp();
      await tester.pump();
      expect(legs.current.log, ['terminate']);
      expect(rig.call?.number, '1002', reason: 'удержанный занимает место текущего');
      expect(rig.call?.held, isTrue, reason: 'его сейчас переводят — с удержания не снимаем');
      rig.platform.calls.clear();

      legs.held.session.referAccepted();
      await tester.pump();
      expect(legs.held.log, contains('terminate'), reason: 'первый уже в комнате');
      expect(rig.call, isNull);
      expect(rig.other, isNull);
      expect(rig.helper.dials, hasLength(1), reason: 'человек сам завершил — в комнату не звоним');
      expect(legs.current.session.refers, isEmpty);
      expect(rig.failures, isEmpty, reason: 'так решил человек, это не сбой');
      // Звук держали ради комнаты; вызова нет — отпускаем, как после любого последнего звонка.
      expect(rig.platform.speakerphone, [false]);
      expect(rig.engine.routes.value, isEmpty);

      // Следующее объединение снова входит в комнату: отметка «Завершить» живёт одно объединение.
      final next = await rig.twoCalls(tester);
      rig.engine.conference('8100');
      next.held.session.referAccepted();
      await tester.pump();
      next.current.session.referAccepted();
      await tester.pump();
      expect(rig.call?.number, '8100');
      expect(rig.helper.dials.last.target, '8100');
    });

    engineTest('«Завершить», пока АТС переводит первого, а она отказала — удержанный возвращается в разговор', (
      tester,
      rig,
    ) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      legs.held.log.clear();
      rig.engine.conference('8100');
      rig.engine.hangUp();
      await tester.pump();

      legs.held.session.referFailed();
      await tester.pump();
      expect(legs.held.log, ['refer:8100', 'unhold']);
      expect(rig.call?.number, '1002');
      expect(rig.call?.held, isFalse);
      expect(rig.failures, [CallFailure.transfer], reason: 'человек должен понять, почему первый снова на линии');
      expect(rig.helper.dials, hasLength(1));
    });

    engineTest('человек положил оба звонка, пока АТС переводила первого, — сбоя нет, в комнату не звоним', (
      tester,
      rig,
    ) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      rig.engine.conference('8100');

      rig.engine.hangUp();
      await tester.pump(const Duration(seconds: 1));
      expect(rig.call?.number, '1002');
      rig.engine.hangUp();
      await tester.pump();
      expect(rig.call, isNull);
      expect(legs.held.log.where((e) => e == 'terminate'), hasLength(1));
      expect(rig.failures, isEmpty, reason: 'звонков нет по воле человека — это не сбой');
      expect(rig.helper.dials, hasLength(1));
      expect(rig.engine.routes.value, isEmpty, reason: 'звук после последнего звонка отпущен');

      legs.held.session.referAccepted();
      await tester.pump();
      expect(rig.call, isNull);
      expect(rig.helper.dials, hasLength(1));
      expect(rig.failures, isEmpty);
    });

    engineTest('«Завершить», пока АТС переводит второго, — в комнату не звоним, звук отпускаем', (tester, rig) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      rig.engine.setSpeaker(true);
      await tester.pump();
      rig.engine.conference('8100');
      legs.held.session.referAccepted();
      await tester.pump();
      expect(legs.current.session.refers, hasLength(1), reason: 'теперь переводим второго');
      legs.current.log.clear();
      rig.platform.calls.clear();

      rig.engine.hangUp();
      await tester.pump();
      expect(legs.current.log, ['terminate'], reason: 'трубку кладём один раз');
      expect(rig.call, isNull);
      // Раньше движок сам звонил в комнату после «Завершить». Если трубку кладёт собеседник, в комнату идём
      // (см. «второй положил трубку посреди объединения»).
      expect(rig.helper.dials, hasLength(1));
      expect(rig.failures, isEmpty);
      expect(rig.platform.speakerphone, [false]);
      expect(rig.engine.routes.value, isEmpty);

      // Запоздавший ответ АТС ничего не меняет.
      legs.current.session.referAccepted();
      await tester.pump();
      expect(rig.call, isNull);
      expect(rig.helper.dials, hasLength(1));
      expect(legs.current.log, ['terminate']);
    });

    engineTest('в комнату не вошли — громкая связь выключается, как после любого последнего звонка', (
      tester,
      rig,
    ) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      rig.engine.setSpeaker(true);
      await tester.pump();
      rig.engine.conference('8100');
      legs.held.session.referAccepted();
      await tester.pump();
      rig.platform.calls.clear();

      // Второго АТС перевела, и тут же оборвался сокет: звонить в комнату не через что.
      legs.current.session.referAccepted();
      rig.helper.transport(sip.TransportStateEnum.DISCONNECTED);
      await tester.pump();
      expect(rig.call, isNull);
      expect(rig.failures, [CallFailure.offline]);
      // Звук держали ради вызова в комнату; вызова нет — отпускаем, иначе следующий звонок начался бы на громкой.
      expect(rig.platform.speakerphone, [false]);
      expect(rig.engine.routes.value, isEmpty);
    });

    engineTest('входящий, пока АТС переводит второго собеседника, получает «занято» — в комнату входим', (
      tester,
      rig,
    ) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      rig.engine.conference('8100');
      legs.held.session.referAccepted();
      await tester.pump();
      expect(rig.other, isNull, reason: 'место второго звонка свободно');

      // Раньше он занимал это место, а после перевода второго — и место текущего: в комнату мы не шли, сбой молча.
      final stranger = rig.helper.incoming('1007');
      expect(stranger.log.first, 'terminate:486');
      expect(rig.other, isNull);
      expect(rig.call?.number, '1005');

      legs.current.session.referAccepted();
      await tester.pump();
      expect(rig.call?.phase, CallPhase.outgoing);
      expect(rig.call?.number, '8100');
      expect(rig.helper.dials, hasLength(2));
      expect(rig.failures, isEmpty);
    });

    engineTest('второй положил трубку посреди объединения и тут же позвонил другой — «занято», в комнату входим', (
      tester,
      rig,
    ) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      rig.engine.conference('8100');
      legs.held.session.referAccepted();
      await tester.pump();

      rig.helper.end(legs.current);
      // Экран пуст, пока движок не узнал, что переводить больше некого (тот же такт, чуть позже).
      expect(rig.call, isNull);
      final stranger = rig.helper.incoming('1007');
      expect(stranger.log.first, 'terminate:486');
      expect(rig.call, isNull);

      await tester.pump();
      expect(rig.call?.phase, CallPhase.outgoing);
      expect(rig.call?.number, '8100');
      expect(rig.failures, isEmpty);
    });

    engineTest('после объединения входящие снова принимаются', (tester, rig) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      rig.engine.conference('8100');
      legs.held.session.referAccepted();
      await tester.pump();
      legs.current.session.referAccepted();
      await tester.pump();
      rig.helper.confirm(rig.helper.outgoing());
      await tester.pump();
      expect(rig.call?.phase, CallPhase.active);

      final next = rig.helper.incoming('1007');
      expect(next.log, isEmpty, reason: '«занято» только пока идёт объединение');
      expect(rig.other?.number, '1007');
    });

    engineTest('обычный вызов после разговора на громкой связи начинается «в ухо»', (tester, rig) async {
      await rig.online();
      final call = await rig.talkOut(tester);
      rig.engine.setSpeaker(true);
      await tester.pump();
      rig.helper.end(call);

      rig.engine.dial('1003');
      await tester.pump();
      expect(rig.call?.route, AudioKind.earpiece, reason: 'звук сохраняется только при входе в комнату конференции');
    });

    engineTest('АТС молчит — через 15 секунд сбой, звонки на месте', (tester, rig) async {
      await rig.online();
      await rig.twoCalls(tester);
      rig.engine.conference('8100');
      await tester.pump(const Duration(seconds: 16));
      expect(rig.failures, [CallFailure.transfer]);
      expect(rig.call?.number, '1005');
      expect(rig.other?.number, '1002');
    });

    engineTest('первого перевела, второго — нет: разговор со вторым продолжается', (tester, rig) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      rig.engine.conference('8100');
      legs.held.session.referAccepted();
      await tester.pump();

      legs.current.session.referRejected();
      await tester.pump();
      expect(rig.call?.number, '1005');
      expect(rig.call?.phase, CallPhase.active);
      expect(rig.other, isNull);
      expect(rig.failures, [CallFailure.transfer]);
      expect(rig.helper.dials, hasLength(1), reason: 'в комнату сами не идём');
    });

    engineTest('текущий положил трубку, пока переводили первого, — всё равно идём в комнату к первому', (
      tester,
      rig,
    ) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      rig.engine.conference('8100');
      rig.helper.end(legs.current);
      expect(rig.call?.number, '1002');
      expect(rig.call?.held, isTrue, reason: 'его сейчас переводят — с удержания не снимаем');

      legs.held.session.referAccepted();
      await tester.pump();
      expect(legs.current.session.refers, isEmpty, reason: 'переводить уже некого');
      expect(rig.call?.phase, CallPhase.outgoing);
      expect(rig.call?.number, '8100');
      expect(rig.failures, isEmpty);
    });

    engineTest('второй положил трубку, пока АТС переводила его в комнату, — идём в комнату к первому, не ждём', (
      tester,
      rig,
    ) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      rig.engine.conference('8100');
      legs.held.session.referAccepted();
      await tester.pump();
      expect(legs.current.session.refers, hasLength(1), reason: 'теперь переводим второго');

      rig.helper.end(legs.current);
      await tester.pump();
      // Первый уже ждёт в комнате — раньше он оставался там один, а человек через 15 секунд видел «сбой».
      expect(rig.call?.phase, CallPhase.outgoing);
      expect(rig.call?.number, '8100');
      expect(rig.failures, isEmpty);
    });

    engineTest('пока идёт объединение, «Соединить» и повторное «Объединить» недоступны', (tester, rig) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      rig.engine.conference('8100');
      rig.engine.conference('8100');
      rig.engine.connectCalls();
      expect(legs.held.session.refers, hasLength(1));

      legs.held.session.referAccepted();
      await tester.pump();
      // Идёт перевод второго — по-прежнему занято.
      rig.engine.conference('8100');
      expect(legs.current.session.refers, hasLength(1));
    });

    engineTest('нужны два соединённых разговора и номер комнаты', (tester, rig) async {
      await rig.online();
      rig.engine.conference('8100');
      final first = await rig.talkOut(tester);
      rig.engine.conference('8100');
      rig.helper.incoming('1005');
      rig.engine.conference('8100');
      expect(first.session.refers, isEmpty);

      rig.engine.acceptOther();
      rig.helper.confirm(rig.helper.calls.last);
      rig.engine.conference(' ');
      expect(first.session.refers, isEmpty);
      await tester.pump();
      expect(rig.failures, isEmpty);
    });

    engineTest('без связи с АТС в комнату войти не удаётся — человек видит причину', (tester, rig) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      rig.engine.conference('8100');
      legs.held.session.referAccepted();
      await tester.pump();
      // Второго АТС перевела, и тут же оборвался сокет. До 202 обрыв сорвал бы сам перевод
      // (см. «сокет оборвался, пока АТС не ответила на REFER»).
      legs.current.session.referAccepted();
      rig.helper.transport(sip.TransportStateEnum.DISCONNECTED);
      await tester.pump();
      expect(rig.call, isNull);
      expect(rig.failures, [CallFailure.offline]);
    });
  });

  // 202 — АТС взялась; если после этого она сама закрыла нашу ветку (BYE), перевод состоялся, а NOTIFY 200 может
  // прийти позже (библиотека ответит на него 481). Итог не должен зависеть от того, что пришло раньше. Отказ приходит
  // как 202 и NOTIFY с ошибкой, без BYE. А BYE без 202 — это собеседник ушёл сам: перевода нет. Те же сценарии —
  // на обычной и на медленной АТС (ответы на удержание приходят не сразу).
  for (final (pbx, delay) in <(String, Duration?)>[
    ('АТС отвечает сразу', null),
    ('медленная АТС', const Duration(milliseconds: 1200)),
  ]) {
    group('порядок ответов АТС на REFER — $pbx', () {
      engineTest('«Перевести» при одном звонке: 202, потом BYE раньше NOTIFY 200 — перевод удался, сбоя нет', (
        tester,
        rig,
      ) async {
        await rig.online();
        final call = await rig.talkOut(tester);
        rig.engine.transfer('1003');

        call.session.referRequestAccepted();
        rig.helper.end(call);
        await tester.pump();
        expect(rig.call, isNull);
        expect(rig.other, isNull);
        expect(call.log, ['refer:1003'], reason: 'трубку положила АТС — свой BYE не шлём');
        expect(rig.failures, isEmpty);
        expect(rig.engine.routes.value, isEmpty, reason: 'звонков нет — звук отпущен');

        // Запоздавший NOTIFY 200 библиотека отвергла (481) — ждать нечего, сбоя нет и через 15 секунд.
        call.session.referAccepted();
        await tester.pump(const Duration(seconds: 16));
        expect(rig.failures, isEmpty);

        // Отметка «идёт перевод» снята: следующий разговор можно переводить сразу.
        final next = await rig.talkOut(tester, '1004');
        rig.engine.transfer('1005');
        expect(next.session.refers.single.$1, '1005');
      }, reofferDelay: delay);

      engineTest('«Перевести»: 202, потом BYE раньше NOTIFY 200 — перевод удался, удержанный возвращается', (
        tester,
        rig,
      ) async {
        await rig.online();
        final legs = await rig.twoCalls(tester);
        legs.held.log.clear();
        rig.engine.transfer('1003');

        legs.current.session.referRequestAccepted();
        rig.helper.end(legs.current);
        await tester.pump(const Duration(seconds: 2));
        expect(rig.call?.number, '1002');
        expect(rig.call?.held, isFalse);
        expect(legs.held.log, ['unhold']);
        expect(rig.failures, isEmpty);

        // Запоздавший NOTIFY 200 библиотека отвергла (481) — ждать нечего, сбоя нет и через 15 секунд.
        legs.current.session.referAccepted();
        await tester.pump(const Duration(seconds: 16));
        expect(rig.failures, isEmpty);
      }, reofferDelay: delay);

      engineTest('«Соединить»: NOTIFY 200 раньше BYE — оба звонка убраны, сбоя нет', (tester, rig) async {
        await rig.online();
        final legs = await rig.twoCalls(tester);
        legs.held.log.clear();
        rig.engine.connectCalls();

        legs.held.session.referRequestAccepted();
        legs.held.session.referAccepted();
        await tester.pump();
        expect(rig.call, isNull);
        expect(rig.other, isNull);
        expect(legs.held.log, isNot(contains('unhold')));
        expect(legs.current.log, contains('terminate'));
        expect(rig.failures, isEmpty);
        expect(rig.engine.routes.value, isEmpty);
      }, reofferDelay: delay);

      engineTest('«Соединить»: 202, потом BYE на удержанный раньше NOTIFY 200 — соединили, сбоя нет', (
        tester,
        rig,
      ) async {
        await rig.online();
        final legs = await rig.twoCalls(tester);
        legs.held.log.clear();
        legs.current.log.clear();
        rig.engine.connectCalls();

        legs.held.session.referRequestAccepted();
        rig.helper.end(legs.held);
        expect(rig.other, isNull);
        await tester.pump();
        // Раньше здесь был «Не удалось соединить», а разговор с текущим оставался на экране.
        expect(rig.call, isNull);
        expect(rig.other, isNull);
        expect(legs.current.log, ['terminate']);
        expect(legs.held.log, ['refer:sip:1005@pbx.test'], reason: 'удержанный закрыла АТС — трубку на нём не кладём');
        expect(rig.failures, isEmpty);
        expect(rig.engine.routes.value, isEmpty);

        legs.held.session.referAccepted();
        await tester.pump(const Duration(seconds: 16));
        expect(rig.failures, isEmpty);
      }, reofferDelay: delay);

      engineTest('«Соединить»: 202, потом BYE сначала на текущий, потом на удержанный — соединили, сбоя нет', (
        tester,
        rig,
      ) async {
        await rig.online();
        final legs = await rig.twoCalls(tester);
        legs.held.log.clear();
        rig.engine.connectCalls();

        legs.held.session.referRequestAccepted();
        rig.helper.end(legs.current);
        expect(rig.call?.number, '1002');
        expect(rig.call?.held, isTrue, reason: 'его сейчас переводят — с удержания не снимаем');
        rig.helper.end(legs.held);
        await tester.pump(const Duration(seconds: 2));
        expect(rig.call, isNull);
        expect(legs.held.log, ['refer:sip:1005@pbx.test'], reason: 'не «оживляли» перед концом и трубку не клали');
        expect(rig.failures, isEmpty);
      }, reofferDelay: delay);

      engineTest('«Соединить»: удержанный положил трубку до 202 — перевода нет, сбой сразу, 15 секунд не ждём', (
        tester,
        rig,
      ) async {
        await rig.online();
        final legs = await rig.twoCalls(tester);
        legs.current.log.clear();
        rig.engine.connectCalls();

        rig.helper.end(legs.held);
        await tester.pump();
        expect(rig.failures, [CallFailure.transfer]);
        expect(rig.call?.number, '1005');
        expect(rig.other, isNull);
        // Разговор с текущим продолжается, и его кнопки работают сразу.
        rig.engine.setHeld(true);
        expect(legs.current.log, ['hold']);
      }, reofferDelay: delay);

      engineTest('«Объединить»: NOTIFY 200 раньше BYE на обоих шагах — входим в комнату', (tester, rig) async {
        await rig.online();
        final legs = await rig.twoCalls(tester);
        rig.engine.conference('8100');

        legs.held.session.referRequestAccepted();
        legs.held.session.referAccepted();
        await tester.pump();
        expect(legs.current.session.refers.single.$1, '8100');
        legs.current.session.referRequestAccepted();
        legs.current.session.referAccepted();
        await tester.pump();
        expect(rig.call?.phase, CallPhase.outgoing);
        expect(rig.call?.number, '8100');
        expect(rig.helper.dials, hasLength(2));
        expect(rig.failures, isEmpty);
      }, reofferDelay: delay);

      engineTest('«Объединить»: 202, потом BYE раньше NOTIFY 200 на обоих шагах — входим в комнату', (
        tester,
        rig,
      ) async {
        await rig.online();
        final legs = await rig.twoCalls(tester);
        legs.held.log.clear();
        legs.current.log.clear();
        rig.engine.conference('8100');

        legs.held.session.referRequestAccepted();
        rig.helper.end(legs.held);
        await tester.pump();
        // Раньше объединение здесь срывалось: «Не удалось», второго в комнату не переводили.
        expect(rig.other, isNull);
        expect(rig.call?.number, '1005');
        expect(legs.current.session.refers.single.$1, '8100');
        expect(rig.failures, isEmpty);

        legs.current.session.referRequestAccepted();
        rig.helper.end(legs.current);
        await tester.pump();
        expect(rig.call?.phase, CallPhase.outgoing);
        expect(rig.call?.number, '8100');
        expect(rig.helper.dials, hasLength(2));
        expect(legs.held.log, ['refer:8100'], reason: 'обе трубки положила АТС');
        expect(legs.current.log, ['refer:8100']);
        expect(rig.failures, isEmpty);

        // Запоздавшие NOTIFY ничего не меняют.
        legs.held.session.referAccepted();
        legs.current.session.referAccepted();
        rig.helper.confirm(rig.helper.outgoing());
        await tester.pump(const Duration(seconds: 16));
        expect(rig.call?.phase, CallPhase.active);
        expect(rig.failures, isEmpty);
      }, reofferDelay: delay);

      engineTest('«Объединить»: удержанный положил трубку до 202 — сбой сразу, второй разговор цел', (
        tester,
        rig,
      ) async {
        await rig.online();
        final legs = await rig.twoCalls(tester);
        rig.engine.conference('8100');
        rig.helper.end(legs.held);
        await tester.pump();
        expect(rig.failures, [CallFailure.transfer]);
        expect(rig.call?.number, '1005');
        expect(rig.call?.phase, CallPhase.active);
        expect(rig.other, isNull);
        expect(legs.current.session.refers, isEmpty, reason: 'второго в пустую комнату не отправляем');
        expect(rig.helper.dials, hasLength(1));
      }, reofferDelay: delay);
    });
  }

  group('переводы, пока сокет до сервера переподключается', () {
    engineTest('перевод, «Соединить» и «Объединить» сразу отвечают «нет связи», REFER не уходит', (tester, rig) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      rig.helper.transport(sip.TransportStateEnum.DISCONNECTED);

      rig.engine.transfer('1003');
      rig.engine.connectCalls();
      rig.engine.conference('8100');
      await tester.pump();
      expect(rig.failures, [CallFailure.offline, CallFailure.offline, CallFailure.offline]);
      expect(legs.held.session.refers, isEmpty);
      expect(legs.current.session.refers, isEmpty);
      expect(rig.call?.number, '1005');
      expect(rig.other?.number, '1002');

      // Отметка «идёт перевод» не встала: связь вернулась — переводить можно сразу, без 15 секунд ожидания.
      rig.helper.transport(sip.TransportStateEnum.CONNECTED);
      rig.engine.connectCalls();
      expect(legs.held.session.refers, hasLength(1));
    });

    engineTest('связь пропала посреди объединения: REFER по второму звонку не уходит — сразу «нет связи»', (
      tester,
      rig,
    ) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      rig.engine.conference('8100');

      // Первого АТС перевела, и тут же оборвался сокет: библиотеку для второго REFER уже не зовём — она отказала бы
      // прямо внутри refer(), но оставила бы висеть подписку на ход перевода.
      legs.held.session.referAccepted();
      rig.helper.transport(sip.TransportStateEnum.DISCONNECTED);
      await tester.pump();
      expect(legs.current.session.refers, isEmpty);
      expect(rig.failures, [CallFailure.offline], reason: 'человек видит причину, а не «перевод не удался»');
      expect(rig.call?.number, '1005');
      expect(rig.call?.phase, CallPhase.active);
      expect(rig.helper.dials, hasLength(1), reason: 'в комнату не идём');

      // Отметка «идёт перевод» снята: связь вернулась — переводить можно сразу.
      rig.helper.transport(sip.TransportStateEnum.CONNECTED);
      rig.engine.transfer('1003');
      expect(legs.current.session.refers.single.$1, '1003');
    });

    engineTest('сокет оборвался, пока АТС не ответила на REFER, — сбой сразу, разговор цел, 15 секунд не ждём', (
      tester,
      rig,
    ) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      rig.engine.connectCalls();
      expect(legs.held.session.refers, hasLength(1));

      // Как в sip_ua: обрыв сокета сразу обрывает запросы, ждущие ответа (ua.dart, onTransportDisconnect()).
      rig.helper.transport(sip.TransportStateEnum.DISCONNECTED);
      await tester.pump();
      expect(rig.failures, [CallFailure.transfer]);
      expect(rig.call?.number, '1005');
      expect(rig.call?.phase, CallPhase.active);
      expect(rig.other?.number, '1002');
      expect(legs.held.session.ended || legs.current.session.ended, isFalse);
    });

    engineTest('вход не приняли, а сокет жив — переводить можно', (tester, rig) async {
      await rig.online(keepTrying: true);
      final call = await rig.talkOut(tester);
      rig.helper.registration(sip.RegistrationStateEnum.REGISTRATION_FAILED, code: 403);

      rig.engine.transfer('1003');
      expect(call.session.refers.single.$1, '1003');
      call.session.referAccepted();
      await tester.pump();
      expect(rig.call, isNull);
      expect(rig.failures, isEmpty);
    });
  });
}

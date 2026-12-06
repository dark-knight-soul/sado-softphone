// Настоящий движок (SipEngine): видеозвонки. Камера и соединение WebRTC — подделки (test/support/sip),
// поэтому проверяется только логика: когда камера открывается и закрывается, когда звонок остаётся
// видеозвонком, а когда становится обычным разговором.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sado/sip/models/audio_route.dart';
import 'package:sado/sip/models/call_failure.dart';
import 'package:sado/sip/models/call_info.dart';
import 'package:sado/sip/real/sip_cameras.dart';
import 'package:sado/sip/real/stream_video.dart';
import 'package:sip_ua/sip_ua.dart' as sip;

import '../support/sip/engine_rig.dart';
import '../support/sip/fake_sip.dart';
import '../support/sip/fake_webrtc.dart';

void main() {
  group('видеовызов', () {
    engineTest('камера открывается до вызова и уходит в него; видео приняли — звук в динамик', (tester, rig) async {
      await rig.online();
      rig.engine.dial('1002', video: true);
      expect(rig.call?.video, isTrue);
      expect(rig.call?.camera, isTrue);
      await tester.pump();

      final camera = rig.camera.opened.single;
      expect(rig.helper.dials.single.voiceOnly, isFalse);
      expect(rig.helper.dials.single.mediaStream, same(camera));

      final revision = rig.engine.videoRevision.value;
      final call = rig.helper.outgoing()..peerConnection = FakePeerConnection(remoteSdp: sdpWithVideo);
      expect(rig.engine.videoRevision.value, greaterThan(revision), reason: 'у звонка появилась своя картинка');
      expect(rig.engine.buildVideo(local: true), isA<StreamVideo>());
      expect(rig.engine.buildVideo(local: false), isA<SizedBox>(), reason: 'картинки собеседника ещё нет');

      rig.helper.confirm(call);
      await tester.pump();
      expect(rig.call?.video, isTrue);
      expect(rig.call?.route, AudioKind.speaker, reason: 'в видеозвонке телефон держат перед собой');
      expect(camera.camera!.stopped, isFalse);

      // Пришла картинка собеседника.
      final remote = FakeMediaStream('remote');
      rig.helper.callEvent(call, sip.CallStateEnum.STREAM, originator: sip.Originator.remote, stream: remote);
      expect(rig.engine.buildVideo(local: false), isA<StreamVideo>());

      rig.helper.end(call);
      await tester.pump();
      expect(camera.disposed, isTrue, reason: 'после звонка камеру закрываем сами');
      expect(rig.engine.buildVideo(local: true), isA<SizedBox>());
    });

    engineTest('видео не приняли — это обычный разговор, камера выключена', (tester, rig) async {
      await rig.online();
      rig.engine.dial('1002', video: true);
      await tester.pump();
      final camera = rig.camera.opened.single;
      final call = rig.helper.outgoing()..peerConnection = FakePeerConnection(remoteSdp: sdpWithoutVideo);
      // Библиотека сообщает и о нашем потоке — его видеодорожку тоже нужно остановить.
      final local = FakeMediaStream('local');
      rig.helper.callEvent(call, sip.CallStateEnum.STREAM, originator: sip.Originator.local, stream: local);

      rig.helper.confirm(call);
      await tester.pump();
      expect(rig.call?.phase, CallPhase.active);
      expect(rig.call?.video, isFalse);
      expect(rig.call?.camera, isFalse);
      expect(rig.call?.route, AudioKind.earpiece, reason: 'обычный разговор остаётся «в ухо»');
      expect(camera.camera!.stopped, isTrue);
      expect(local.camera!.stopped, isTrue);
    });

    engineTest('ответ другой стороны прочитать не удалось — считаем, что видео нет', (tester, rig) async {
      await rig.online();
      rig.engine.dial('1002', video: true);
      await tester.pump();
      final call = rig.helper.outgoing()..peerConnection = (FakePeerConnection()..remoteThrows = true);
      rig.helper.confirm(call);
      await tester.pump();
      expect(rig.call?.video, isFalse);
      expect(rig.camera.opened.single.camera!.stopped, isTrue);
    });

    engineTest('камеры нет или к ней не дали доступ — звоним как обычно, со звуком', (tester, rig) async {
      await rig.online();
      rig.camera.denied = true;
      rig.engine.dial('1002', video: true);
      await tester.pump();
      expect(rig.call?.phase, CallPhase.outgoing);
      expect(rig.call?.video, isFalse);
      expect(rig.call?.camera, isFalse);
      expect(rig.helper.dials.single.voiceOnly, isTrue);
      expect(rig.helper.dials.single.mediaStream, isNull);
    });

    engineTest('вызов не начался — открытая для него камера закрывается', (tester, rig) async {
      await rig.online();
      rig.helper.online = false;
      rig.engine.dial('1002', video: true);
      await tester.pump();
      expect(rig.call, isNull);
      expect(rig.camera.opened.single.disposed, isTrue);
      expect(rig.failures, [CallFailure.offline]);
    });

    engineTest('отменённый видеовызов: когда библиотека его создаёт, камера закрывается', (tester, rig) async {
      await rig.online();
      rig.engine.dial('1002', video: true);
      await tester.pump();
      rig.engine.hangUp();
      final late = rig.helper.outgoing();
      await tester.pump();
      expect(late.log, contains('terminate'));
      expect(rig.camera.opened.single.disposed, isTrue);
    });

    engineTest('отменили видеовызов: камера закрывается сразу, а не когда библиотека создаст вызов', (
      tester,
      rig,
    ) async {
      await rig.online();
      rig.engine.dial('1002', video: true);
      await tester.pump();
      expect(rig.helper.dials, hasLength(1));
      rig.engine.hangUp();
      await tester.pump();
      // Вызов мог и не появиться вовсе — тогда камера горела бы до следующего звонка.
      expect(rig.camera.opened.single.disposed, isTrue);
    });

    engineTest('отменили видеовызов, пока открывалась камера: вызов не уходит, камера закрывается', (
      tester,
      rig,
    ) async {
      await rig.online();
      rig.camera.slow = true;
      rig.engine.dial('1002', video: true);
      await tester.pump();
      rig.engine.hangUp();
      expect(rig.call, isNull);

      rig.camera.finishOpening();
      await tester.pump();
      expect(rig.helper.dials, isEmpty, reason: 'иначе вызов создавался бы только затем, чтобы его тут же сняли');
      expect(rig.camera.opened.single.disposed, isTrue);
      expect(rig.failures, isEmpty);
    });

    engineTest('камера отменённого вызова не открылась — следующий видеовызов остаётся видеовызовом', (
      tester,
      rig,
    ) async {
      await rig.online();
      rig.camera.slow = true;
      rig.engine.dial('1002', video: true);
      await tester.pump();
      rig.engine.hangUp();
      // Камера первого вызова ещё открывается, а человек уже набрал следующий номер — тоже с видео.
      rig.engine.dial('1003', video: true);
      await tester.pump();

      // Первой камере отказали (например, её как раз занял второй вызов).
      rig.camera.denied = true;
      rig.camera.finishOpening();
      await tester.pump();
      expect(rig.call?.number, '1003');
      expect(rig.call?.video, isTrue, reason: 'раньше отказ чужой камеры снимал пометку «видео» с этого экрана');
      expect(rig.call?.camera, isTrue);

      rig.camera.denied = false;
      rig.camera.finishOpening();
      await tester.pump();
      expect(rig.helper.dials.single.target, '1003');
      expect(rig.helper.dials.single.mediaStream, same(rig.camera.opened.single));
    });

    engineTest('камеры открылись не по порядку: камера нового вызова цела, камера отменённого закрыта', (
      tester,
      rig,
    ) async {
      await rig.online();
      rig.camera.slow = true;
      rig.engine.dial('1002', video: true);
      await tester.pump();
      rig.engine.hangUp();
      rig.engine.dial('1003', video: true);
      await tester.pump();

      // Сначала открылась камера второго вызова, и только потом — первого, отменённого.
      rig.camera.finishOpening(1);
      await tester.pump();
      rig.camera.finishOpening();
      await tester.pump();

      final [second, first] = rig.camera.opened;
      expect(rig.helper.dials.single.mediaStream, same(second));
      expect(second.disposed, isFalse, reason: 'раньше опоздавшая камера отменённого вызова закрывала эту');
      expect(first.disposed, isTrue);

      final call = rig.helper.outgoing();
      expect(rig.engine.buildVideo(local: true), isA<StreamVideo>());
      rig.helper.end(call);
      await tester.pump();
      expect(second.disposed, isTrue);
    });

    engineTest('отменили видеовызов и сразу начали новый: камера нового вызова остаётся его камерой', (
      tester,
      rig,
    ) async {
      await rig.online();
      rig.engine.dial('1002', video: true);
      await tester.pump();
      rig.engine.hangUp();
      rig.engine.dial('1003', video: true);
      await tester.pump();
      final [first, second] = rig.camera.opened;
      expect(first.disposed, isTrue, reason: 'камера отменённого вызова закрыта до открытия новой');

      // Отменённый вызов появился с опозданием — камеру нового он не трогает.
      rig.helper.outgoing(dial: rig.helper.dials[0]);
      await tester.pump();
      expect(second.disposed, isFalse);

      final call = rig.helper.outgoing(dial: rig.helper.dials[1]);
      expect(rig.engine.buildVideo(local: true), isA<StreamVideo>());
      rig.helper.end(call);
      await tester.pump();
      expect(second.disposed, isTrue);
    });

    engineTest('кнопки камеры: выключить, включить, сменить', (tester, rig) async {
      await rig.online();
      // Без звонка кнопки ничего не делают и на следующий вызов не переносятся.
      rig.engine.setCamera(false);
      rig.engine.switchCamera();
      await tester.pump();
      expect(rig.call, isNull);
      expect(rig.camera.opened, isEmpty);
      expect(rig.platform.names, isNot(contains('mediaStreamTrackSwitchCamera')));

      rig.engine.dial('1002', video: true);
      expect(rig.call?.camera, isTrue);
      await tester.pump();
      final call = rig.helper.outgoing()..peerConnection = FakePeerConnection(remoteSdp: sdpWithVideo);
      expect(call.session.videoMuted, isFalse);
      rig.helper.confirm(call);
      await tester.pump();
      final track = rig.camera.opened.single.camera!;
      expect(track.enabled, isTrue);

      rig.engine.setCamera(false);
      expect(track.enabled, isFalse);
      expect(track.stopped, isFalse, reason: 'камеру глушим, а не закрываем — её можно включить снова');
      expect(call.session.videoMuted, isTrue, reason: 'выключаем через библиотеку — она должна это знать');
      expect(rig.call?.camera, isFalse);
      rig.engine.setCamera(true);
      expect(track.enabled, isTrue);
      expect(call.session.videoMuted, isFalse);
      expect(rig.call?.camera, isTrue);

      rig.engine.switchCamera();
      await tester.pump();
      expect(rig.platform.names, contains('mediaStreamTrackSwitchCamera'));
    });

    engineTest('поток звонка, который уже не наш, не запоминаем и экран им не тревожим', (tester, rig) async {
      await rig.online();
      rig.engine.dial('1002', video: true);
      await tester.pump();
      final call = rig.helper.outgoing();
      rig.helper.end(call);
      await tester.pump();
      final revision = rig.engine.videoRevision.value;

      // Библиотека сообщает о потоке с опозданием (на 0,1 с) — звонок к этому времени мог закончиться.
      final late = FakeMediaStream('remote');
      rig.helper.callEvent(call, sip.CallStateEnum.STREAM, originator: sip.Originator.remote, stream: late);
      expect(rig.engine.videoRevision.value, revision);
    });

    engineTest('в обычном разговоре кнопки камеры ничего не делают', (tester, rig) async {
      await rig.online();
      await rig.talkOut(tester);
      final before = rig.call;
      rig.engine.setCamera(true);
      rig.engine.switchCamera();
      expect(rig.call, before);
      expect(rig.camera.opened, isEmpty);
    });
  });

  group('входящий видеозвонок', () {
    engineTest('видео показываем, только если АТС его разрешила', (tester, rig) async {
      await rig.online();
      final plain = rig.helper.incoming('1001', video: true);
      expect(rig.call?.video, isFalse, reason: 'пока видео не разрешено, это обычный входящий');
      rig.helper.fail(plain, cause: 'Canceled');

      rig.engine.videoAllowed = true;
      rig.helper.incoming('1001', video: true);
      expect(rig.call?.video, isTrue);
      expect(rig.call?.camera, isFalse, reason: 'камера включится после ответа');
    });

    engineTest('отвечаем со своей камерой, звук уходит в динамик', (tester, rig) async {
      rig.engine.videoAllowed = true;
      await rig.online();
      final call = rig.helper.incoming('1001', video: true);

      rig.engine.accept();
      expect(call.log, isEmpty, reason: 'сначала открывается камера');
      await tester.pump();
      final camera = rig.camera.opened.single;
      expect(call.log, ['answer']);
      expect(call.answers.single.$1['voiceonly'], isFalse);
      expect(call.answers.single.$2, same(camera));
      expect(rig.call?.camera, isTrue);
      expect(rig.engine.buildVideo(local: true), isA<StreamVideo>());

      rig.helper.confirm(call);
      await tester.pump();
      expect(rig.call?.phase, CallPhase.active);
      expect(rig.call?.video, isTrue);
      expect(rig.call?.route, AudioKind.speaker);
    });

    engineTest('второе нажатие «Ответить», пока открывается камера, вторую камеру не открывает', (tester, rig) async {
      rig.engine.videoAllowed = true;
      await rig.online();
      final call = rig.helper.incoming('1001', video: true);
      rig.engine.accept();
      rig.engine.accept();
      await tester.pump();
      expect(rig.camera.opened, hasLength(1));
      expect(call.log, ['answer']);
    });

    engineTest('второе «Ответить» после ответа, до подтверждения АТС: камера одна, ответ один', (tester, rig) async {
      rig.engine.videoAllowed = true;
      await rig.online();
      final call = rig.helper.incoming('1001', video: true);
      rig.engine.accept();
      await tester.pump();
      final camera = rig.camera.opened.single;
      expect(call.log, ['answer']);
      expect(rig.call?.phase, CallPhase.incoming, reason: 'подтверждения АТС ещё нет');

      // Нетерпеливое второе нажатие. Вторая камера ещё и «не открывается» — раньше из-за этого звонок помечался
      // «без видео», хотя ответ уже ушёл с камерой.
      rig.camera.denied = true;
      rig.engine.accept();
      await tester.pump();
      expect(rig.camera.opened, hasLength(1), reason: 'вторую камеру не открываем');
      expect(call.log, ['answer']);
      expect(rig.call?.video, isTrue);
      expect(rig.call?.camera, isTrue);

      rig.helper.confirm(call);
      rig.helper.end(call);
      await tester.pump();
      expect(camera.disposed, isTrue, reason: 'камера звонка закрыта — ничего не осталось гореть');
    });

    engineTest('камеру открыть не удалось — отвечаем как на обычный звонок и от видео отказываемся', (
      tester,
      rig,
    ) async {
      rig.engine.videoAllowed = true;
      rig.camera.denied = true;
      await rig.online();
      final call = rig.helper.incoming('1001', video: true);
      rig.engine.accept();
      await tester.pump();

      expect(call.log, ['answer']);
      final (options, stream) = call.answers.single;
      expect(stream, isNull);
      expect(options['voiceonly'], isTrue);
      expect((options['rtcAnswerConstraints'] as Map)['offerModifiers'], hasLength(1));
      expect(rig.call?.video, isFalse);
    });

    engineTest('ответ с камерой сорвался в библиотеке — звонок убран, камера закрыта, человек видит сбой', (
      tester,
      rig,
    ) async {
      rig.engine.videoAllowed = true;
      await rig.online();
      final call = rig.helper.incoming('1001', video: true);
      rig.engine.accept();
      await tester.pump();
      expect(call.log, ['answer']);
      // Как в sip_ua: answer() свои сбои сообщает событием FAILED (rtc_session.dart, answer():
      // SetRemoteDescription(offer) failed → 488 «WebRTC Error» от имени системы), а не исключением.
      rig.helper.fail(call, cause: 'WebRTC Error', code: 488, originator: sip.Originator.system);
      await tester.pump();
      expect(rig.call, isNull);
      expect(rig.camera.opened.single.disposed, isTrue);
      expect(rig.failures, [CallFailure.other]);
    });

    engineTest('звонящий положил трубку, пока открывалась камера, — камера закрыта, отвечать некому', (
      tester,
      rig,
    ) async {
      rig.engine.videoAllowed = true;
      await rig.online();
      final call = rig.helper.incoming('1001', video: true);
      rig.engine.accept();
      rig.helper.fail(call, cause: 'Canceled');
      await tester.pump();
      expect(call.log, isEmpty);
      expect(rig.camera.opened.single.disposed, isTrue);
      expect(rig.call, isNull);

      // Следующий звонок принимается как обычно.
      final next = rig.helper.incoming('1001', video: true);
      rig.engine.accept();
      await tester.pump();
      expect(next.log, ['answer']);
    });

    engineTest('видео не разрешено: отвечаем звуком и прямо отказываемся от предложенного видео', (tester, rig) async {
      await rig.online();
      final call = rig.helper.incoming('1001', video: true);
      rig.engine.accept();

      final (options, stream) = call.answers.single;
      expect(stream, isNull);
      expect(rig.camera.opened, isEmpty);
      // Иначе в ответе осталось бы «видео принимаю», и звонящий слал бы картинку, которую никто не видит.
      expect((options['rtcAnswerConstraints'] as Map)['offerModifiers'], hasLength(1));
    });

    engineTest('обычный входящий: ответ без лишних правок', (tester, rig) async {
      await rig.online();
      final call = rig.helper.incoming('1001');
      rig.engine.accept();
      expect((call.answers.single.$1['rtcAnswerConstraints'] as Map).containsKey('offerModifiers'), isFalse);
    });

    engineTest('на второй звонок с видео отвечаем только звуком', (tester, rig) async {
      rig.engine.videoAllowed = true;
      await rig.online();
      await rig.talkOut(tester);
      final second = rig.helper.incoming('1005', video: true);
      rig.engine.acceptOther();
      expect(rig.camera.opened, isEmpty);
      expect((second.answers.single.$1['rtcAnswerConstraints'] as Map)['offerModifiers'], hasLength(1));
      expect(rig.call?.video, isFalse);
    });
  });

  group('повторное согласование посреди разговора', () {
    sip.ReInvite reinvite(List<Map<String, dynamic>> accepted, {bool fails = false}) => sip.ReInvite(
      accept: (options) async {
        accepted.add(options);
        if (fails) throw StateError('не удалось ответить');
        return true;
      },
    );

    engineTest('отвечаем «да»; АТС убрала видео — звонок становится обычным, камера выключена', (tester, rig) async {
      await rig.online();
      rig.engine.dial('1002', video: true);
      await tester.pump();
      final connection = FakePeerConnection(remoteSdp: sdpWithVideo);
      final call = rig.helper.outgoing()..peerConnection = connection;
      rig.helper.confirm(call);
      await tester.pump();
      expect(rig.call?.video, isTrue);

      final accepted = <Map<String, dynamic>>[];
      connection.remoteSdp = sdpWithoutVideo;
      rig.helper.reinvite(reinvite(accepted));
      await tester.pump();
      expect(accepted, hasLength(1), reason: 'без ответа АТС могла бы оборвать разговор');
      expect(rig.call?.video, isFalse);
      expect(rig.call?.camera, isFalse);
      expect(rig.camera.opened.single.camera!.stopped, isTrue);
    });

    engineTest('собеседник поставил видеозвонок на удержание — видео и камера остаются', (tester, rig) async {
      await rig.online();
      rig.engine.dial('1002', video: true);
      await tester.pump();
      final connection = FakePeerConnection(remoteSdp: sdpWithVideo);
      final call = rig.helper.outgoing()..peerConnection = connection;
      rig.helper.confirm(call);
      await tester.pump();
      final camera = rig.camera.opened.single;

      // АТС на время удержания ставит видео «никуда» — порт при этом настоящий.
      connection.remoteSdp = sdpVideoOnHold;
      rig.helper.reinvite(reinvite([]));
      await tester.pump();
      expect(rig.call?.video, isTrue, reason: 'удержание — не отказ от видео');
      expect(rig.call?.camera, isTrue);
      expect(camera.camera!.stopped, isFalse, reason: 'остановленную камеру было бы уже не включить');

      // Удержание сняли — видеозвонок продолжается как был.
      connection.remoteSdp = sdpWithVideo;
      rig.helper.reinvite(reinvite([]));
      await tester.pump();
      expect(rig.call?.video, isTrue);
      expect(camera.camera!.stopped, isFalse);
    });

    engineTest('на наш видеовызов ответили видео «никуда» — это отказ: обычный разговор', (tester, rig) async {
      await rig.online();
      rig.engine.dial('1002', video: true);
      await tester.pump();
      final call = rig.helper.outgoing()..peerConnection = FakePeerConnection(remoteSdp: sdpVideoOnHold);
      rig.helper.confirm(call);
      await tester.pump();
      expect(rig.call?.video, isFalse, reason: 'в первом ответе «никуда» значит «видео не умею»');
      expect(rig.camera.opened.single.camera!.stopped, isTrue);
    });

    engineTest('видео осталось — ничего не меняется, звук из трубки насильно в динамик не уводим', (tester, rig) async {
      await rig.online();
      rig.engine.dial('1002', video: true);
      await tester.pump();
      final call = rig.helper.outgoing()..peerConnection = FakePeerConnection(remoteSdp: sdpWithVideo);
      rig.helper.confirm(call);
      await tester.pump();
      // Человек сам вернул звук в трубку.
      rig.engine.setSpeaker(false);
      await tester.pump();
      expect(rig.call?.route, AudioKind.earpiece);

      rig.helper.reinvite(reinvite([]));
      await tester.pump();
      expect(rig.call?.video, isTrue);
      expect(rig.call?.route, AudioKind.earpiece);
    });

    engineTest('обычный разговор: просто отвечаем «да»; сбой ответа разговор не ломает', (tester, rig) async {
      await rig.online();
      await rig.talkOut(tester);
      final before = rig.call;
      final accepted = <Map<String, dynamic>>[];
      rig.helper.reinvite(reinvite(accepted));
      rig.helper.reinvite(reinvite(accepted, fails: true));
      rig.helper.reinvite(sip.ReInvite());
      await tester.pump();
      expect(accepted, hasLength(2));
      expect(rig.call, before);
    });
  });

  // Выключенную камеру библиотека включала сама: свои отметки она заново применяет ко всем дорожкам нашего потока
  // при каждом нажатии «Микрофон», удержании и снятии с него (rtc_session.dart, _setLocalMediaStatus()), а о камере,
  // выключенной мимо неё, не знала. Экран при этом показывал «камера выключена», а собеседник нас видел.
  group('выключенная камера остаётся выключенной', () {
    /// Наш видеовызов, видео приняли. Библиотека сообщила о нашем потоке — это наш же поток с камерой.
    Future<(FakeCall, FakeMediaStream)> videoTalk(
      WidgetTester tester,
      Rig rig, {
      FakePeerConnection? connection,
    }) async {
      await rig.online();
      rig.engine.dial('1002', video: true);
      await tester.pump();
      final camera = rig.camera.opened.single;
      final call = rig.helper.outgoing()..peerConnection = connection ?? FakePeerConnection(remoteSdp: sdpWithVideo);
      rig.helper.localStream(call, camera);
      rig.helper.confirm(call);
      await tester.pump();
      expect(rig.call?.video, isTrue);
      return (call, camera);
    }

    engineTest('ни от микрофона, ни от удержания — нашего и собеседника', (tester, rig) async {
      final (call, camera) = await videoTalk(tester, rig);
      final track = camera.camera!;

      rig.engine.setCamera(false);
      expect(call.session.videoMuted, isTrue, reason: 'библиотека должна знать, что камера выключена');
      expect(call.session.audioMuted, isFalse, reason: 'микрофон это не задевает');

      void stillOff(String after) {
        expect(track.enabled, isFalse, reason: 'камера включилась: $after');
        expect(rig.call?.camera, isFalse, reason: 'экран: $after');
      }

      stillOff('выключили');
      rig.engine.setMuted(true);
      stillOff('выключили микрофон');
      rig.engine.setMuted(false);
      stillOff('включили микрофон');
      expect(camera.audio.enabled, isTrue);

      rig.engine.setHeld(true);
      stillOff('удержали');
      await tester.pump(); // АТС ответила на удержание
      rig.engine.setHeld(false);
      expect(rig.call?.held, isFalse);
      stillOff('сняли с удержания');

      call.session.remoteHold(true);
      stillOff('собеседник удержал');
      call.session.remoteHold(false);
      stillOff('собеседник снял с удержания');
      expect(camera.audio.enabled, isTrue, reason: 'звук после удержания вернулся');

      rig.engine.setCamera(true);
      expect(track.enabled, isTrue);
      expect(track.stopped, isFalse);
      expect(rig.call?.camera, isTrue);
    });

    engineTest('включили на удержании — экран сразу «включена», картинка пойдёт после снятия', (tester, rig) async {
      final (call, camera) = await videoTalk(tester, rig);
      final track = camera.camera!;
      rig.engine.setCamera(false);
      rig.engine.setHeld(true);

      // На удержанном звонке библиотека снимает отметку молча — без события (rtc_session.dart, unmute()).
      rig.engine.setCamera(true);
      expect(call.session.videoMuted, isFalse);
      expect(rig.call?.camera, isTrue);
      expect(track.enabled, isFalse, reason: 'на удержании картинка не уходит');

      await tester.pump(); // АТС ответила на удержание
      rig.engine.setHeld(false);
      expect(track.enabled, isTrue);
      expect(rig.call?.camera, isTrue);
    });

    engineTest('выключили, пока библиотека создаёт вызов, — выключена и в звонке', (tester, rig) async {
      await rig.online();
      rig.engine.dial('1002', video: true);
      await tester.pump();
      final camera = rig.camera.opened.single;
      final track = camera.camera!;
      rig.engine.setCamera(false);
      expect(rig.call?.camera, isFalse);

      final call = rig.helper.outgoing()..peerConnection = FakePeerConnection(remoteSdp: sdpWithVideo);
      expect(call.session.videoMuted, isTrue, reason: 'отметку передали библиотеке');
      expect(call.session.audioMuted, isFalse);
      expect(track.enabled, isFalse, reason: 'к потоку, который получила позже, библиотека отметку сама не применит');
      expect(rig.call?.camera, isFalse);

      rig.helper.localStream(call, camera);
      rig.helper.confirm(call);
      await tester.pump();
      rig.engine.setHeld(true);
      await tester.pump(); // АТС ответила на удержание
      rig.engine.setHeld(false);
      expect(rig.call?.held, isFalse);
      expect(track.enabled, isFalse);
      expect(rig.call?.camera, isFalse);

      rig.engine.setCamera(true);
      expect(track.enabled, isTrue);
      expect(rig.call?.camera, isTrue);
    });
  });

  // На любое повторное согласование от АТС (re-INVITE или UPDATE), в описании которого есть видеочасть, библиотека
  // сама открывает камеру и дописывает её в наш поток (rtc_session.dart, _processInDialogSdpOffer()). Отказать ей
  // (488) мы не можем и не хотим — АТС оборвала бы разговор; убираем такую камеру сами.
  group('камера, которую открыла библиотека', () {
    engineTest('обычный разговор, re-INVITE с видео — камеру гасим и закрываем ещё до ответа АТС', (tester, rig) async {
      await rig.online();
      final call = await rig.talkOut(tester);
      final mic = rig.helper.localStream(call);
      await tester.pump();

      int? videoAtAccept;
      final track = rig.helper.reofferWithVideo(
        call,
        announce: false,
        event: sip.ReInvite(
          accept: (_) async {
            videoAtAccept = mic.getVideoTracks().length;
            return true;
          },
        ),
      );
      await tester.pump();
      expect(videoAtAccept, 0, reason: 'камеру убрали раньше, чем ответили АТС «да»');
      expect(track.enabled, isFalse);
      expect(track.stopped, isTrue, reason: 'камера погашена');
      expect(mic.getVideoTracks(), isEmpty);
      expect(mic.audio.enabled, isTrue, reason: 'звук не тронут');
      expect(rig.call?.video, isFalse);
      expect(rig.call?.camera, isFalse);
      expect(rig.camera.opened, isEmpty);

      // Из потока дорожку вынули, поэтому библиотека её больше не включит.
      rig.engine.setHeld(true);
      rig.engine.setHeld(false);
      expect(track.enabled, isFalse);
    });

    engineTest('UPDATE с видео (события о согласовании нет) — убираем по событию о потоке', (tester, rig) async {
      await rig.online();
      final call = await rig.talkOut(tester);
      final mic = rig.helper.localStream(call);
      await tester.pump();

      final track = rig.helper.reofferWithVideo(call, update: true);
      expect(track.enabled, isFalse);
      expect(track.stopped, isTrue);
      expect(mic.getVideoTracks(), isEmpty);
      expect(mic.audio.enabled, isTrue);
    });

    engineTest('видеозвонок, принятый звуком, — то же самое', (tester, rig) async {
      await rig.online();
      final call = rig.helper.incoming('1001', video: true);
      rig.engine.accept();
      rig.helper.confirm(call);
      final mic = rig.helper.localStream(call);
      await tester.pump();
      expect(rig.call?.video, isFalse);

      final track = rig.helper.reofferWithVideo(call);
      await tester.pump();
      expect(track.stopped, isTrue);
      expect(mic.getVideoTracks(), isEmpty);
      expect(rig.call?.video, isFalse);
    });

    engineTest('наш видеовызов, где видео не приняли, — то же самое', (tester, rig) async {
      await rig.online();
      rig.engine.dial('1002', video: true);
      await tester.pump();
      final camera = rig.camera.opened.single;
      final connection = FakePeerConnection(remoteSdp: sdpWithoutVideo);
      final call = rig.helper.outgoing()..peerConnection = connection;
      rig.helper.localStream(call, camera);
      rig.helper.confirm(call);
      await tester.pump();
      expect(rig.call?.video, isFalse);
      expect(camera.camera!.stopped, isTrue);

      connection.remoteSdp = sdpWithVideo;
      final track = rig.helper.reofferWithVideo(call);
      await tester.pump();
      expect(track.stopped, isTrue);
      expect(camera.getVideoTracks(), [camera.camera], reason: 'своя (уже погашенная) дорожка на месте');
      expect(rig.call?.video, isFalse);
    });

    engineTest('видеозвонок: собеседник удержал нас с видео — вторая камера убрана, своя цела', (tester, rig) async {
      await rig.online();
      rig.engine.dial('1002', video: true);
      await tester.pump();
      final camera = rig.camera.opened.single;
      final connection = FakePeerConnection(remoteSdp: sdpWithVideo);
      final call = rig.helper.outgoing()..peerConnection = connection;
      rig.helper.localStream(call, camera);
      rig.helper.confirm(call);
      await tester.pump();

      connection.remoteSdp = sdpVideoOnHold;
      final second = rig.helper.reofferWithVideo(call, hold: true);
      await tester.pump();
      expect(second.stopped, isTrue);
      expect(camera.getVideoTracks(), [camera.camera]);
      expect(camera.camera!.stopped, isFalse, reason: 'своя камера нужна после удержания');
      expect(rig.call?.video, isTrue);
      expect(rig.call?.camera, isTrue);

      // Собеседник снял удержание — своя камера снова идёт.
      connection.remoteSdp = sdpWithVideo;
      call.session.remoteHold(false);
      rig.helper.reinvite(sip.ReInvite(accept: (_) async => true));
      await tester.pump();
      expect(camera.camera!.enabled, isTrue);
      expect(second.enabled, isFalse);
      expect(rig.call?.camera, isTrue);
    });

    engineTest('видеозвонок с выключенной камерой: после удержания собеседником она по-прежнему выключена', (
      tester,
      rig,
    ) async {
      await rig.online();
      rig.engine.dial('1002', video: true);
      await tester.pump();
      final camera = rig.camera.opened.single;
      final connection = FakePeerConnection(remoteSdp: sdpWithVideo);
      final call = rig.helper.outgoing()..peerConnection = connection;
      rig.helper.localStream(call, camera);
      rig.helper.confirm(call);
      await tester.pump();
      rig.engine.setCamera(false);

      connection.remoteSdp = sdpVideoOnHold;
      final second = rig.helper.reofferWithVideo(call, hold: true);
      await tester.pump();
      connection.remoteSdp = sdpWithVideo;
      call.session.remoteHold(false);
      rig.helper.reinvite(sip.ReInvite(accept: (_) async => true));
      await tester.pump();

      expect(second.stopped, isTrue);
      expect(camera.camera!.enabled, isFalse);
      expect(rig.call?.video, isTrue);
      expect(rig.call?.camera, isFalse);
    });
  });

  group('StreamVideo: картинка на экране', () {
    Future<FakeWebRtcPlatform> show(WidgetTester tester, {bool slow = false}) async {
      final platform = FakeWebRtcPlatform()..slowRenderer = slow;
      platform.install();
      addTearDown(platform.uninstall);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: StreamVideo(stream: FakeMediaStream('cam-1')),
        ),
      );
      return platform;
    }

    Iterable<Object?> closed(FakeWebRtcPlatform platform) => [
      for (final c in platform.calls)
        if (c.method == 'videoRendererDispose') c.arguments,
    ];

    // Закрытие «экрана» проходит через отписку от канала событий телефона, а она в тестах завершается только
    // на настоящем цикле событий. Поэтому даём ему несколько оборотов — считаем обороты, а не миллисекунды.
    Future<void> settle(WidgetTester tester) async {
      for (var turn = 0; turn < 10; turn++) {
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pump();
      }
    }

    testWidgets('показывает поток, а когда картинку убирают — закрывает свой «экран»', (tester) async {
      final platform = await show(tester);
      await tester.pump();
      expect(platform.names, containsAllInOrder(['createVideoRenderer', 'videoRendererSetSrcObject']));

      await tester.pumpWidget(const SizedBox());
      await settle(tester);
      expect(closed(platform), [
        {'textureId': FakeWebRtcPlatform.texture},
      ]);
    });

    testWidgets('картинку убрали раньше, чем телефон завёл «экран», — он всё равно закрывается', (tester) async {
      final platform = await show(tester, slow: true);
      await tester.pumpWidget(const SizedBox());
      await settle(tester);
      expect(closed(platform), isEmpty, reason: 'закрывать ещё нечего');

      // Раньше закрытие к этому моменту уже прошло впустую, и «экран» оставался занятым навсегда.
      platform.finishRenderer();
      await settle(tester);
      expect(closed(platform), [
        {'textureId': FakeWebRtcPlatform.texture},
      ]);
      expect(platform.names, isNot(contains('videoRendererSetSrcObject')), reason: 'показывать уже некому');
    });
  });

  group('SipCameras', () {
    test('открытая камера ждёт своего звонка и после него закрывается', () async {
      final revision = ValueNotifier(0);
      final camera = FakeCamera();
      final cameras = SipCameras(revision: revision, capture: camera.open);

      final stream = await cameras.open('вызов');
      expect(stream, same(camera.opened.single));
      expect(cameras.streamOf('id'), isNull);

      cameras.adopt('вызов', 'id');
      expect(cameras.streamOf('id'), same(stream));
      expect(cameras.videoTracksOf('id'), hasLength(1));
      expect(revision.value, 1);

      cameras.release('id');
      await Future<void>.delayed(Duration.zero);
      expect(cameras.streamOf('id'), isNull);
      expect(camera.opened.single.disposed, isTrue);
      expect(camera.opened.single.audio.stopped, isTrue);
      expect(revision.value, 2);

      // Повторное «звонок закончился» ничего не делает.
      cameras.release('id');
      expect(revision.value, 2);
    });

    test('повторное открытие закрывает камеру, которая так и не понадобилась', () async {
      final camera = FakeCamera();
      final cameras = SipCameras(revision: ValueNotifier(0), capture: camera.open);
      await cameras.open('первый');
      await cameras.open('второй');
      final [first, second] = camera.opened;
      expect(first.disposed, isTrue, reason: 'иначе первая камера осталась бы включённой навсегда');
      expect(second.disposed, isFalse);

      cameras.adopt('второй', 'id');
      expect(cameras.streamOf('id'), same(second));
    });

    test('два открытия завершились не по порядку: остаётся камера того, кто просил последним', () async {
      final camera = FakeCamera()..slow = true;
      final cameras = SipCameras(revision: ValueNotifier(0), capture: camera.open);
      final first = cameras.open('первый');
      final second = cameras.open('второй');
      await pumpEventQueue();

      camera.finishOpening(1);
      final kept = await second;
      camera.finishOpening();
      expect(await first, isNull, reason: 'эта камера уже никому не нужна');

      final [late, old] = camera.opened;
      expect(kept, same(late));
      expect(late.disposed, isFalse);
      expect(old.disposed, isTrue);
      cameras.adopt('второй', 'id');
      expect(cameras.streamOf('id'), same(late));
    });

    test('чужую камеру нельзя ни забрать, ни закрыть', () async {
      final camera = FakeCamera();
      final cameras = SipCameras(revision: ValueNotifier(0), capture: camera.open);
      await cameras.open('второй');

      cameras.adopt('первый', 'id-1');
      expect(cameras.streamOf('id-1'), isNull);
      cameras.releasePending('первый');
      await Future<void>.delayed(Duration.zero);
      expect(camera.opened.single.disposed, isFalse);

      cameras.releasePending('второй');
      await Future<void>.delayed(Duration.zero);
      expect(camera.opened.single.disposed, isTrue);
      cameras.adopt('второй', 'id-2');
      expect(cameras.streamOf('id-2'), isNull, reason: 'закрытую камеру звонку не отдаём');
    });

    test('камеры нет — open возвращает null и ничего не ломает', () async {
      final camera = FakeCamera()..denied = true;
      final revision = ValueNotifier(0);
      final cameras = SipCameras(revision: revision, capture: camera.open);
      expect(await cameras.open('вызов'), isNull);
      cameras.adopt('вызов', 'id');
      cameras.muteFresh('id');
      cameras.switchFacing('id');
      cameras.releasePending('вызов');
      expect(cameras.streamOf('id'), isNull);
      expect(cameras.videoTracksOf('id'), isEmpty);
      expect(revision.value, 0);
    });

    test('закрытие движка закрывает все камеры и никого не извещает', () async {
      final camera = FakeCamera();
      final revision = ValueNotifier(0);
      final cameras = SipCameras(revision: revision, capture: camera.open);
      await cameras.open('первый');
      cameras.adopt('первый', 'id');
      await cameras.open('второй');
      final before = revision.value;

      cameras.closeAll();
      await Future<void>.delayed(Duration.zero);
      expect(camera.opened.every((s) => s.disposed), isTrue);
      expect(revision.value, before);
      expect(cameras.streamOf('id'), isNull);
    });
  });
}

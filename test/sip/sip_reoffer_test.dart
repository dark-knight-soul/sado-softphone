// АТС посреди разговора заново договаривается о звонке и предлагает видео. Здесь работает настоящая библиотека
// звонков, а не подделка: ошибка, из-за которой нужен обход, — её собственная (rtc_session.dart,
// _processInDialogSdpOffer(): на видео в предложении она без спроса открывает камеру).
import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sado/core/models/account.dart';
import 'package:sado/sip/models/call_info.dart';
import 'package:sado/sip/models/link_status.dart';
import 'package:sado/sip/real/sip_engine.dart';

import '../support/sip/mini_pbx.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // Тестам Flutter сеть закрыта; эта АТС живёт в самом тесте, на 127.0.0.1.
  HttpOverrides.global = null;

  late MiniPbx pbx;
  late MiniWebRtc phone;
  late SipEngine engine;

  /// Нам позвонили, мы ответили: обычный разговор, а с [videoPort] — видеозвонок.
  Future<void> talk({int? videoPort}) async {
    expect(await engine.connect(Account(server: pbx.url, number: '1003'), 'secret'), LinkStatus.online);
    engine.call.addListener(() {
      if (engine.call.value?.phase == CallPhase.incoming) engine.accept();
    });
    expect((await pbx.invite(offerSdp(videoPort: videoPort)))?.status, 200);
    expect(engine.call.value?.phase, CallPhase.active);
    expect(phone.cameraRequests, videoPort == null ? 0 : 1);
  }

  setUp(() async {
    pbx = await MiniPbx.start();
    phone = MiniWebRtc()..install();
    engine = SipEngine();
  });

  tearDown(() async {
    engine.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    await pbx.close();
    phone.uninstall();
  });

  test('re-INVITE с видео, доступа к камере нет: АТС получает ответ, разговор идёт', () async {
    await talk();
    final answer = await pbx.reinvite(offerSdp(videoPort: 40002));
    expect(answer?.status, 200, reason: 'без ответа АТС оборвёт разговор');
    expect(phone.cameraRequests, 0);
    expect(engine.call.value?.phase, CallPhase.active);
  });

  test('UPDATE с видео, доступа к камере нет: то же самое', () async {
    await talk();
    final answer = await pbx.update(offerSdp(videoPort: 40002));
    expect(answer?.status, 200, reason: 'без ответа АТС оборвёт разговор');
    expect(phone.cameraRequests, 0);
    expect(engine.call.value?.phase, CallPhase.active);
  });

  test('позвонили мы сами: на видео посреди разговора камера тоже не включается', () async {
    phone.cameraAllowed = true;
    expect(await engine.connect(Account(server: pbx.url, number: '1003'), 'secret'), LinkStatus.online);
    final talking = Completer<void>();
    engine.call.addListener(() {
      if (engine.call.value?.phase == CallPhase.active && !talking.isCompleted) talking.complete();
    });
    engine.dial('1001');
    await talking.future.timeout(const Duration(seconds: 10));
    for (final ask in [pbx.reinvite, pbx.update]) {
      expect((await ask(offerSdp(videoPort: 40002)))?.status, 200, reason: 'без ответа АТС оборвёт разговор');
      expect(phone.offers.last, contains('m=video 0 '));
    }
    expect(phone.cameraRequests, 0);
    expect(engine.call.value?.phase, CallPhase.active);
  });

  test(
    'доступ к камере есть: в обычном разговоре она не включается, даже если видео в предложении отклонено',
    () async {
      phone.cameraAllowed = true;
      await talk();
      expect((await pbx.reinvite(offerSdp(videoPort: 40002)))?.status, 200);
      expect((await pbx.reinvite(offerSdp(videoPort: 0, video: null)))?.status, 200);
      expect((await pbx.update(offerSdp(videoPort: 40002)))?.status, 200);
      expect(phone.cameraRequests, 0);
    },
  );

  test('видеозвонок: собеседник удержал и вернулся — второй камеры нет, видео осталось', () async {
    phone.cameraAllowed = true;
    engine.videoAllowed = true;
    await talk(videoPort: 40002);
    expect(engine.call.value?.video, isTrue);
    expect((await pbx.reinvite(offerSdp(audio: 'sendonly', videoPort: 40002, video: 'sendonly')))?.status, 200);
    expect(phone.micOn, isFalse, reason: 'на удержании нас не слышат');
    expect((await pbx.reinvite(offerSdp(videoPort: 40002)))?.status, 200);
    expect(phone.micOn, isTrue);
    expect(phone.cameraRequests, 1);
    expect(engine.call.value?.video, isTrue);
    expect(phone.offers, everyElement(contains('m=video 40002')), reason: 'в видеозвонке от видео не отказываемся');
  });

  test('обычный разговор: от предложенного видео отказываемся, звук остаётся', () async {
    await talk();
    for (final ask in [pbx.reinvite, pbx.update]) {
      expect((await ask(offerSdp(videoPort: 40002)))?.status, 200);
      expect(phone.offers.last, contains('m=video 0 '));
      expect(phone.offers.last, contains('m=audio 40000 '));
    }
  });

  test('собеседник выключил только видео: это не удержание, микрофон работает', () async {
    await talk();
    expect((await pbx.reinvite(offerSdp(videoPort: 40002, video: 'inactive')))?.status, 200);
    expect(phone.micOn, isTrue);
  });

  test('предложение АТС испорчено: отвечаем отказом, а следующее, нормальное, принимаем', () async {
    await talk();
    final broken = offerSdp().replaceFirst('t=0 0', 'a');
    expect((await pbx.reinvite(broken))?.status, 488);
    expect((await pbx.update(broken))?.status, 488);
    expect((await pbx.update(offerSdp()))?.status, 200);
    expect((await pbx.reinvite(offerSdp()))?.status, 200);
    expect(engine.call.value?.phase, CallPhase.active);
  });
}

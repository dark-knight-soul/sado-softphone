// АТС отвечает на наш вызов негодно. Здесь работает настоящая библиотека звонков: ошибки, из-за которых после
// такого ответа оставался включённым микрофон или не действовало «Завершить», — её собственные (rtc_session.dart,
// _receiveInviteResponse() и _acceptAndTerminate()).
import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sado/core/models/account.dart';
import 'package:sado/sip/models/call_failure.dart';
import 'package:sado/sip/models/call_info.dart';
import 'package:sado/sip/models/link_status.dart';
import 'package:sado/sip/real/sip_engine.dart';
import 'package:sado/sip/real/sip_guard.dart';
import 'package:sado/sip/real/sip_media.dart';

// Проверяем тем же разбором, что у библиотеки.
// ignore: implementation_imports
import 'package:sip_ua/src/parser.dart' as parser;

import '../support/sip/mini_pbx.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  late MiniPbx pbx;
  late MiniWebRtc phone;
  late SipEngine engine;
  late List<CallFailure> failures;

  setUp(() async {
    pbx = await MiniPbx.start();
    phone = MiniWebRtc()..install();
    engine = SipEngine();
    failures = [];
    engine.failures.listen((e) => failures.add(e.kind));
    expect(await engine.connect(Account(server: pbx.url, number: '1003'), 'secret'), LinkStatus.online);
  });

  tearDown(() async {
    engine.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    await pbx.close();
    phone.uninstall();
  });

  Future<void> until(bool Function() done, {Duration patience = const Duration(seconds: 5)}) async {
    final watch = Stopwatch()..start();
    while (!done() && watch.elapsed < patience) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  final noMedia = offerSdp().split('m=').first;
  for (final (what, answers, rejected) in [
    ('200 без описания', [('200 OK', '')], false),
    ('183 с описанием, потом 200 без него', [('183 Session Progress', offerSdp()), ('200 OK', '')], false),
    ('200 с описанием, которое не принял WebRTC', [('200 OK', offerSdp())], true),
    ('200 без строк «m=»', [('200 OK', noMedia)], false),
    ('200 с неразборчивым описанием', [('200 OK', offerSdp().replaceFirst('t=0 0', 'a'))], false),
  ]) {
    test('$what: вызов снят, микрофон и соединение закрыты, АТС получила «конец связи»', () async {
      pbx.answers = answers;
      phone.rejectRemote = rejected;
      engine.dial('1001');
      await until(() => phone.micsOpened > 0);
      expect(phone.micsOpened, 1);
      await until(() => engine.call.value == null && phone.openMics == 0 && phone.openConnections == 0);
      expect(engine.call.value, isNull);
      expect(phone.openMics, 0, reason: 'экрана звонка нет — микрофон не должен работать');
      expect(phone.openConnections, 0);
      expect(failures, [CallFailure.other]);
      await until(() => pbx.received.contains('BYE'));
      expect(pbx.received, contains('BYE'));
    });
  }

  test(
    'библиотека сорвалась и о конце не сообщит: «Завершить» всё равно убирает звонок и закрывает микрофон',
    () async {
      pbx.answerWithoutTag = true;
      // Ошибки самой библиотеки в этом тесте ожидаемы: в приложении они попадают в журнал сбоев.
      final errors = <Object>[];
      engine.dispose();
      runZonedGuarded(() {
        engine = SipEngine();
        unawaited(engine.connect(Account(server: pbx.url, number: '1003'), 'secret'));
      }, (e, _) => errors.add(e));
      await until(() => engine.link.value == LinkStatus.online);
      runZonedGuarded(() => engine.dial('1001'), (e, _) => errors.add(e));
      await until(() => phone.openMics > 0);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(engine.call.value?.phase, CallPhase.outgoing);
      engine.hangUp();
      await until(() => engine.call.value == null, patience: SipMedia.endTimeout * 2);
      expect(engine.call.value, isNull);
      await until(() => phone.openMics == 0);
      await until(() => phone.openConnections == 0);
      expect(phone.openMics, 0);
      expect(phone.openConnections, 0);
      expect(errors, everyElement(isA<TypeError>()));
    },
  );

  test('после негодного ответа следующий вызов идёт как обычно', () async {
    pbx.answers = [('200 OK', noMedia)];
    engine.dial('1001');
    await until(() => engine.call.value == null);
    pbx.answers = null;
    engine.dial('1001');
    await until(() => engine.call.value?.phase == CallPhase.active);
    expect(engine.call.value?.phase, CallPhase.active);
    expect(phone.openMics, 1);
    engine.hangUp();
    await until(() => engine.call.value == null && phone.openMics == 0);
    expect(phone.openMics, 0);
  });

  test('огромный срок сеанса: разговор идёт, обновлениями АТС не засыпаем', () async {
    // 2 в степени 61: на таком числе пауза таймера библиотеки (срок × 500 мс) переполняется и становится нулевой.
    pbx.answerHeaders = ['Session-Expires: ${1 << 61};refresher=uac'];
    engine.dial('1001');
    await until(() => engine.call.value?.phase == CallPhase.active);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(engine.call.value?.phase, CallPhase.active);
    expect(pbx.received.where((m) => m == 'UPDATE' || m == 'INVITE'), ['INVITE']);
  });

  test(
    'АТС прислала второй вызов с номером идущего разговора и отменила его: разговор на экране и продолжается',
    () async {
      final answered = pbx.invite(offerSdp());
      await until(() => engine.call.value?.phase == CallPhase.incoming);
      engine.accept();
      expect((await answered)?.status, 200);
      await until(() => engine.call.value?.phase == CallPhase.active);

      pbx.inviteTwin();
      await Future<void>.delayed(const Duration(milliseconds: 500));
      expect(engine.call.value?.phase, CallPhase.active);
      expect(engine.other.value, isNull);
      expect(phone.openMics, 1);

      engine.hangUp();
      await until(() => engine.call.value == null && phone.openMics == 0 && phone.openConnections == 0);
      expect(engine.call.value, isNull);
      expect(phone.openMics, 0);
      expect(phone.openConnections, 0);
      await until(() => pbx.received.contains('BYE'));
      expect(pbx.received, contains('BYE'));
    },
  );

  for (final mic in [true, false]) {
    test('звонящий сбросил, едва человек нажал «Ответить», микрофон ${mic ? 'открылся' : 'занят'}: '
        'ни микрофона, ни соединения не остаётся', () async {
      unawaited(pbx.invite(offerSdp()));
      await until(() => engine.call.value?.phase == CallPhase.incoming);
      phone
        ..micAllowed = mic
        ..connectionDelay = const Duration(milliseconds: 300);
      // О снятом звонке библиотека бросает ошибку из answer(), когда соединение уже создано;
      // в приложении она попадает в журнал сбоев.
      final errors = <Object>[];
      runZonedGuarded(engine.accept, (e, _) => errors.add(e));
      pbx.cancelInvite();
      await until(() => errors.isNotEmpty);
      expect(errors.map((e) => '${e.runtimeType}'), ['InvalidStateError']);
      expect(phone.micsOpened, mic ? 1 : 0);
      await until(() => engine.call.value == null && phone.openMics == 0 && phone.openConnections == 0);
      expect(engine.call.value, isNull);
      expect(phone.openMics, 0);
      expect(phone.openConnections, 0);
    });
  }

  group('saferSipText', () {
    String message(String first, String cseq, {String extra = '', String body = ''}) =>
        '$first\r\nCSeq: $cseq\r\n${extra}Content-Length: ${body.length}\r\n\r\n$body';

    test('обычные сообщения не меняет', () {
      for (final text in [
        message('SIP/2.0 200 OK', '1 INVITE', extra: 'Session-Expires: 1800;refresher=uas\r\n', body: offerSdp()),
        message('SIP/2.0 200 OK', '1 INVITE'),
        message('NOTIFY sip:1003@x SIP/2.0', '2 NOTIFY', body: '<presence/>'),
        message('SIP/2.0 200 OK', '3 OPTIONS', body: 'не описание'),
        message('INVITE sip:1003@x SIP/2.0', '4 INVITE', body: 'не описание'),
        'обрывок',
        '\r\n\r\n',
      ]) {
        expect(saferSipText(text), text);
      }
    });

    test('негодное описание убирает из ответа на вызов вместе с его длиной', () {
      for (final body in ['v=0\r\ns=-\r\n', 'мусор']) {
        expect(saferSipText(message('SIP/2.0 200 OK', '1 INVITE', body: body)), message('SIP/2.0 200 OK', '1 INVITE'));
      }
    });

    test('перенос строки и лишние пробелы в заголовке проверку не обходят', () {
      final huge = '${1 << 61}';
      for (final text in [
        message('SIP/2.0 200 OK', '1 INVITE', extra: 'Session-Expires\r\n : $huge\r\n'),
        message('SIP/2.0 200 OK', '1 INVITE', extra: 'Session-Expires:\r\n\t$huge\r\n'),
        message('SIP/2.0 200 OK', '1 INVITE', extra: '\u00A0Session-Expires: $huge\r\n'),
        'SIP/2.0 200 OK\r\n Session-Expires: $huge\r\nCSeq: 1 INVITE\r\nContent-Length: 0\r\n\r\n',
        message('SIP/3.0 200 OK', '1 INVITE', body: 'v=0\r\ns=-\r\n'),
        message('SIP/2.0 200 OK', '1\r\n INVITE', body: 'v=0\r\ns=-\r\n'),
      ]) {
        final safe = saferSipText(text);
        final read = safe == null ? null : parser.parseMessage(safe, null);
        expect(read?.session_expires ?? 0, lessThanOrEqualTo(86400), reason: text);
        expect(read?.body ?? '', isEmpty, reason: text);
      }
    });

    test('новый вызов с номером идущего звонка не пропускает, остальные — пропускает', () {
      String invite({String to = '<sip:1003@x>', String id = 'call-1'}) => message(
        'INVITE sip:1003@x SIP/2.0',
        '7 INVITE',
        extra: 'From: <sip:1001@x>;tag=caller\r\nTo: $to\r\nCall-ID: $id\r\n',
      );
      bool isLive(String id) => id == 'call-1caller';
      expect(saferSipText(invite(), isLive: isLive), isNull);
      expect(saferSipText(invite(id: 'call-2'), isLive: isLive), isNotNull);
      expect(
        saferSipText(invite(to: '<sip:1003@x>;tag=me'), isLive: isLive),
        isNotNull,
        reason: 'удержание и т. п.',
      );
    });

    test('срок сеанса обрезает до суток, в полном и коротком заголовке', () {
      for (final (from, to) in [
        ('Session-Expires: 9000000000000000000;refresher=uas', 'Session-Expires: 86400;refresher=uas'),
        ('x: 999999999', 'x: 86400'),
        // Такое число библиотека не разберёт и срока не заведёт вовсе.
        ('x: 99999999999999999999999999', 'x: 99999999999999999999999999'),
        ('SESSION-EXPIRES :86401', 'SESSION-EXPIRES :86400'),
        ('Session-Expires: 86400', 'Session-Expires: 86400'),
        ('X-Limit: 99999999', 'X-Limit: 99999999'),
      ]) {
        final text = message('SIP/2.0 200 OK', '1 UPDATE', extra: '$from\r\n');
        expect(saferSipText(text), message('SIP/2.0 200 OK', '1 UPDATE', extra: '$to\r\n'), reason: from);
      }
    });
  });
}

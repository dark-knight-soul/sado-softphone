// Проверка настоящего движка (SipEngine) без АТС: поднимаем на этом же компьютере крошечный
// учебный SIP-сервер поверх WebSocket. Он принимает регистрацию с паролем по тем же правилам (Digest),
// что Kamailio и Asterisk, и умеет прислать входящий звонок — ровно до ответа на него (дальше нужен
// настоящий звук, которого на компьютере разработчика нет).
//
// В этом файле нарочно нет testWidgets: тестовая обвязка Flutter запрещает настоящую сеть,
// а здесь она нужна (только до 127.0.0.1).
//
// Сеть и часы здесь настоящие, поэтому срок на один тест — минута, а не обычные полминуты: когда компьютер занят
// (рядом идёт полный прогон тестов), программа может замереть на несколько секунд, и запас нужен на это.
// Сами ожидания внутри тестов ограничены своими сроками (до 20 секунд), так что зависший движок по-прежнему
// виден сразу и с понятной причиной.
//
// Метка «network» — тесты с настоящей сетью (127.0.0.1) и настоящими часами: их можно пропустить
// (`flutter test --exclude-tags network`), когда нужен быстрый прогон или порты на машине заняты.
@Tags(['network'])
@Timeout(Duration(seconds: 60))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sado/core/models/account.dart';
import 'package:sado/core/models/push_info.dart';
import 'package:sado/sip/models/call_failure.dart';
import 'package:sado/sip/models/call_info.dart';
import 'package:sado/sip/models/link_status.dart';
import 'package:sado/sip/real/sip_engine.dart';
import 'package:sado/sip/real/sip_presence.dart';

const _realm = 'sado-test';
const _nonce = 'f00dfeed';

String _md5(String s) => md5.convert(utf8.encode(s)).toString();

/// Учебный регистратор: без пароля отвечает «401, представьтесь», с верным — «200 OK».
class FakeRegistrar {
  FakeRegistrar._(this._server, this.password) : port = _server.port;

  final HttpServer _server;
  final String password;

  /// Сколько раз клиент присылал REGISTER (вместе с повтором после 401).
  int registers = 0;
  String? lastUser;
  String? lastUserAgent;

  /// Срок из последнего REGISTER («0» — снятие регистрации).
  String? lastExpires;

  /// Адрес приложения из последнего REGISTER (заголовок Contact) — по нему АТС находит телефон.
  String? lastContact;

  /// Часы сервера: идут с его запуска и не зависят от перевода времени на компьютере.
  final clock = Stopwatch()..start();

  /// Подписки на статусы: на какой адрес и когда (по [clock]) пришли. Сервер на них не отвечает — нам важен
  /// только темп.
  final subscribes = <(String, Duration)>[];

  /// Ответы приложения на наши запросы, по порядку: «180 INVITE», «603 INVITE», «200 CANCEL».
  final replies = <String>[];

  /// Какие звонки (Call-ID) мы подтвердили после отказа приложения, по порядку.
  final acks = <String>[];

  WebSocket? _socket;
  int _calls = 0;

  /// Запоминаем сразу: у остановленного сервера порт уже не спросить, а ответы приложения ещё могут прийти.
  final int port;

  static Future<FakeRegistrar> start({required String password}) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final registrar = FakeRegistrar._(server, password);
    server.listen((request) async {
      final socket = await WebSocketTransformer.upgrade(request, protocolSelector: (_) => 'sip');
      registrar._socket = socket;
      socket.listen((data) {
        final text = data is String ? data : utf8.decode(data as List<int>);
        final reply = registrar._handle(text);
        if (reply != null) socket.add(reply);
      });
    });
    return registrar;
  }

  /// Присылает приложению входящий звонок от [from]. [video] — звонящий предлагает ещё и видео.
  void invite({String from = '1001', String name = 'Reception', bool video = false}) {
    final sdp = [
      'v=0',
      'o=- 1 1 IN IP4 127.0.0.1',
      's=-',
      'c=IN IP4 127.0.0.1',
      't=0 0',
      'm=audio 40000 RTP/AVP 0',
      if (video) 'm=video 40002 RTP/AVP 96',
      '',
    ].join('\r\n');
    _socket!.add(
      [
        ..._callHead('INVITE', ++_calls, from: from, name: name),
        'Contact: <sip:$from@127.0.0.1:$port;transport=ws>',
        'Content-Type: application/sdp',
        'Content-Length: ${utf8.encode(sdp).length}',
        '',
        sdp,
      ].join('\r\n'),
    );
    _lastFrom = from;
    _lastName = name;
  }

  String _lastFrom = '';
  String _lastName = '';

  /// Звонящий передумал: отменяет последний присланный звонок.
  void cancel() => _socket!.add(
    [..._callHead('CANCEL', _calls, from: _lastFrom, name: _lastName), 'Content-Length: 0', '', ''].join('\r\n'),
  );

  /// Начало запроса про звонок номер [n]. У отмены и подтверждения оно обязано совпадать с самим звонком —
  /// по нему приложение понимает, о каком звонке речь.
  List<String> _callHead(String method, int n, {required String from, required String name}) => [
    '$method sip:1007@127.0.0.1;transport=ws SIP/2.0',
    'Via: SIP/2.0/WS 127.0.0.1:$port;branch=z9hG4bKcall$n',
    'Max-Forwards: 70',
    'From: "$name" <sip:$from@127.0.0.1>;tag=caller$n',
    'To: <sip:1007@127.0.0.1>',
    'Call-ID: call-$n',
    'CSeq: 1 $method',
  ];

  Map<String, String> _headersOf(List<String> lines) {
    final headers = <String, String>{};
    for (final line in lines.skip(1)) {
      if (line.isEmpty) break;
      final i = line.indexOf(':');
      if (i > 0) headers[line.substring(0, i).trim().toLowerCase()] = line.substring(i + 1).trim();
    }
    return headers;
  }

  /// Ответ приложения на наш запрос. На окончательный отказ от звонка отвечаем подтверждением (ACK) —
  /// без него приложение ещё полминуты ждало бы его.
  ///
  /// Подтверждаем именно тот звонок, от которого отказались: всё, по чему приложение узнаёт звонок (Via с меткой
  /// запроса, From, To, Call-ID), берём из самого ответа. Брать «последний присланный звонок» нельзя: пока отказ
  /// шёл к нам, тест мог прислать следующий звонок, и подтверждение ушло бы не тому.
  String? _onReply(List<String> lines) {
    final code = int.tryParse(lines.first.split(' ')[1]) ?? 0;
    final headers = _headersOf(lines);
    final cseq = (headers['cseq'] ?? '').split(' ');
    final method = cseq.last;
    replies.add('$code $method');
    if (method != 'INVITE' || code < 300) return null;
    acks.add(headers['call-id'] ?? '');
    return [
      'ACK sip:1007@127.0.0.1;transport=ws SIP/2.0',
      'Via: ${headers['via']}',
      'Max-Forwards: 70',
      'From: ${headers['from']}',
      'To: ${headers['to']}',
      'Call-ID: ${headers['call-id']}',
      'CSeq: ${cseq.first} ACK',
      'Content-Length: 0',
      '',
      '',
    ].join('\r\n');
  }

  String? _handle(String message) {
    final lines = message.split('\r\n');
    final start = lines.first.split(' ');
    if (start.length >= 2 && start[0] == 'SIP/2.0') return _onReply(lines);
    if (start.length >= 3 && start[0] == 'SUBSCRIBE') subscribes.add((start[1], clock.elapsed));
    if (start.length < 3 || start[0] != 'REGISTER') return null;
    registers++;
    final uri = start[1];
    final headers = _headersOf(lines);
    lastUserAgent = headers['user-agent'];
    lastContact = headers['contact'];
    lastExpires = headers['expires'] ?? RegExp(r'expires=(\d+)').firstMatch(headers['contact'] ?? '')?.group(1);

    String response(String status, [List<String> extra = const []]) => [
      'SIP/2.0 $status',
      'Via: ${headers['via']}',
      'From: ${headers['from']}',
      'To: ${headers['to']};tag=registrar',
      'Call-ID: ${headers['call-id']}',
      'CSeq: ${headers['cseq']}',
      ...extra,
      'Content-Length: 0',
      '',
      '',
    ].join('\r\n');

    final challenge = ['WWW-Authenticate: Digest realm="$_realm", nonce="$_nonce", algorithm=MD5'];
    final auth = headers['authorization'];
    if (auth == null) return response('401 Unauthorized', challenge);

    String? field(String name) => RegExp('$name="?([^",]+)"?').firstMatch(auth)?.group(1);
    final user = field('username');
    lastUser = user;
    final ha1 = _md5('$user:$_realm:$password');
    final ha2 = _md5('REGISTER:${field('uri') ?? uri}');
    final qop = field('qop');
    final expected = qop == null
        ? _md5('$ha1:$_nonce:$ha2')
        : _md5('$ha1:$_nonce:${field('nc')}:${field('cnonce')}:$qop:$ha2');
    if (field('response') != expected) return response('401 Unauthorized', challenge);
    return response('200 OK', ['Contact: ${headers['contact']}', 'Expires: 300']);
  }

  Future<void> stop() => _server.close(force: true);
}

void main() {
  late FakeRegistrar registrar;
  late SipEngine engine;

  // Самая длинная пауза, на которую программа замирала во время теста. Если тест не уложился в срок, по ней
  // видно, виноват движок или компьютер: раз в 100 мс срабатывает таймер, и разрыв между срабатываниями — это
  // время, когда программа не работала вовсе.
  final pulse = Stopwatch();
  Timer? pulseTimer;
  var lastPulse = Duration.zero;
  var longestPause = Duration.zero;

  setUp(() async {
    pulse
      ..reset()
      ..start();
    lastPulse = Duration.zero;
    longestPause = Duration.zero;
    pulseTimer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      final now = pulse.elapsed;
      if (now - lastPulse > longestPause) longestPause = now - lastPulse;
      lastPulse = now;
    });
    registrar = await FakeRegistrar.start(password: 'right-password');
    engine = SipEngine();
  });

  tearDown(() async {
    pulseTimer?.cancel();
    // Пауза могла ещё не кончиться к последнему срабатыванию таймера — учитываем и её хвост.
    if (pulse.elapsed - lastPulse > longestPause) longestPause = pulse.elapsed - lastPulse;
    if (longestPause > const Duration(seconds: 3)) {
      // ignore: avoid_print
      print(
        'Примечание: во время теста программа замирала на ${longestPause.inMilliseconds} мс — компьютер перегружен.',
      );
    }
    engine.dispose();
    // Учебный сервер — не то, что мы проверяем: если он не остановился, говорим об этом прямо, а не ждём,
    // пока у теста молча выйдет срок.
    await registrar.stop().timeout(
      const Duration(seconds: 10),
      onTimeout: () => fail('учебный сервер не остановился за 10 секунд'),
    );
  });

  Account account() => Account(server: 'ws://127.0.0.1:${registrar.port}/ws', number: '1007');

  /// Ждёт, пока сбудется [ok]: сеть настоящая, поэтому событие приходит не сразу.
  Future<void> until(bool Function() ok, {String? reason}) async {
    final watch = Stopwatch()..start();
    while (!ok()) {
      if (watch.elapsed > const Duration(seconds: 10)) fail('не дождались: ${reason ?? 'условие'}');
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  test('верный пароль: приложение регистрируется на АТС и выходит на связь', () async {
    final result = await engine.connect(account(), 'right-password').timeout(const Duration(seconds: 20));

    expect(result, LinkStatus.online);
    expect(engine.link.value, LinkStatus.online);
    expect(registrar.lastUser, '1007');
    // Первый REGISTER без пароля, второй — с ответом на запрос сервера.
    expect(registrar.registers, 2);
    expect(registrar.lastUserAgent, startsWith('Sado-Mobile/'));
  });

  test('подписки на статусы уходят по одной с паузой, а не пачкой', () async {
    expect(await engine.connect(account(), 'right-password').timeout(const Duration(seconds: 20)), LinkStatus.online);

    // Внешний номер и буквы в подписку не попадают вовсе.
    final asked = registrar.clock.elapsed;
    engine.watchPresence({'1001', '1002', '+998901234567', 'reception', '1003'});
    await until(() => registrar.subscribes.length >= 3, reason: 'три подписки');
    expect(
      [for (final s in registrar.subscribes) s.$1],
      ['sip:1001@127.0.0.1', 'sip:1002@127.0.0.1', 'sip:1003@127.0.0.1'],
    );
    // Темп меряем от просьбы приложения, а не между приходами на сервер: подписка номер i не могла уйти раньше,
    // чем через i пауз после просьбы, а дойти могла только позже. Нагрузка на компьютер такую проверку не ломает —
    // она лишь задерживает приход. Зазор между приходами, наоборот, под нагрузкой сжимается: первая подписка
    // задержалась, вторая пришла вовремя — и между ними уже меньше паузы, хотя уходили они как положено.
    // Точные паузы («первая сразу, следующая ровно через полсекунды») проверяет sip_presence_test на управляемом времени.
    const slack = Duration(milliseconds: 10); // таймер считает целыми миллисекундами
    for (var i = 0; i < registrar.subscribes.length; i++) {
      final sinceAsked = registrar.subscribes[i].$2 - asked;
      expect(
        sinceAsked,
        greaterThanOrEqualTo(SipPresence.subscribeGap * i - slack),
        reason: 'подписка $i ушла раньше срока',
      );
    }

    // Повторная просьба следить за теми же номерами новых подписок не порождает.
    engine.watchPresence({'1001', '1002', '1003'});
    await Future<void>.delayed(SipPresence.subscribeGap * 1.5);
    expect(registrar.subscribes, hasLength(3));
  });

  test('«уснуть» дожидается, пока АТС подтвердит снятие регистрации', () async {
    expect(await engine.connect(account(), 'right-password').timeout(const Duration(seconds: 20)), LinkStatus.online);
    final before = registrar.registers;

    // Срок — только чтобы зависший движок был виден сразу; сам sleep() ждёт АТС не дольше 5 секунд.
    await engine.sleep().timeout(const Duration(seconds: 20));

    // К моменту возврата запрос на снятие регистрации уже дошёл до сервера (и сервер на него ответил).
    expect(registrar.registers, greaterThan(before));
    expect(registrar.lastExpires, '0');
    expect(engine.link.value, LinkStatus.offline);
    // Что sleep() возвращается по ответу АТС, а не по истечении своего срока, здесь не меряем: по настоящим часам
    // под нагрузкой такая проверка мигала бы. Это проверяет sip_connection_test на управляемом времени
    // («останавливает подключение и дожидается…», «АТС молчит — ждём не дольше 5 секунд»).

    // После сна можно вернуться на связь тем же движком.
    expect(await engine.connect(account(), 'right-password').timeout(const Duration(seconds: 20)), LinkStatus.online);
  });

  test('повторное подключение не оставляет первое ждать вечно', () async {
    final first = engine.connect(account(), 'right-password');
    final second = engine.connect(account(), 'right-password');
    // Первое отменено вторым и узнаёт об этом сразу, а не висит без конца.
    expect(await first.timeout(const Duration(seconds: 20)), LinkStatus.offline);
    expect(await second.timeout(const Duration(seconds: 20)), LinkStatus.online);
  });

  test('«уснуть» посреди подключения: ожидавший итога получает ответ, связь остаётся «не на связи»', () async {
    final pending = engine.connect(account(), 'right-password', keepTrying: true);
    await engine.sleep();
    expect(await pending.timeout(const Duration(seconds: 20)), anyOf(LinkStatus.offline, LinkStatus.online));
    expect(engine.link.value, LinkStatus.offline);
    // Настоящей библиотеке даём секунду прислать то, что она не успела до остановки (соединение, регистрация):
    // связь от этого меняться не должна. Здесь проверяется «ничего не случилось», поэтому нагрузка на компьютер
    // тест не ломает. Что таймер подключения (12 секунд) снят и позже не объявит «сбой сети», проверяет
    // sip_connection_test на управляемом времени («если не были на связи, ждать нечего») — ждать его здесь
    // по настоящим часам незачем.
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(engine.link.value, LinkStatus.offline);

    // И вернуться на связь после этого можно тем же движком.
    expect(await engine.connect(account(), 'right-password').timeout(const Duration(seconds: 20)), LinkStatus.online);
  });

  test('неверный пароль: отказ с причиной «вход», без бесконечных повторов', () async {
    final result = await engine.connect(account(), 'wrong-password').timeout(const Duration(seconds: 20));

    expect(result.state, LinkState.failed);
    expect(result.error, LinkError.auth);
    final attempts = registrar.registers;
    // После отказа движок останавливается: за перебор пароля сервер может заблокировать адрес.
    await Future<void>.delayed(const Duration(seconds: 4));
    expect(registrar.registers, attempts);
  });

  test('сервер недоступен: отказ с причиной «сеть», а не зависание', () async {
    // Адрес только что остановленного сервера: там точно никто не слушает. Соседний порт (на единицу больше)
    // для этого не годится — он может оказаться занят другой программой.
    await registrar.stop();
    final dead = account();

    final result = await engine.connect(dead, 'right-password').timeout(const Duration(seconds: 20));

    expect(result.state, LinkState.failed);
    expect(result.error, LinkError.network);
  });

  Future<void> online({PushInfo? push}) async {
    final result = await engine.connect(account(), 'right-password', push: push).timeout(const Duration(seconds: 20));
    expect(result, LinkStatus.online);
  }

  group('режим «будить по звонку»', () {
    test('сведения о push доезжают до АТС в адресе приложения (RFC 8599)', () async {
      await online(
        push: const PushInfo(provider: 'fcm', project: 'sado-app', token: 'device-token'),
      );

      final contact = registrar.lastContact!;
      expect(contact, contains('pn-provider=fcm'));
      expect(contact, contains('pn-param=sado-app'));
      expect(contact, contains('pn-prid=device-token'));
      // Параметры должны стоять внутри адреса (в угловых скобках): иначе АТС примет их за свойства
      // заголовка и не запомнит вместе с адресом.
      final address = RegExp('<([^>]*)>').firstMatch(contact)!.group(1)!;
      expect(address, contains('pn-prid=device-token'));
    });

    test('без этого режима про push в регистрации ни слова', () async {
      await online();
      expect(registrar.lastContact, isNot(contains('pn-')));
    });
  });

  group('входящий звонок', () {
    test('приложение показывает, кто звонит, и отвечает АТС «звоню»', () async {
      await online();
      registrar.invite(from: '1001', name: 'Reception');
      await until(() => engine.call.value != null, reason: 'входящий звонок');

      final call = engine.call.value!;
      expect(call.phase, CallPhase.incoming);
      expect(call.incoming, isTrue);
      expect(call.number, '1001');
      expect(call.name, 'Reception');
      expect(call.video, isFalse);
      await until(() => registrar.replies.contains('180 INVITE'), reason: 'ответ «звоню»');
    });

    test('звонок с видео — видеозвонок, только если АТС разрешила нам видео', () async {
      await online();
      registrar.invite(video: true);
      await until(() => engine.call.value != null, reason: 'входящий звонок');
      expect(engine.call.value!.video, isFalse, reason: 'пока видео не разрешено, это обычный звонок');
      engine.hangUp();
      await until(() => engine.call.value == null, reason: 'звонок отклонён');

      engine.videoAllowed = true;
      registrar.invite(video: true);
      await until(() => engine.call.value != null, reason: 'второй входящий');
      expect(engine.call.value!.video, isTrue);

      // А звонок без видео остаётся обычным и при разрешённом видео.
      engine.hangUp();
      await until(() => engine.call.value == null, reason: 'второй звонок отклонён');
      registrar.invite();
      await until(() => engine.call.value != null, reason: 'третий входящий');
      expect(engine.call.value!.video, isFalse);

      // Каждый отказ сервер подтвердил по своему звонку, хотя следующий звонок присылался сразу.
      await until(() => registrar.acks.length == 2, reason: 'подтверждения отказов');
      expect(registrar.acks, ['call-1', 'call-2']);
    });

    test('«Отклонить» отвечает АТС «отклонено» (603), а не «недоступен»', () async {
      await online();
      final failures = <CallFailure>[];
      final sub = engine.failures.listen((e) => failures.add(e.kind));
      registrar.invite();
      await until(() => engine.call.value != null, reason: 'входящий звонок');

      engine.hangUp();
      expect(engine.call.value, isNull);
      await until(() => registrar.replies.contains('603 INVITE'), reason: 'ответ «отклонено»');
      expect(failures, isEmpty, reason: 'свой отказ — не сбой, показывать нечего');
      await sub.cancel();
    });

    test('«занят» отвечает АТС «занято» (486) — она может увести звонок на другой номер', () async {
      await online();
      registrar.invite();
      await until(() => engine.call.value != null, reason: 'входящий звонок');

      engine.reject();
      expect(engine.call.value, isNull);
      await until(() => registrar.replies.contains('486 INVITE'), reason: 'ответ «занято»');
    });

    test('звонящий передумал — экран входящего убирается без сообщения о сбое', () async {
      await online();
      final failures = <CallFailure>[];
      final sub = engine.failures.listen((e) => failures.add(e.kind));
      registrar.invite();
      await until(() => engine.call.value != null, reason: 'входящий звонок');

      registrar.cancel();
      await until(() => engine.call.value == null, reason: 'звонок убран');
      // Отмену приложение подтверждает, а сам звонок закрывает ответом «запрос отменён».
      await until(() => registrar.replies.contains('487 INVITE'), reason: 'ответ «запрос отменён»');
      expect(registrar.replies, contains('200 CANCEL'));
      expect(failures, isEmpty);
      await sub.cancel();
    });

    test('второй звонок, пока на первый ещё не ответили, получает «занято»', () async {
      await online();
      registrar.invite(from: '1001');
      await until(() => engine.call.value != null, reason: 'первый входящий');
      registrar.invite(from: '1002');
      await until(() => registrar.replies.contains('486 INVITE'), reason: 'ответ «занято» второму');

      expect(engine.call.value!.number, '1001', reason: 'первый звонок продолжает звонить');
      expect(engine.other.value, isNull);
    });
  });

  test('без связи звонок не начинается, а человек получает причину', () async {
    final failures = <CallFailure>[];
    final sub = engine.failures.listen((e) => failures.add(e.kind));

    engine.dial('1002');
    await Future<void>.delayed(Duration.zero);

    expect(engine.call.value, isNull);
    expect(failures, [CallFailure.offline]);
    await sub.cancel();
  });
}

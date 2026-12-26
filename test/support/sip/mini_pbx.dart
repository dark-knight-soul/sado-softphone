// Маленькая АТС для тестов с НАСТОЯЩЕЙ библиотекой звонков (sip_ua): принимает вход, звонит сама или отвечает на
// вызов и посреди разговора присылает новые предложения (re-INVITE, UPDATE). Подделан только телефон под библиотекой — микрофон,
// камера и соединение WebRTC ([MiniWebRtc]). Нужна там, где подделка библиотеки (fake_sip.dart) повторяла бы лишь
// наше представление о ней.
import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _audio = 'm=audio 40000 UDP/TLS/RTP/SAVPF 111\r\nc=IN IP4 127.0.0.1\r\na=mid:0\r\na=rtpmap:111 opus/48000/2\r\n';
const _head = 'v=0\r\no=- 1 1 IN IP4 127.0.0.1\r\ns=-\r\nt=0 0\r\n';

/// Описание звонка: звук и, если [videoPort] задан, видео (порт 0 — видео отклонено).
String offerSdp({String audio = 'sendrecv', int? videoPort, String? video = 'sendrecv'}) =>
    '$_head${_audio}a=$audio\r\n'
    '${videoPort == null ? '' : 'm=video $videoPort UDP/TLS/RTP/SAVPF 96\r\nc=IN IP4 127.0.0.1\r\na=mid:1\r\n'
              'a=rtpmap:96 VP8/90000\r\n${video == null ? '' : 'a=$video\r\n'}'}';

/// Сообщение SIP: первая строка, заголовки (имена — строчными) и тело.
class SipText {
  SipText(String raw) {
    final cut = raw.indexOf('\r\n\r\n');
    final lines = (cut < 0 ? raw : raw.substring(0, cut)).split('\r\n');
    body = cut < 0 ? '' : raw.substring(cut + 4);
    first = lines.first;
    for (final line in lines.skip(1)) {
      final colon = line.indexOf(':');
      if (colon > 0) {
        headers
            .putIfAbsent(line.substring(0, colon).trim().toLowerCase(), () => [])
            .add(line.substring(colon + 1).trim());
      }
    }
  }

  late final String first;
  late final String body;
  final headers = <String, List<String>>{};

  bool get isResponse => first.startsWith('SIP/2.0');
  int get status => int.parse(first.split(' ')[1]);
  String get method => first.split(' ').first;
  String header(String name) => headers[name]!.first;
}

class MiniPbx {
  MiniPbx._(this._server) {
    _server.transform(WebSocketTransformer(protocolSelector: (_) => 'sip')).listen((socket) {
      _socket = socket;
      socket.listen((data) => _receive(SipText(data as String)));
    });
  }

  static Future<MiniPbx> start() async => MiniPbx._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  final HttpServer _server;
  WebSocket? _socket;
  String get url => 'ws://127.0.0.1:${_server.port}/ws';

  late String _contact;

  // Разговор, как его видит АТС: она сама и телефон. Пока телефон не позвонил сам, звонит АТС.
  String _callId = 'call-1';
  String _pbxSide = '<sip:1001@$_domain>;tag=caller';
  String _phoneSide = '<sip:1003@$_domain>';
  int _cseq = 0;

  /// Кто ждёт окончательного ответа (номер запроса → ответ).
  final _waiting = <int, Completer<SipText>>{};

  /// Чем ответить на вызов телефона вместо обычного «200» с описанием: статусы и описания по порядку.
  List<(String, String)>? answers;

  /// Ответ на вызов без метки «tag» — такой разговор библиотека завести не может.
  bool answerWithoutTag = false;

  /// Дополнительные заголовки ответа на вызов.
  List<String> answerHeaders = const [];

  /// Что телефон прислал, по порядку (первые слова запросов).
  final received = <String>[];

  static const _domain = '127.0.0.1';
  static String _uri(String header) => RegExp('<([^>]+)>').firstMatch(header)!.group(1)!;

  void _receive(SipText message) {
    if (message.isResponse) {
      if (message.status >= 200) _waiting.remove(int.parse(message.header('cseq').split(' ').first))?.complete(message);
      return;
    }
    received.add(message.method);
    if (message.method == 'ACK') return;
    final contact = message.headers['contact']?.first;
    if (contact != null) _contact = _uri(contact);
    // Телефон звонит сам: берём трубку, дальше разговор идёт под его номером звонка.
    final call = message.method == 'INVITE';
    if (call) {
      _callId = message.header('call-id');
      _pbxSide = '${message.header('to')};tag=pbx';
      _phoneSide = message.header('from');
    }
    // На всё, что просит телефон (вход, вызов, выход, «положил трубку»), отвечаем согласием.
    for (final (status, body) in (call ? answers : null) ?? [('200 OK', call ? offerSdp() : '')]) {
      _send([
        'SIP/2.0 $status',
        for (final via in message.headers['via']!) 'Via: $via',
        'From: ${message.header('from')}',
        'To: ${message.header('to')}${call && answerWithoutTag ? '' : ';tag=pbx'}',
        'Call-ID: ${message.header('call-id')}',
        'CSeq: ${message.header('cseq')}',
        if (call) ...answerHeaders,
        if (message.method == 'REGISTER') 'Contact: $contact;expires=300',
        if (call) 'Contact: <sip:1001@$_domain;transport=ws>',
      ], body);
    }
  }

  void _send(List<String> head, [String body = '']) => _socket!.add(
    [
      ...head,
      if (body.isNotEmpty) 'Content-Type: application/sdp',
      'Content-Length: ${body.length}',
      '',
      body,
    ].join('\r\n'),
  );

  List<String> _request(String method, int cseq) => [
    '$method $_contact SIP/2.0',
    'Via: SIP/2.0/WS $_domain;branch=z9hG4bK$method$cseq',
    'Max-Forwards: 70',
    'From: $_pbxSide',
    'To: $_phoneSide',
    'Call-ID: $_callId',
    'CSeq: $cseq $method',
    'Contact: <sip:1001@$_domain;transport=ws>',
  ];

  /// Отправляет запрос и ждёт окончательного ответа телефона. null — за [patience] ответа не было.
  Future<SipText?> _ask(String method, String sdp, {Duration patience = const Duration(seconds: 3)}) async {
    final cseq = ++_cseq;
    final answer = (_waiting[cseq] = Completer<SipText>()).future;
    _send(_request(method, cseq), sdp);
    final got = await answer.then<SipText?>((a) => a).timeout(patience, onTimeout: () => null);
    if (got != null && method == 'INVITE') {
      _phoneSide = got.header('to');
      if (got.headers['contact'] != null) _contact = _uri(got.header('contact'));
      _send(_request('ACK', cseq));
      // Даём телефону принять подтверждение, прежде чем слать следующее.
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    return got;
  }

  /// Звонит телефону и ждёт, пока он ответит.
  Future<SipText?> invite(String sdp) => _ask('INVITE', sdp);

  /// Присылает ещё один новый вызов с номером и меткой звонящего того же разговора, потом отменяет его.
  void inviteTwin() {
    final cseq = ++_cseq;
    List<String> request(String method) => [
      for (final line in _request(method, cseq))
        if (line.startsWith('To: '))
          'To: <sip:1003@$_domain>'
        else if (line.startsWith('Via: '))
          'Via: SIP/2.0/WS $_domain;branch=z9hG4bKtwin$cseq'
        else
          line,
    ];
    _send(request('INVITE'), offerSdp());
    _send(request('CANCEL'));
  }

  /// Звонящий сбросил: отменяет последний [invite].
  void cancelInvite() =>
      _send(_request('CANCEL', _cseq).map((l) => l.replaceFirst('z9hG4bKCANCEL', 'z9hG4bKINVITE')).toList());

  /// Заново договаривается посреди разговора.
  Future<SipText?> reinvite(String sdp) => _ask('INVITE', sdp);
  Future<SipText?> update(String sdp) => _ask('UPDATE', sdp);

  Future<void> close() async {
    await _socket?.close();
    await _server.close(force: true);
  }
}

/// Телефон под настоящей библиотекой: камера есть, а доступ к ней даёт или не даёт человек.
class MiniWebRtc {
  /// Разрешён ли доступ к камере.
  bool cameraAllowed = false;

  /// Сколько раз камеру пробовали открыть.
  int cameraRequests = 0;

  /// Сколько потоков микрофона открыто и сколько соединений WebRTC живо; [micsOpened] — сколько раз микрофон открывали.
  int openMics = 0;
  int micsOpened = 0;
  int openConnections = 0;

  /// WebRTC не принимает описание, которое прислала АТС.
  bool rejectRemote = false;

  /// Отдаёт ли телефон микрофон.
  bool micAllowed = true;

  /// Сколько WebRTC создаёт соединение (на телефоне — не мгновенно).
  Duration connectionDelay = Duration.zero;

  /// Включён ли сейчас микрофон.
  bool micOn = true;

  /// Предложения АТС, которые дошли до WebRTC, как есть.
  final offers = <String>[];

  int _nextId = 0;
  final _live = <Object?>{};
  static const _methods = MethodChannel('FlutterWebRTC.Method');
  static const _events = MethodChannel('FlutterWebRTC.Event');
  static const _connection = MethodChannel('FlutterWebRTC/peerConnectionEventpc');

  static TestDefaultBinaryMessenger get _messenger => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  Map<String, Object?> _track(String kind) => {
    'id': '$kind-${++_nextId}',
    'label': kind,
    'kind': kind,
    'enabled': true,
    'settings': <String, Object?>{},
  };

  void install() {
    _messenger.setMockMethodCallHandler(_events, (_) async => null);
    _messenger.setMockMethodCallHandler(_connection, (_) async => null);
    _messenger.setMockMethodCallHandler(_methods, _handle);
  }

  void uninstall() {
    for (final channel in [_events, _connection, _methods]) {
      _messenger.setMockMethodCallHandler(channel, null);
    }
  }

  Future<Object?> _handle(MethodCall call) async {
    final arguments = call.arguments is Map ? call.arguments as Map : const <Object?, Object?>{};
    switch (call.method) {
      case 'createPeerConnection':
        await Future<void>.delayed(connectionDelay);
        openConnections++;
        _live.add('pc');
        return {'peerConnectionId': 'pc'};
      case 'peerConnectionDispose':
        if (_live.remove('pc')) openConnections--;
        return null;
      case 'streamDispose':
        if (_live.remove(arguments['streamId'])) openMics--;
        return null;
      case 'getSources':
        return {
          'sources': [
            {'deviceId': 'front', 'groupId': '', 'kind': 'videoinput', 'label': 'Front'},
          ],
        };
      case 'getUserMedia':
        final video = (arguments['constraints'] as Map)['video'];
        final camera = video != null && video != false;
        if (camera) {
          cameraRequests++;
          // Как flutter_webrtc на телефоне: отказ в камере — отказ на всю просьбу, вместе с микрофоном.
          if (!cameraAllowed) throw PlatformException(code: 'getUserMedia', message: 'Permission denied');
        }
        if (!micAllowed) throw PlatformException(code: 'getUserMedia', message: 'Permission denied');
        openMics++;
        micsOpened++;
        final id = 'stream-${++_nextId}';
        _live.add(id);
        return {
          'streamId': id,
          'audioTracks': [_track('audio')],
          'videoTracks': [if (camera) _track('video')],
        };
      case 'addTrack':
        return {
          'senderId': 'sender-${++_nextId}',
          'ownsTrack': true,
          'track': <String, Object?>{},
          'rtpParameters': {
            'transactionId': '',
            'rtcp': {'cname': '', 'reducedSize': false},
            'headerExtensions': <Object?>[],
            'encodings': <Object?>[],
            'codecs': <Object?>[],
          },
        };
      case 'setRemoteDescription':
        if (rejectRemote) throw PlatformException(code: 'setRemoteDescription', message: 'bad description');
        offers.add((arguments['description'] as Map)['sdp'] as String);
        return null;
      case 'getRemoteDescription':
        return {'type': 'offer', 'sdp': offers.last};
      case 'mediaStreamTrackSetEnable':
        if ('${arguments['trackId']}'.startsWith('audio')) micOn = arguments['enabled'] as bool;
        return null;
      case 'createOffer':
        return {'type': 'offer', 'sdp': offerSdp()};
      case 'createAnswer' || 'getLocalDescription':
        return {'type': 'answer', 'sdp': offerSdp()};
      case 'setLocalDescription':
        // Адреса для связи собраны — библиотека может отвечать.
        unawaited(
          _messenger.handlePlatformMessage(
            _connection.name,
            const StandardMethodCodec().encodeSuccessEnvelope({'event': 'iceGatheringState', 'state': 'complete'}),
            (_) {},
          ),
        );
        return null;
      default:
        return null;
    }
  }
}

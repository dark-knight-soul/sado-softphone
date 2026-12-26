// Подделки библиотеки звонков sip_ua для тестов движка: вместо настоящей АТС тест сам присылает события
// («звонок создан», «ответили», «занято») и смотрит, что движок попросил у библиотеки (ответить, удержать, перевести).
//
// Подделки повторяют те особенности sip_ua 1.1.0, на которые движок опирается:
//  - событие «удержан» приходит прямо во время вызова hold(), а у события «удержание снято» не заполнено, кто его снял;
//  - после hold() и unhold() сессия «занята», пока АТС не ответит на re-INVITE: повторное удержание или снятие
//    библиотека в это время отклоняет (возвращает false);
//  - завершение звонка (terminate) до ответа срабатывает сразу, а в соединённом разговоре «конец связи» уходит
//    сразу, но завершённой сессия становится чуть позже — и событие о конце приходит тогда же;
//  - остановка библиотеки (stop) сама завершает все идущие звонки;
//  - обрыв соединения: следом «регистрация снята» (если была) и через 2 с — попытка переподключиться (CONNECTING);
//    отказ во входе у зарегистрированного — следом «регистрация снята»;
//  - вызов, который библиотека начала по REFER от АТС, сообщает АТС свой ход в NOTIFY ([FakeReferNotifier]);
//  - микрофон и камера: что они выключены, помнит сессия (isMuted); если их включают на удержанном звонке, событие
//    «включено» не приходит вовсе, а к дорожкам своего потока отметки применяются (все сразу — и звук, и видео)
//    только при удержании (нашем и собеседника), снятии с него и нажатии «Микрофон»/«Камера» — но не тогда,
//    когда появляется сам поток;
//  - удержать, снять с удержания и перевести (REFER) можно только соединённый разговор; донабор до соединения —
//    ошибка прямо из вызова;
//  - повторное согласование с видеочастью: библиотека сама открывает камеру и дописывает её дорожку в наш поток;
//  - пропала сеть: до ответа звонок «отменён нами» с кодом 500 (408 — сервер не ответил), в разговоре — завершён
//    с причиной «Connection Error» («Request Timeout»);
//  - сокет оборван или переподключается: удержание и снятие с него «проходят», но re-INVITE не уходит, и библиотека
//    чуть позже завершает разговор с «Connection Error»; отказ на REFER приходит прямо во время refer(); новый вызов
//    не начинается (call() → false);
//  - обрыв сокета обрывает запросы, ждущие ответа, — раньше, чем придёт событие DISCONNECTED: исходящий вызов, на
//    который ещё не ответили, сразу «отменён нами» с кодом 500, разговор с неотвеченным re-INVITE чуть позже
//    завершается «Connection Error», REFER без ответа 202 получает отказ;
//  - перевод (REFER): сначала ответ 202 «принято», потом NOTIFY с итогом; NOTIFY после конца разговора библиотека
//    отвергает (481) — события нет;
//  - повторный ответ на звонок, на который уже ответили, — ошибка внутри библиотеки, которую не поймать.
// Имена полей и методов повторяют sip_ua, поэтому не в принятом в Dart стиле.
// ignore_for_file: non_constant_identifier_names
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:sip_ua/sip_ua.dart' as sip;
// Внутренние типы sip_ua: без них не подделать сессию звонка и ход перевода. Версия пакета закреплена.
// ignore: implementation_imports
import 'package:sip_ua/src/event_manager/event_manager.dart'
    show EventCallEnded, EventCallFailed, EventManager, EventStream;
// ignore: implementation_imports
import 'package:sip_ua/src/event_manager/events.dart' show ErrorCause, EventType;
// ignore: implementation_imports
import 'package:sip_ua/src/event_manager/internal_events.dart' show EventPeerConnection;
// ignore: implementation_imports
import 'package:sip_ua/src/event_manager/refer_events.dart';
// ignore: implementation_imports
import 'package:sip_ua/src/name_addr_header.dart' show NameAddrHeader;
// ignore: implementation_imports
import 'package:sip_ua/src/rtc_session.dart' show RTCSession;
// ignore: implementation_imports
import 'package:sip_ua/src/rtc_session/refer_subscriber.dart' show ReferSubscriber;
// ignore: implementation_imports
import 'package:sip_ua/src/socket_transport.dart' show SocketTransport;
// ignore: implementation_imports
import 'package:sip_ua/src/ua.dart' show UA;

/// Один вызов, который движок попросил начать у библиотеки.
class FakeDial {
  FakeDial(this.target, this.voiceOnly, this.mediaStream, this.customOptions);

  final String target;
  final bool voiceOnly;
  final rtc.MediaStream? mediaStream;
  final Map<String, dynamic>? customOptions;
}

/// Подделка [sip.SIPUAHelper]: запоминает, что у неё просили, и по команде теста присылает события.
class FakeHelper extends Fake implements sip.SIPUAHelper {
  final _listeners = <sip.SipUaHelperListener>{};

  /// С какими настройками запускали (последний запуск).
  sip.UaSettings? settings;
  int starts = 0;
  int stops = 0;

  /// Сколько раз просили повторить регистрацию.
  int registers = 0;

  /// Библиотека готова начать вызов. false — call() возвращает false, как без соединения с сервером; то же
  /// бывает само, пока сокет оборван ([transportUp]).
  bool online = true;

  /// Что бросить из call() — «библиотека упала».
  Object? callError;

  /// АТС отвечает на наши удержания и снятия с удержания сама, на следующем шаге очереди задач. false — молчит,
  /// пока тест не позовёт [FakeSession.answerReoffer] (до этого библиотека снова удерживать и снимать не даст).
  bool pbxAnswersReoffers = true;

  /// «Медленная АТС»: отвечает на re-INVITE не сразу, а через столько времени. null (по умолчанию) — сразу.
  Duration? reofferDelay;
  final _reofferAnswers = <Timer>{};

  /// Ответ АТС на re-INVITE — сразу или через [reofferDelay].
  void _answerLater(void Function() answer) {
    final delay = reofferDelay;
    if (delay == null) return scheduleMicrotask(answer);
    late final Timer timer;
    timer = Timer(delay, () {
      _reofferAnswers.remove(timer);
      answer();
    });
    _reofferAnswers.add(timer);
  }

  /// Библиотека отвечает на просьбу начать вызов не сразу, а когда тест позовёт [finishCall].
  bool slowCalls = false;
  final _starting = <Completer<void>>[];

  /// Библиотека ответила на самую давнюю из ожидающих просьб начать вызов (что именно — решают [online]
  /// и [callError] в этот момент).
  void finishCall() => _starting.removeAt(0).complete();

  /// Что бросить из start().
  Object? startError;

  /// Что бросить из subscribe().
  Object? subscribeError;

  /// Вызовы, которые просили начать.
  final dials = <FakeDial>[];

  /// Адреса, на статусы которых подписывались.
  final subscriptions = <String>[];

  /// Все звонки, созданные этой подделкой.
  final calls = <FakeCall>[];
  int _nextId = 0;

  @override
  void addSipUaHelperListener(sip.SipUaHelperListener listener) => _listeners.add(listener);

  @override
  void removeSipUaHelperListener(sip.SipUaHelperListener listener) => _listeners.remove(listener);

  @override
  Future<void> start(sip.UaSettings uaSettings) async {
    starts++;
    settings = uaSettings;
    final error = startError;
    if (error != null) throw error;
  }

  /// Как UA.stop() в sip_ua (ua.dart): при остановке библиотека сама завершает все идущие звонки, а соединение
  /// закрывает насовсем — переподключаться больше не будет (socket_transport.dart, disconnect(): `_close_requested`).
  @override
  void stop() {
    stops++;
    _reconnect?.cancel();
    _reconnect = null;
    for (final timer in _reofferAnswers) {
      timer.cancel();
    }
    _reofferAnswers.clear();
    if (stops > 1) return;
    for (final call in calls.toList()) {
      if (!call.session.isEnded()) call.session.terminate();
    }
  }

  @override
  void register() => registers++;

  @override
  Future<bool> call(
    String target, {
    bool voiceOnly = false,
    rtc.MediaStream? mediaStream,
    List<String>? headers,
    Map<String, dynamic>? customOptions,
  }) async {
    if (slowCalls) {
      final gate = Completer<void>();
      _starting.add(gate);
      await gate.future;
    }
    final error = callError;
    if (error != null) throw error;
    // Как helper.call() в sip_ua: без сокета (_ua.isConnected()) вызов не начинается.
    if (!online || !transportUp) return false;
    dials.add(FakeDial(target, voiceOnly, mediaStream, customOptions));
    return true;
  }

  @override
  Map<String, dynamic> buildCallOptions([bool voiceonly = false]) => <String, dynamic>{
    'voiceonly': voiceonly,
    'rtcAnswerConstraints': <String, dynamic>{
      'mandatory': <String, dynamic>{'OfferToReceiveAudio': true, 'OfferToReceiveVideo': !voiceonly},
    },
  };

  @override
  void subscribe(String target, String event, String contentType) {
    final error = subscribeError;
    if (error != null) throw error;
    subscriptions.add(target);
  }

  // ---- События «от АТС» ----

  /// Через сколько библиотека пробует переподключиться после обрыва: SocketTransport._reconnect() ждёт
  /// случайные 1–2 с первой попытки, но не меньше connection_recovery_min_interval (config.dart: 2 с).
  static const reconnectGap = Duration(seconds: 2);

  /// Состояние соединения с сервером, каким его в последний раз объявили.
  sip.TransportStateEnum _transport = sip.TransportStateEnum.NONE;
  Timer? _reconnect;

  /// Сокет на связи (в sip_ua — SocketTransport.isConnected()): пока тест не объявил обрыв, связь есть, а после
  /// обрыва — только когда он объявит CONNECTED. Без связи запросы не уходят ([FakeSession.hold], [FakeSession.refer]).
  bool get transportUp =>
      _transport != sip.TransportStateEnum.DISCONNECTED && _transport != sip.TransportStateEnum.CONNECTING;

  /// Как SIPUAHelper.connected (ua.dart, isConnected()): сокет на связи прямо сейчас. При обрыве это «нет» уже тогда,
  /// когда библиотека срывает звонки, — до события DISCONNECTED ([transport]).
  @override
  bool get connected => transportUp;

  /// Зарегистрированы ли мы (в sip_ua — Registrator._registered): от этого зависит, придёт ли «регистрация снята».
  bool _registered = false;

  /// Событие соединения с сервером. Обрыв (DISCONNECTED) — как в sip_ua:
  ///  - сначала ошибку получают запросы, ждущие ответа (ua.dart, onTransportDisconnect():
  ///    transaction.onTransportError()), — см. [FakeSession._transportLost];
  ///  - следом «регистрация снята», если регистрация была (там же: _registrator.onTransportClosed());
  ///  - через [reconnectGap] — попытка переподключиться (socket_transport.dart, _reconnect() → connect():
  ///    событие CONNECTING), если библиотеку не остановили и тест за это время сам не объявил другое состояние.
  ///    Соединится ли она, решает тест (CONNECTED или снова DISCONNECTED).
  void transport(sip.TransportStateEnum state) {
    _transport = state;
    _reconnect?.cancel();
    _reconnect = null;
    if (state == sip.TransportStateEnum.DISCONNECTED) {
      // Ответов на re-INVITE по оборванному сокету уже не будет.
      for (final timer in _reofferAnswers) {
        timer.cancel();
      }
      _reofferAnswers.clear();
      for (final call in calls.toList()) {
        call.session._transportLost();
      }
    }
    for (final l in _listeners.toList()) {
      l.transportStateChanged(sip.TransportState(state));
    }
    if (state != sip.TransportStateEnum.DISCONNECTED) return;
    if (_registered) registration(sip.RegistrationStateEnum.UNREGISTERED);
    if (starts == 0 || stops > 0) return;
    _reconnect = Timer(reconnectGap, () {
      _reconnect = null;
      if (_transport == sip.TransportStateEnum.DISCONNECTED && stops == 0) transport(sip.TransportStateEnum.CONNECTING);
    });
  }

  /// Итог регистрации; [code] — код отказа АТС. Отказ у зарегистрированного — как в sip_ua (registrator.dart,
  /// _registrationFailure()): следом сразу «регистрация снята».
  void registration(sip.RegistrationStateEnum state, {int? code}) {
    final cause = code == null ? null : ErrorCause(status_code: code);
    final wasRegistered = _registered;
    _registered = state == sip.RegistrationStateEnum.REGISTERED;
    for (final l in _listeners.toList()) {
      l.registrationStateChanged(sip.RegistrationState(state: state, cause: cause));
    }
    if (state == sip.RegistrationStateEnum.REGISTRATION_FAILED && wasRegistered) {
      registration(sip.RegistrationStateEnum.UNREGISTERED, code: code);
    }
  }

  void confirmRegistration() => registration(sip.RegistrationStateEnum.REGISTERED);

  void notify(sip.Notify ntf) {
    for (final l in _listeners.toList()) {
      l.onNewNotify(ntf);
    }
  }

  void reinvite(sip.ReInvite event) {
    for (final l in _listeners.toList()) {
      l.onNewReinvite(event);
    }
  }

  /// Событие звонка — так же, как его рассылает настоящая библиотека.
  void callEvent(
    FakeCall call,
    sip.CallStateEnum state, {
    sip.Originator? originator,
    ErrorCause? cause,
    Object? stream,
  }) {
    call.state = state;
    if (state == sip.CallStateEnum.ACCEPTED || state == sip.CallStateEnum.CONFIRMED) call.session.established = true;
    if (state == sip.CallStateEnum.FAILED || state == sip.CallStateEnum.ENDED) call.session.ended = true;
    call.session._over();
    // Вызов по REFER от АТС: библиотека пересылает ей ход вызова (rtc_session.dart, _receiveRefer(): обработчики
    // EventCallProgress, EventCallAccepted и EventFailedUnderScore; последний — раньше события FAILED, см. _failed()).
    final notifier = call.referNotifier;
    if (notifier != null) {
      switch (state) {
        case sip.CallStateEnum.PROGRESS:
          notifier.notify(180);
        case sip.CallStateEnum.ACCEPTED:
          notifier.notify(200);
        case sip.CallStateEnum.FAILED:
          notifier.notify(cause?.status_code);
        default:
          break;
      }
    }
    final event = sip.CallState(state, originator: originator, cause: cause, stream: stream as rtc.MediaStream?);
    for (final l in _listeners.toList()) {
      l.callStateChanged(call, event);
    }
  }

  /// Нам звонят: библиотека создала входящий звонок.
  FakeCall incoming(String number, {String? name, bool video = false}) {
    final call = FakeCall(this, 'in-${++_nextId}', sip.Direction.incoming, number, name: name, offersVideo: video);
    calls.add(call);
    callEvent(call, sip.CallStateEnum.CALL_INITIATION);
    return call;
  }

  /// Нам звонят, а номер звонка (id) тот же, что у идущего [call].
  FakeCall incomingTwin(FakeCall call) {
    final twin = FakeCall(this, call.id, sip.Direction.incoming, call.number);
    calls.add(twin);
    callEvent(twin, sip.CallStateEnum.CALL_INITIATION);
    return twin;
  }

  /// Библиотека создала исходящий вызов по просьбе [dial] (по умолчанию — по последней).
  /// Свои данные вызова (customOptions['data']) попадают в сессию, как в настоящей sip_ua.
  ///
  /// Поток с камерой, с которым просили позвонить, библиотека берёт себе сразу после объявления о вызове
  /// (rtc_session.dart, connect(): _newRTCSession(), потом _sendInitialRequest(): `_localMediaStream = stream`).
  /// Событие о нём приходит через 0,1 с — его тест присылает сам ([localStream]).
  FakeCall outgoing({FakeDial? dial}) {
    final from = dial ?? dials.last;
    final call = FakeCall(this, 'out-${++_nextId}', sip.Direction.outgoing, from.target);
    final data = from.customOptions?['data'];
    if (data is Map<String, dynamic>) call.session.data = data;
    calls.add(call);
    callEvent(call, sip.CallStateEnum.CALL_INITIATION);
    final camera = from.mediaStream;
    if (camera is FakeMediaStream && !call.session.ended) call.session.localStream = camera;
    return call;
  }

  /// Исходящий вызов, который библиотека создала сама, без просьбы движка: АТС прислала нам REFER, а sip_ua
  /// на него всегда соглашается (sip_ua_helper.dart, обработчик EventCallRefer). Ход вызова библиотека
  /// сообщает АТС в NOTIFY — их видно в [FakeCall.referNotifier].
  FakeCall outgoingUnasked(String number) {
    final call = FakeCall(this, 'out-${++_nextId}', sip.Direction.outgoing, number)
      ..referNotifier = FakeReferNotifier();
    calls.add(call);
    callEvent(call, sip.CallStateEnum.CALL_INITIATION);
    return call;
  }

  /// Библиотека открыла микрофон звонка: у сессии появился наш поток, а движку приходит событие о нём.
  /// Как в sip_ua, отметку «микрофон выключен» библиотека к новому потоку сама не применяет
  /// (rtc_session.dart: после `_localMediaStream = stream` нет вызова _setLocalMediaStatus()).
  FakeMediaStream localStream(FakeCall call, [FakeMediaStream? stream]) {
    final mic = stream ?? FakeMediaStream('mic-${call.id}', video: false);
    call.session.localStream = mic;
    callEvent(call, sip.CallStateEnum.STREAM, originator: sip.Originator.local, stream: mic);
    return mic;
  }

  /// Собеседник ответил (или мы ответили, и АТС подтвердила) — разговор соединён.
  void confirm(FakeCall call) {
    callEvent(call, sip.CallStateEnum.ACCEPTED);
    callEvent(call, sip.CallStateEnum.CONFIRMED);
  }

  /// Звонок сорвался: [cause] и [code] — как их называет sip_ua («Busy», 486 и т. п.).
  void fail(FakeCall call, {String? cause, int? code, sip.Originator originator = sip.Originator.remote}) => callEvent(
    call,
    sip.CallStateEnum.FAILED,
    originator: originator,
    cause: ErrorCause(cause: cause, status_code: code),
  );

  /// Разговор закончился. По умолчанию — обычный «конец связи» от собеседника: так библиотека называет и его BYE,
  /// и своё завершение без особой причины (rtc_session.dart, _receiveRequest(): BYE; terminate()) — «Terminated».
  /// [cause] и [code] — причина, с которой библиотека оборвала разговор сама («RTP Timeout», «WebRTC Error»…).
  void end(
    FakeCall call, {
    sip.Originator originator = sip.Originator.remote,
    String cause = 'Terminated',
    int code = 200,
  }) => callEvent(
    call,
    sip.CallStateEnum.ENDED,
    originator: originator,
    cause: ErrorCause(cause: cause, status_code: code),
  );

  /// Пропала сеть, пока по звонку шёл запрос к АТС (или сервер на него не ответил — [timeout]). Как в sip_ua:
  /// при обрыве соединения библиотека сообщает об ошибке каждому запросу, ждущему ответа (ua.dart,
  /// onTransportDisconnect()), а сессия звонка в ответ завершает себя сама (rtc_session.dart, onTransportError():
  /// terminate() с кодом 500; onRequestTimeout(): с кодом 408). Что из этого выходит, зависит от стадии звонка:
  ///  - исходящий до ответа — «отменён нами» (Canceled) с этим кодом: так terminate() называет любое завершение
  ///    до ответа;
  ///  - соединённый разговор — завершён «нами» с причиной «Connection Error» («Request Timeout»);
  ///  - входящий, на который мы ответили, а ответ не ушёл, — сорвался «от системы» с «Connection Error»
  ///    (rtc_session.dart, answer(): request.reply(200, …) не отправился).
  void lostNetwork(FakeCall call, {bool timeout = false}) {
    final session = call.session;
    if (session.ended) return;
    final code = timeout ? 408 : 500;
    final reason = timeout ? 'Request Timeout' : 'Connection Error';
    if (session.established) {
      callEvent(
        call,
        sip.CallStateEnum.ENDED,
        originator: sip.Originator.local,
        cause: ErrorCause(cause: reason, status_code: code, reason_phrase: reason),
      );
    } else if (call.direction == sip.Direction.outgoing) {
      callEvent(
        call,
        sip.CallStateEnum.FAILED,
        originator: sip.Originator.local,
        cause: ErrorCause(cause: 'Canceled', status_code: code, reason_phrase: 'SIP ;cause=$code ;text="$reason"'),
      );
    } else {
      callEvent(
        call,
        sip.CallStateEnum.FAILED,
        originator: sip.Originator.system,
        cause: ErrorCause(cause: 'Connection Error', status_code: 500, reason_phrase: 'Transport Error'),
      );
    }
  }
}

/// Подделка звонка sip_ua: запоминает, что с ним делали.
class FakeCall extends Fake implements sip.Call {
  FakeCall(this._helper, this.id, this.direction, this.number, {this.name, this.offersVideo = false}) {
    session = FakeSession(this);
  }

  final FakeHelper _helper;

  @override
  final String? id;

  @override
  final sip.Direction? direction;

  final String number;
  final String? name;
  final bool offersVideo;

  @override
  late final FakeSession session;

  @override
  sip.CallStateEnum state = sip.CallStateEnum.CALL_INITIATION;

  @override
  bool voiceOnly = true;

  @override
  rtc.RTCPeerConnection? peerConnection;

  /// Что делали со звонком, по порядку: «answer», «hangup:603», «hold», «dtmf:5» и т. п.
  final log = <String>[];

  /// С чем отвечали на звонок: параметры и свой поток камеры.
  final answers = <(Map<String, dynamic>, rtc.MediaStream?)>[];

  /// С какими параметрами слали донабор.
  final dtmf = <(String, Map<String, dynamic>?)>[];

  /// Что библиотека сообщает АТС о вызове, который начала по её REFER ([FakeHelper.outgoingUnasked]);
  /// null — вызов обычный.
  FakeReferNotifier? referNotifier;

  @override
  String? get remote_identity => number;

  @override
  String? get remote_display_name => name ?? '';

  @override
  bool get remote_has_video => offersVideo;

  /// Как Call.answer() в sip_ua: вся работа — в RTCSession.answer(), а та асинхронная и на звонок, который уже
  /// не ждёт ответа, бросает InvalidStateError (rtc_session.dart, answer(): «Check Session status»). Поймать
  /// такую ошибку снаружи нельзя — она всплывает сама по себе, и тест падает.
  ///
  /// Поток с камерой, с которым отвечаем, библиотека берёт себе (там же: `_localMediaStream = stream`).
  @override
  void answer(Map<String, dynamic> options, {rtc.MediaStream? mediaStream}) async {
    if (direction != sip.Direction.incoming) throw StateError('answer() на исходящем звонке');
    if (session.answered || session.ended) throw StateError('answer() на звонке, который уже не ждёт ответа');
    session.answered = true;
    if (mediaStream is FakeMediaStream) session.localStream = mediaStream;
    log.add('answer');
    answers.add((options, mediaStream));
  }

  /// Как Call.hangup() в sip_ua. Движок её не зовёт (см. endCall в sip_call_ops.dart): подделка оставлена,
  /// чтобы тест заметил, если начнёт.
  @override
  void hangup([Map<String, dynamic>? options]) {
    log.add('hangup${_code(options)}');
    if (state == sip.CallStateEnum.ENDED) return;
    session.terminate(options);
  }

  /// Как Call.refer() в sip_ua: падает, если сессия не готова к переводу, а после удачного перевода сама кладёт
  /// трубку. Движок её не зовёт (см. SipTransfer.blind): подделка оставлена, чтобы тест заметил, если начнёт.
  @override
  void refer(String target) {
    final subscriber = session.refer(target)!;
    subscriber.on(EventReferAccepted(), (EventReferAccepted _) => session.terminate());
  }

  @override
  void hold() => session.hold();

  @override
  void unhold() => session.unhold();

  @override
  void mute([bool audio = true, bool video = true]) {
    log.add('mute');
    session.mute(audio, video);
  }

  @override
  void unmute([bool audio = true, bool video = true]) {
    log.add('unmute');
    session.unmute(audio, video);
  }

  /// Как RTCSession.sendDTMF(): пока разговор не соединён (или уже завершён), бросает ошибку прямо из вызова
  /// (rtc_session.dart: «Check Session Status» — InvalidStateError).
  @override
  void sendDTMF(String tones, [Map<String, dynamic>? options]) {
    if (!session.established || session.ended) throw StateError('sendDTMF() вне разговора');
    log.add('dtmf:$tones');
    dtmf.add((tones, options));
  }

  static String _code(Map<String, dynamic>? options) {
    final code = options?['status_code'];
    return code == null ? '' : ':$code';
  }
}

class _FakeUa extends Fake implements UA {
  @override
  SocketTransport? get socketTransport => null;

  @override
  void destroyRTCSession(RTCSession session) {}
}

/// Подделка сессии звонка (RTCSession): удержание, завершение, перевод.
class FakeSession extends Fake implements RTCSession {
  FakeSession(this._call);

  final FakeCall _call;

  /// Приём запросов АТС внутри звонка. Движок ставит сюда свою проверку (keepCameraOurs); что из этого выходит
  /// с настоящей библиотекой, проверяет sip_reoffer_test.dart.
  @override
  dynamic Function(sip.IncomingRequest) receiveRequest = (_) {};

  /// Сессия завершена.
  bool ended = false;

  final _onStream = <void Function(EventStream)>[];
  final _onOver = <void Function()>[];

  /// Движок слушает у самой сессии наш поток и конец звонка (SipMedia).
  @override
  void on<T extends EventType>(T eventType, void Function(T event) listener) {
    if (eventType is EventStream) {
      _onStream.add((event) => listener(event as T));
    } else if (eventType is EventCallFailed || eventType is EventCallEnded) {
      final over = eventType is EventCallFailed ? sip.CallStateEnum.FAILED : sip.CallStateEnum.ENDED;
      _onOver.add(() {
        if (_call.state == over) listener(eventType);
      });
    } else if (eventType is EventPeerConnection) {
      // У подделки соединение есть с самого начала. Как закрывается созданное поздно, проверяет sip_broken_answer_test.dart.
    } else {
      throw UnimplementedError('подделка не знает события $T');
    }
  }

  /// Библиотека сообщила о конце звонка ([FakeHelper.callEvent]).
  void _over() {
    for (final listener in [..._onOver]) {
      listener();
    }
  }

  /// Сырых сообщений АТС у подделки нет: с ними движок проверяют на настоящей библиотеке (sip_broken_answer_test.dart).
  @override
  UA get ua => _FakeUa();

  /// Телефон отдал библиотеке поток. Как в sip_ua, событие приходит сразу, до проверки «не закончился ли звонок».
  void streamOpened(rtc.MediaStream stream, {sip.Originator originator = sip.Originator.local}) {
    for (final listener in [..._onStream]) {
      listener(EventStream(originator: originator, stream: stream));
    }
  }

  /// Разговор соединён (на звонок ответили): с этого момента завершение — это «конец связи» (BYE).
  bool established = false;

  /// На звонок уже ответили: повторный ответ — ошибка (см. [FakeCall.answer]).
  bool answered = false;

  /// Библиотека согласна удержать / снять с удержания. false — отказ по причине, которую тест не расписывает;
  /// отказ «АТС ещё не ответила на прошлое удержание» подделка делает сама ([reofferPending]).
  bool holdOk = true;
  bool unholdOk = true;

  /// Звонок удержан нами (в sip_ua — _localHold): наш звук собеседнику не идёт.
  bool get localHold => _localHold;
  bool _localHold = false;

  /// Наш re-INVITE (удержание или снятие с него) ушёл, а ответа АТС ещё нет. Как в sip_ua (rtc_session.dart,
  /// _isReadyToReOffer(): `_rtcReady` и `_dialog.uac_pending_reply`): пока так, hold() и unhold() возвращают false,
  /// ничего не бросая. Обычно АТС отвечает сама на следующем шаге очереди задач (или через
  /// [FakeHelper.reofferDelay]); если [FakeHelper.pbxAnswersReoffers] = false — когда тест позовёт [answerReoffer].
  bool reofferPending = false;

  /// АТС ответила на наш re-INVITE: можно снова удерживать и снимать с удержания.
  void answerReoffer() => reofferPending = false;

  /// Сокет оборвался ([FakeHelper.transport]). Как в sip_ua: неотвеченный re-INVITE получает ошибку связи, и сессия
  /// завершает разговор (rtc_session.dart, onTransportError() → terminate(); конец приходит чуть позже), а REFER
  /// без ответа 202 — отказ (refer_subscriber.dart: EventOnTransportError → _requestFailed). Исходящий вызов без
  /// ответа срывается сразу: «Canceled», 500 (там же, terminate() до ответа). В sip_ua так бывает, если INVITE уже
  /// ушёл; если ещё нет — тот же итог чуть позже, при попытке его отправить. Подделка не различает.
  void _transportLost() {
    for (final subscriber in _refersWaiting.toList()) {
      _refersWaiting.remove(subscriber);
      subscriber.emit(EventReferRequestFailed());
    }
    if (!ended && !established && _call.direction == sip.Direction.outgoing) {
      _call._helper.lostNetwork(_call);
      return;
    }
    if (!reofferPending) return;
    reofferPending = false;
    scheduleMicrotask(() => _call._helper.lostNetwork(_call));
  }

  void _sendReoffer() {
    final helper = _call._helper;
    if (!helper.transportUp) {
      // Как _sendReinvite() в sip_ua: после подготовки описания (не сразу) запрос не уходит, и сессия завершает
      // весь разговор (onTransportError() → terminate() с «Connection Error»).
      scheduleMicrotask(() => helper.lostNetwork(_call));
      return;
    }
    reofferPending = true;
    if (helper.pbxAnswersReoffers) helper._answerLater(answerReoffer);
  }

  /// Собеседник поставил нас на удержание (в sip_ua — поле _remoteHold).
  bool _remoteHold = false;

  /// Микрофон и камера выключены нами (в sip_ua — поля _audioMuted и _videoMuted).
  bool audioMuted = false;
  bool videoMuted = false;

  /// Наш поток (в sip_ua — _localMediaStream): микрофон, который открыла библиотека, или наш поток с камерой,
  /// который ей отдали. null — потока у библиотеки ещё нет. Появляется через [FakeHelper.localStream],
  /// а в видеозвонке — сразу, как только библиотека его получила ([FakeHelper.outgoing], [FakeCall.answer]).
  FakeMediaStream? localStream;

  @override
  Map<String, dynamic> isMuted() => <String, dynamic>{'audio': audioMuted, 'video': videoMuted};

  /// Как RTCSession.mute(): событие приходит, только если что-то изменилось (и на удержанном звонке тоже).
  @override
  void mute([bool audio = true, bool video = true]) {
    var changed = false;
    if (!audioMuted && audio) {
      audioMuted = true;
      changed = true;
    }
    if (!videoMuted && video) {
      videoMuted = true;
      changed = true;
    }
    if (!changed) return;
    _applyMedia();
    _call._helper.callEvent(_call, sip.CallStateEnum.MUTED);
  }

  /// Как RTCSession.unmute() (rtc_session.dart): на удержанном звонке отметка снимается молча — ни дорожку
  /// не трогают, ни события не шлют; микрофон и камера включатся сами при снятии с удержания.
  @override
  void unmute([bool audio = true, bool video = true]) {
    var changed = false;
    if (audioMuted && audio) {
      audioMuted = false;
      if (!_localHold) changed = true;
    }
    if (videoMuted && video) {
      videoMuted = false;
      if (!_localHold) changed = true;
    }
    if (!changed) return;
    _applyMedia();
    _call._helper.callEvent(_call, sip.CallStateEnum.UNMUTED);
  }

  /// Как _setLocalMediaStatus() в sip_ua: ко ВСЕМ дорожкам нашего потока — и звука, и видео — заново применяются
  /// отметки библиотеки. Звук включён, только если звонок ни у кого не на удержании и микрофон не выключен; видео —
  /// так же, но по отметке камеры. Дорожку, которую выключили мимо библиотеки, она при этом включает обратно.
  /// Потока ещё нет — выключать нечего (библиотека лишь пишет предупреждение).
  void _applyMedia() {
    final stream = localStream;
    if (stream == null) return;
    final hold = _localHold || _remoteHold;
    for (final track in stream.getAudioTracks()) {
      track.enabled = !(hold || audioMuted);
    }
    for (final track in stream.getVideoTracks()) {
      track.enabled = !(hold || videoMuted);
    }
  }

  /// Собеседник поставил нас на удержание ([on]) или снял с него — так библиотека разбирает его повторное
  /// согласование (rtc_session.dart, _processInDialogSdpOffer(): _onhold/_onunhold от собеседника). Событие
  /// приходит, только если что-то изменилось; у «удержание снято», как всегда в sip_ua 1.1.0, не сказано, кто снял.
  void remoteHold(bool on) {
    if (_remoteHold == on) return;
    _remoteHold = on;
    _applyMedia();
    _call._helper.callEvent(
      _call,
      on ? sip.CallStateEnum.HOLD : sip.CallStateEnum.UNHOLD,
      originator: on ? sip.Originator.remote : null,
    );
  }

  /// refer() возвращает null и у соединённого разговора — библиотека считает, что переводить нельзя.
  bool referUnavailable = false;

  /// refer() падает — адрес не разобрался.
  bool referThrows = false;

  /// Переводы, о которых просили: куда и с какими параметрами.
  final refers = <(String, Map<String, dynamic>?)>[];

  /// Ход последнего перевода: через него тест присылает ответ АТС.
  ReferSubscriber? lastRefer;

  /// REFER, на которые АТС ещё не ответила ни 202, ни отказом: их обрывает обрыв сокета ([_transportLost]).
  final _refersWaiting = <ReferSubscriber>{};

  /// Метки разговора — из них собирается заголовок Replaces.
  String? callId = 'call-id';
  String? fromTag = 'from-tag';
  String? toTag = 'to-tag';

  @override
  Map<String, dynamic>? data = <String, dynamic>{};

  @override
  bool isEnded() => ended;

  /// Как RTCSession.terminate() в sip_ua (rtc_session.dart). Функция там асинхронная, поэтому её ошибку
  /// («сессия уже завершена») не поймать try/catch — она всплывает сама по себе, и тест падает.
  @override
  void terminate([Map<String, dynamic>? options]) async {
    if (ended) throw StateError('terminate() на завершённой сессии');
    _call.log.add('terminate${FakeCall._code(options)}');
    final helper = _call._helper;
    final code = options?['status_code'] as int?;
    if (!established) {
      // До ответа: исходящий отменяется, входящий отклоняется — сразу, с событием «сорвался» от нашего имени.
      // Код без просьбы — как в библиотеке: у отмены 100, у отказа 480.
      ended = true;
      final incoming = _call.direction == sip.Direction.incoming;
      helper.callEvent(
        _call,
        sip.CallStateEnum.FAILED,
        originator: sip.Originator.local,
        cause: ErrorCause(cause: incoming ? 'Rejected' : 'Canceled', status_code: code ?? (incoming ? 480 : 100)),
      );
      return;
    }
    // Соединённый разговор: «конец связи» уже ушёл на АТС, но завершённой сессия станет только после паузы
    // (в библиотеке — `await _logCallStat()`). Повторный вызов до этого момента отправит второй BYE.
    // Причина без просьбы — «Terminated», как у любого обычного конца разговора.
    await null;
    final first = !ended;
    ended = true;
    if (first) {
      helper.callEvent(
        _call,
        sip.CallStateEnum.ENDED,
        originator: sip.Originator.local,
        cause: ErrorCause(cause: options?['cause'] as String? ?? 'Terminated', status_code: code ?? 200),
      );
    }
  }

  /// Как RTCSession.hold(): удержать можно только соединённый разговор (rtc_session.dart: состояние waitingForAck
  /// или confirmed), ещё не удержанный, и только когда не идёт другой обмен с АТС ([reofferPending], [holdOk]).
  @override
  bool hold([Map<String, dynamic>? options, void Function(sip.IncomingMessage?)? done]) {
    if (!holdOk || reofferPending || _localHold || ended || !established) return false;
    _localHold = true;
    _applyMedia();
    _call.log.add('hold');
    _call._helper.callEvent(_call, sip.CallStateEnum.HOLD, originator: sip.Originator.local);
    _sendReoffer();
    return true;
  }

  /// Как RTCSession.unhold(): те же условия, что у [hold], но звонок должен быть удержан нами.
  @override
  bool unhold([Map<String, dynamic>? options, void Function(sip.IncomingMessage?)? done]) {
    if (!unholdOk || reofferPending || !_localHold || ended || !established) return false;
    _localHold = false;
    _applyMedia();
    _call.log.add('unhold');
    // Как в sip_ua 1.1.0: кто снял удержание, в событии не сказано.
    _call._helper.callEvent(_call, sip.CallStateEnum.UNHOLD);
    _sendReoffer();
    return true;
  }

  /// Как RTCSession.refer(): вне соединённого разговора (rtc_session.dart: состояние не waitingForAck и не
  /// confirmed) возвращает null — так же, как [hold] и [unhold] рядом; адрес проверяется только после этого.
  /// Обработчики из options['eventHandlers'] подписываются до отправки (refer_subscriber.dart, sendRefer()),
  /// а без связи отказ приходит прямо отсюда (non_invite_client.dart, send() → onTransportError()).
  @override
  ReferSubscriber? refer(dynamic target, [Map<String, dynamic>? options]) {
    if (ended || !established || referUnavailable) return null;
    if (referThrows) throw ArgumentError('Invalid target: $target');
    _call.log.add('refer:$target');
    refers.add(('$target', options));
    final subscriber = lastRefer = ReferSubscriber(this);
    final handlers = options?['eventHandlers'];
    if (handlers is EventManager) subscriber.addAllEventHandlers(handlers);
    if (_call._helper.transportUp) {
      _refersWaiting.add(subscriber);
    } else {
      subscriber.emit(EventReferRequestFailed());
    }
    return subscriber;
  }

  /// АТС взялась за перевод (ответ 202 на REFER); итог придёт позже — NOTIFY ([referAccepted], [referFailed]).
  /// Если после 202 АТС сама закрыла нашу ветку, перевод состоялся; отказ приходит как 202 и NOTIFY с ошибкой, без BYE.
  /// Сама подделка BYE после 202 не шлёт — тест присылает его сам ([FakeHelper.end]).
  void referRequestAccepted() {
    final subscriber = lastRefer!;
    if (_refersWaiting.remove(subscriber)) subscriber.emit(EventReferRequestSucceeded());
  }

  /// АТС сообщила, что перевод удался (NOTIFY с 200). Ответ 202 на REFER, если его ещё не было, приходит раньше.
  void referAccepted() => _notifyRefer(EventReferAccepted());

  /// АТС сообщила, что новая сторона не ответила или отказала (NOTIFY с 4xx–6xx); 202 — тоже раньше.
  void referFailed() => _notifyRefer(EventReferFailed());

  /// NOTIFY о ходе перевода. После конца разговора библиотека отвечает на него 481 и событий не шлёт: подписки
  /// на ход перевода она забыла (rtc_session.dart, _close(): _referSubscribers.clear()).
  void _notifyRefer(EventType event) {
    if (ended) return;
    referRequestAccepted();
    lastRefer!.emit(event);
  }

  /// АТС отказала в самом переводе (ответ на REFER — 403, 501 и т. п.).
  void referRejected() {
    final subscriber = lastRefer!;
    _refersWaiting.remove(subscriber);
    subscriber.emit(EventReferRequestFailed());
  }

  @override
  NameAddrHeader? get remote_identity => NameAddrHeader(sip.URI('sip', _call.number, 'pbx.test'), _call.name);

  @override
  dynamic get request => _FakeRequest(callId);

  @override
  String? get from_tag => fromTag;

  @override
  String? get to_tag => toTag;

  @override
  sip.Direction? get direction => _call.direction;
}

class _FakeRequest {
  _FakeRequest(this.call_id);

  final String? call_id;
}

/// Как ReferNotifier в sip_ua (rtc_session/refer_notifier.dart): что библиотека сообщает АТС о вызове, который
/// начала по её REFER. Первое уведомление (100) уходит сразу при создании, дальше — ход вызова. Окончательным
/// для АТС считается только код от 200: подписка тогда «terminated», иначе «active» — и АТС ждёт дальше.
class FakeReferNotifier {
  FakeReferNotifier() {
    notify(100);
  }

  /// Коды из отправленных NOTIFY (строка «SIP/2.0 <код> …» в теле), по порядку.
  final codes = <int?>[];

  void notify(int? code) => codes.add(code);

  /// АТС получила окончательный итог: последний NOTIFY — с кодом от 200 (Subscription-State: terminated).
  bool get finished => (codes.last ?? 0) >= 200;
}

/// Подделка дорожки звука или видео.
class FakeTrack extends Fake implements rtc.MediaStreamTrack {
  FakeTrack(this.kind, [this.id = 'track']);

  @override
  final String? kind;

  @override
  final String? id;

  @override
  bool enabled = true;

  bool stopped = false;

  @override
  Future<void> stop() async => stopped = true;
}

/// Подделка потока с микрофона и камеры. Дорожки можно добавлять и убирать; как в flutter_webrtc
/// (MediaStreamNative), список дорожек меняется сразу, а не когда завершится обращение к телефону.
class FakeMediaStream extends Fake implements rtc.MediaStream {
  FakeMediaStream(this.id, {bool video = true})
    : audio = FakeTrack('audio', '$id-a'),
      camera = video ? FakeTrack('video', '$id-v') : null {
    _tracks.addAll([audio, ?camera]);
  }

  @override
  final String id;

  @override
  String get ownerTag => 'local';

  /// Дорожки, с которыми поток открылся.
  final FakeTrack audio;
  final FakeTrack? camera;
  bool disposed = false;

  final _tracks = <rtc.MediaStreamTrack>[];

  @override
  List<rtc.MediaStreamTrack> getTracks() => [..._tracks];

  @override
  List<rtc.MediaStreamTrack> getAudioTracks() => [
    for (final t in _tracks)
      if (t.kind == 'audio') t,
  ];

  @override
  List<rtc.MediaStreamTrack> getVideoTracks() => [
    for (final t in _tracks)
      if (t.kind == 'video') t,
  ];

  @override
  Future<void> addTrack(rtc.MediaStreamTrack track, {bool addToNative = true}) async => _tracks.add(track);

  @override
  Future<void> removeTrack(rtc.MediaStreamTrack track, {bool removeFromNative = true}) async => _tracks.remove(track);

  @override
  Future<void> dispose() async => disposed = true;
}

/// Подделка камеры телефона: выдаёт потоки и помнит их.
class FakeCamera {
  /// Потоки, которые открывали, по порядку.
  final opened = <FakeMediaStream>[];

  /// Камеры нет или к ней не дали доступ.
  bool denied = false;

  /// Камера открывается не сразу: каждое открытие ждёт, пока тест не позовёт [finishOpening].
  bool slow = false;
  final _waiting = <Completer<void>>[];

  Future<rtc.MediaStream> open(Map<String, dynamic> constraints) async {
    if (slow) {
      final gate = Completer<void>();
      _waiting.add(gate);
      await gate.future;
    }
    if (denied) throw StateError('нет доступа к камере');
    final stream = FakeMediaStream('cam-${opened.length + 1}');
    opened.add(stream);
    return stream;
  }

  /// Одно из ожидающих открытий завершается: по умолчанию самое давнее, [index] — другое по счёту
  /// (чтобы открытия завершались не по порядку).
  void finishOpening([int index = 0]) => _waiting.removeAt(index).complete();
}

/// Подделка соединения WebRTC — ровно то, что движок спрашивает у него про видео.
class FakePeerConnection extends Fake implements rtc.RTCPeerConnection {
  FakePeerConnection({this.remoteSdp = ''});

  /// Описание звонка, которое «прислала» другая сторона.
  String remoteSdp;

  /// Прочитать описание не удаётся.
  bool remoteThrows = false;

  /// Потоки соединения: наши и собеседника (null — «пустой» поток, такие библиотека тоже отдаёт).
  List<rtc.MediaStream?> local = [];
  List<rtc.MediaStream?> remote = [];

  /// Спросить потоки не удаётся.
  bool streamsThrow = false;

  @override
  List<rtc.MediaStream?> getLocalStreams() => streamsThrow ? throw StateError('соединение закрыто') : local;

  @override
  List<rtc.MediaStream?> getRemoteStreams() => remote;

  @override
  Future<rtc.RTCSessionDescription?> getRemoteDescription() async {
    if (remoteThrows) throw StateError('описание недоступно');
    return rtc.RTCSessionDescription(remoteSdp, 'answer');
  }
}

/// Описание звонка, в котором другая сторона видео приняла.
const sdpWithVideo = 'v=0\r\nm=audio 4000 RTP/AVP 0\r\na=sendrecv\r\nm=video 4002 RTP/AVP 96\r\na=sendrecv\r\n';

/// Описание звонка, в котором другая сторона от видео отказалась (порт 0).
const sdpWithoutVideo = 'v=0\r\nm=audio 4000 RTP/AVP 0\r\na=sendrecv\r\nm=video 0 RTP/AVP 96\r\n';

/// Описание звонка, в котором видео поставлено на удержание: порт настоящий, направление — «никуда».
const sdpVideoOnHold = 'v=0\r\nm=audio 4000 RTP/AVP 0\r\na=sendonly\r\nm=video 4002 RTP/AVP 96\r\na=inactive\r\n';

/// Тело уведомления о статусе номера (PIDF): на связи ли он и занят ли разговором.
String pidf({required bool open, bool busy = false}) =>
    '<?xml version="1.0"?><presence xmlns="urn:ietf:params:xml:ns:pidf"><tuple id="t">'
    '<status><basic>${open ? 'open' : 'closed'}</basic></status></tuple>'
    '${busy ? '<note>On the phone</note>' : ''}</presence>';

/// Уведомление АТС (NOTIFY) о номере [number]. [event] — о чём оно (статусы — «presence»),
/// [state] — состояние подписки («active», «terminated;reason=…»), [callId] — метка подписки (Call-ID её диалога:
/// у каждой подписки своя).
sip.Notify notifyAbout(
  String? number, {
  String event = 'presence',
  String state = 'active',
  String? body,
  String? callId,
}) {
  final request = sip.IncomingRequest(null)
    ..addHeader('Event', event)
    ..addHeader('Subscription-State', state)
    ..body = body
    ..call_id = callId;
  if (number != null) request.from = NameAddrHeader(sip.URI('sip', number, 'pbx.test'), null);
  return sip.Notify(request: request);
}

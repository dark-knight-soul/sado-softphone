import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:logger/logger.dart';
import 'package:sip_ua/sip_ua.dart' as sip;

import '../../core/diagnostics/diagnostics_log.dart';
import '../../core/models/account.dart';
import '../../core/models/push_info.dart';
import '../../core/utils/quiet_console.dart';
import '../call_engine.dart';
import '../models/link_status.dart';

/// Подключение к АТС: вход по номеру и паролю, регистрация и её повторы, уход со связи.
///
/// Итог пишет в [status]. Всё, что касается звонков и статусов номеров, отдаёт наружу
/// как есть — через [onCallState], [onNotify] и [onReinvite].
///
/// Саму библиотеку звонков (sip_ua) наружу не отдаёт: остальным частям движка от неё нужны только три вещи —
/// начать вызов ([call]), собрать параметры ответа ([callOptions]) и подписаться на статус номера
/// ([subscribePresence]).
class SipConnection {
  SipConnection({
    required this.status,
    required this.onCallState,
    required this.onLateCall,
    required this.onNotify,
    required this.onReinvite,
    required this.onLinkUp,
    required this.onLinkDown,
    required this.onStopped,
    required this.hasCalls,
    sip.SIPUAHelper Function()? newHelper,
  }) : _newHelper = newHelper ?? _defaultHelper {
    _link = _Link(this, _newHelper());
  }

  /// Создаёт экземпляр sip_ua для очередного подключения. Тесты подставляют сюда подделку,
  /// чтобы самим присылать события АТС; в приложении это всегда [_defaultHelper].
  final sip.SIPUAHelper Function() _newHelper;

  /// Связь с АТС (то же поле, что [CallEngine.link]).
  final ValueNotifier<LinkStatus> status;

  /// Событие звонка от sip_ua.
  final void Function(sip.Call call, sip.CallState state) onCallState;

  /// Библиотека создала звонок, когда подключение уже остановлено: на экране ему не бывать, но микрофон она для него
  /// откроет. Приходит и после [dispose].
  final void Function(sip.Call call) onLateCall;

  /// Уведомление АТС (например, о статусе номера).
  final void Function(sip.Notify ntf) onNotify;

  /// АТС посреди разговора заново договаривается о звуке и видео.
  final void Function(sip.ReInvite event) onReinvite;

  /// Связь появилась: регистрация на АТС прошла (в том числе повторная, после обрыва).
  final void Function() onLinkUp;

  /// Связь пропала: соединение с сервером оборвалось или подключение остановили (ушли со связи, отказ во входе,
  /// новое подключение поверх прежнего). Всё, что было оформлено на АТС через прежнее соединение, больше не
  /// действует. Может прийти несколько раз подряд; при закрытии движка ([dispose]) не приходит.
  final void Function() onLinkDown;

  /// Подключение остановили (отказ во входе, уход со связи, новое подключение поверх прежнего): библиотека при этом
  /// сама завершает все звонки этого подключения (ua.dart, stop()), а их события сюда больше не приходят — кто вёл
  /// звонки, должен убрать их сам. Приходит перед [onLinkDown]; при закрытии движка ([dispose]) не приходит.
  final void Function() onStopped;

  /// Идут ли сейчас звонки (отвечает тот, кто их ведёт). Пока они идут, подключение из-за отказа во входе
  /// не останавливаем — см. [callsEnded].
  final bool Function() hasCalls;

  /// Сколько ждать первого ответа сервера при входе.
  static const _connectTimeout = Duration(seconds: 12);

  // Свой журнал вместо встроенного в sip_ua, по двум причинам:
  //  1) встроенный печатает каждое SIP-сообщение — оставляем только предупреждения;
  //  2) встроенный при первом обращении разбирает стек вызовов и падает на путях Windows
  //     («C:/…» — двоеточие после буквы диска), из-за чего подключение срывалось.
  // В собранном приложении этот журнал молчит (так устроен пакет logger). Мимо него библиотека печатает и сама
  // (grammar.dart: непонятный ответ АТС целиком) — это глушит withQuietConsole в main.dart.
  // Для разбора неполадок на телефоне: сборка с --dart-define=SADO_SIP_LOG=true печатает подробный
  // журнал SIP в logcat и в собранном приложении. В обычных сборках этого нет.
  static const _verbose = verboseSipLog;
  static sip.SIPUAHelper _defaultHelper() => sip.SIPUAHelper(
    customLogger: Logger(
      level: _verbose ? Level.debug : Level.warning,
      filter: _verbose ? ProductionFilter() : null,
      printer: SimplePrinter(colors: false),
    ),
  );

  /// Нынешнее подключение к АТС: свой экземпляр sip_ua и свой канал событий. На каждое новое подключение
  /// заводится новое — иначе запоздавшее событие остановленного («соединение закрыто») приходило бы
  /// в обработчики нового и срывало его.
  late _Link _link;

  /// Экземпляр sip_ua нынешнего подключения.
  sip.SIPUAHelper get _helper => _link.helper;

  /// Учётная запись, с которой подключались в последний раз.
  Account? get account => _account;
  Account? _account;

  /// Подключение запущено (и не остановлено).
  bool _started = false;
  bool _keepTrying = false;

  /// Движок закрыт ([dispose]): запоздавшие итоги и таймеры ничего не должны писать в [status].
  bool _disposed = false;

  /// Зарегистрированы на АТС прямо сейчас: можно звонить и подписываться на статусы.
  bool get registered => _account != null && _started && status.value.isOnline;

  /// Сокет до сервера на связи: по нему уходят re-INVITE и REFER. Смотрим на события соединения, а не на [status]:
  /// при отказе во входе посреди разговора ([_stopWhenIdle]) «на связи» нет, а сокет жив и разговор идёт.
  /// Спрашиваем и саму библиотеку: при обрыве она сперва срывает звонки (вызов без ответа — сразу FAILED), а событие
  /// DISCONNECTED шлёт потом (ua.dart, onTransportDisconnect()). Иначе удержанный, вставший на место сорвавшегося
  /// вызова, снимался бы с удержания по мёртвому сокету — и библиотека завершила бы и его.
  bool get transportUp => _started && _transportUp && _helper.connected;
  bool _transportUp = false;

  /// Повтор регистрации после сбоя: sip_ua сама её не повторяет, пока соединение с сервером цело.
  Timer? _retryTimer;
  Duration _retryDelay = _retryMin;
  static const _retryMin = Duration(seconds: 5);
  static const _retryMax = Duration(seconds: 60);
  Completer<LinkStatus>? _firstResult;
  Timer? _connectTimer;

  /// Подключается к АТС и возвращает первый определённый итог. См. [CallEngine.connect].
  Future<LinkStatus> connect(Account account, String password, {bool keepTrying = false, PushInfo? push}) {
    if (_disposed) return Future.value(LinkStatus.offline);
    // Прежнее подключение ещё не дало итога — отвечаем тем, кто его ждал, что оно отменено:
    // иначе их ожидание не закончилось бы никогда.
    _abandonFirstResult();
    // Прежнее подключение, если оно ещё работает, останавливаем так же, как при любом уходе со связи:
    // иначе его таймер повтора регистрации сработал бы уже на новом подключении, пауза повтора осталась бы
    // выросшей, а подписки на статусы считались бы оформленными, хотя новое соединение о них не знает.
    _stop();
    _account = account;
    _keepTrying = keepTrying;
    _firstResult = Completer<LinkStatus>();
    status.value = LinkStatus.connecting;

    final settings = sip.UaSettings()
      ..transportType = sip.TransportType.WS
      ..webSocketUrl = account.wsUrl
      ..uri = 'sip:${account.number}@${account.domain}'
      ..authorizationUser = account.number
      ..password = password
      ..displayName = account.number
      ..userAgent = 'Sado-Mobile/1.0'
      ..register = true
      ..register_expires = 300
      // Цифры донабора идут в звуковом потоке — так их понимает любой Asterisk без настройки.
      ..dtmfMode = sip.DtmfMode.RFC2833
      // Посторонние STUN-серверы (по умолчанию там стоит сервер Google) не используем:
      // АТС доступна напрямую, а лишний запрос наружу — это задержка и утечка адреса.
      ..iceServers = <Map<String, String>>[];
    settings.webSocketSettings.userAgent = 'Sado-Mobile/1.0';
    // Проверки «жив ли WebSocket» (ping раз в 20–30 с) в sip_ua 1.1.0 нет: в WebSocketSettings такой настройки нет,
    // сокет спрятан внутри библиотеки (websocket_dart_impl.dart, SIPUAWebSocketImpl._socket), а пустые строки-пинги
    // (CRLF) она только принимает, но не шлёт (socket_transport.dart). Поэтому «тихо умершее» соединение (сменилась
    // сеть, роутер забыл соединение) замечается не скоро: запись в него ошибки не даёт, пока система сама не сдастся.
    // Что можно сделать: в самой библиотеке — одна строка `_socket!.pingInterval = Duration(seconds: 25)` после
    // WebSocket.connect() (dart:io сам шлёт ping и закрывает соединение без ответа, а sip_ua переподключается);
    // на сервере — keepalive модуля websocket в Kamailio (он замечает пропавший телефон, но самому телефону это
    // не помогает). Свою проверку поверх SIP (OPTIONS) здесь не заводим: по её итогу пришлось бы перезапускать
    // библиотеку целиком, а это обрывает идущие звонки.
    if (push != null) {
      // Режим «будить по звонку»: сообщаем АТС, куда слать push (RFC 8599). Параметры попадают в адрес
      // Contact регистрации. Сервер Sado хранит адрес бессрочно, снятие регистрации его не стирает: забывает,
      // только если приложение зарегистрируется без pn-prid (PushRegistration.forget при выходе) или Google
      // ответит «адрес недействителен» (server/internal/pbx/push.go, rememberPush и Wake).
      settings.registerParams.extraContactUriParams = <String, dynamic>{
        'pn-provider': push.provider,
        'pn-param': push.project,
        'pn-prid': push.token,
      };
    }

    _connectTimer?.cancel();
    _connectTimer = Timer(_connectTimeout, () => _settle(const LinkStatus(LinkState.failed, LinkError.network)));

    // Экземпляр sip_ua уже работал (и остановлен выше) — подключаемся новым: запоздавшие события старого
    // до движка не дойдут.
    if (_link.used) _link = _Link(this, _newHelper());
    final link = _link;
    link.used = true;
    link.live = true;
    _started = true;
    unawaited(
      link.helper.start(settings).catchError((Object e, StackTrace stack) {
        diagnosticsLog.error('SipConnection.connect', e, stack: stack, text: 'sip_ua не запустился');
        // Сбой запуска мог опоздать: подключение уже остановили или заменили новым — тогда он ничей.
        if (link.live) _settle(const LinkStatus(LinkState.failed, LinkError.other));
      }),
    );
    return _firstResult!.future;
  }

  /// Записывает итог подключения. Первый итог возвращается из [connect].
  void _settle(LinkStatus result) {
    if (_disposed) return;
    if (status.value != result) status.value = result;
    final first = _firstResult;
    if (first != null && !first.isCompleted) {
      _connectTimer?.cancel();
      first.complete(result);
      // При входе с экрана входа неудача окончательна: не оставляем sip_ua переподключаться в фоне.
      if (!result.isOnline && !_keepTrying) _stop();
    }
  }

  /// Сколько ждать от АТС подтверждения, что регистрация снята ([sleep]).
  static const _unregisterTimeout = Duration(seconds: 5);

  /// Ждёт подтверждения снятия регистрации (общее для всех, кто сейчас в [sleep]); завершается и при обрыве
  /// соединения, и по сроку [_unregisterTimeout].
  Completer<void>? _unregistered;
  Timer? _unregisterTimer;

  /// Подключение, чьего подтверждения ждёт [_unregistered]. Остановленных подключений может быть несколько
  /// (ушли со связи, вернулись, ушли снова), и запоздавшее «соединение закрыто» давнего из них не должно
  /// сойти за подтверждение последнего: [sleep] вернулся бы раньше, чем запрос дошёл до АТС.
  _Link? _leaving;

  /// Отвечает «не на связи» тому, кто ещё ждёт первого итога [connect], и снимает его таймер.
  void _abandonFirstResult() {
    _connectTimer?.cancel();
    final first = _firstResult;
    if (first != null && !first.isCompleted) first.complete(LinkStatus.offline);
  }

  /// Уходит со связи: снимает регистрацию и закрывает соединение. См. [CallEngine.sleep].
  Future<void> sleep() async {
    if (_disposed) return;
    final wasRegistered = registered;
    _keepTrying = false;
    _abandonFirstResult();
    if (wasRegistered) {
      // Если кто-то ещё ждёт подтверждения от прежнего подключения, отпускаем его: того подключения уже нет.
      _confirmUnregistered();
      _unregistered = Completer<void>();
      _leaving = _link;
      _unregisterTimer = Timer(_unregisterTimeout, _confirmUnregistered);
    }
    // Остановка sip_ua сама снимает регистрацию на АТС и закрывает соединение.
    // Порядок важен: сначала остановка (с ней приходит «связь пропала», и статусы номеров забываются),
    // и только потом «не на связи» — кто слушает [status], уже не увидит статусов от прежнего подключения.
    _stop();
    status.value = LinkStatus.offline;
    // Дожидаемся ответа АТС: вызвавший после этого может остановить фоновую службу, и если запрос не успеет
    // уйти, АТС будет считать телефон на связи и слать звонки в закрытое соединение, а не будить его.
    // Второй sleep() подряд регистрацию уже не застаёт — он ждёт того же подтверждения, что и первый.
    await _unregistered?.future;
  }

  /// Отпускает тех, кто ждёт в [sleep]. [from] — подключение, от которого пришло подтверждение АТС:
  /// чужое (не то, чьей регистрации ждём) пропускаем.
  void _confirmUnregistered([_Link? from]) {
    if (from != null && !identical(from, _leaving)) return;
    _leaving = null;
    _unregisterTimer?.cancel();
    _unregisterTimer = null;
    final waiting = _unregistered;
    _unregistered = null;
    if (waiting != null && !waiting.isCompleted) waiting.complete();
  }

  /// АТС отказала во входе (401, 403, 404), пока шли звонки: подключение остановим, когда они закончатся.
  bool _stopWhenIdle = false;

  /// Отложенная остановка ([callsEnded]) ждёт [_idleStopDelay].
  Timer? _idleStopTimer;

  /// Сколько ждать перед отложенной остановкой. Трубку на последнем звонке могли положить только что: BYE уже ушёл,
  /// а завершённой сессия станет чуть позже (см. endCall в sip_call_ops.dart). Остановка библиотеки в этот миг
  /// отправила бы второй BYE (ua.dart, stop(): terminate() каждой незавершённой сессии). Так бывает, когда АТС
  /// перевела звонки: движок сначала убирает их с экрана, а потом кладёт на них трубку (SipEngine._drop).
  static const _idleStopDelay = Duration(seconds: 1);

  /// Звонков больше нет. Если из-за них откладывали остановку подключения (отказ во входе посреди разговора) —
  /// останавливаем, чуть подождав ([_idleStopDelay]). Если за это время пришёл новый звонок или АТС снова приняла
  /// вход — не останавливаем.
  void callsEnded() {
    if (!_stopWhenIdle) return;
    _idleStopTimer?.cancel();
    _idleStopTimer = Timer(_idleStopDelay, () {
      _idleStopTimer = null;
      if (_stopWhenIdle && !hasCalls()) _stop();
    });
  }

  /// Останавливает подключение: регистрация снимается, соединение закрывается, повторы отменяются.
  /// Если подключение и так остановлено — только сообщает «связь пропала» (это безвредно).
  void _stop() {
    _stopWhenIdle = false;
    _idleStopTimer?.cancel();
    _idleStopTimer = null;
    _retryTimer?.cancel();
    _retryTimer = null;
    // Следующее подключение начинает повторы с короткой паузы.
    _retryDelay = _retryMin;
    _transportUp = false;
    if (_started) {
      _started = false;
      // С этого момента события этого подключения движку не нужны — кроме подтверждения, что регистрация снята.
      _link.live = false;
      _helper.stop();
      if (!_disposed) onStopped();
    }
    if (!_disposed) onLinkDown();
  }

  /// Движок закрывают: больше ничего не ждём и не повторяем. Тем, кто ещё ждёт итога [connect] или [sleep],
  /// отвечаем сразу — иначе их ожидание не закончилось бы никогда.
  void dispose() {
    _disposed = true;
    _abandonFirstResult();
    _confirmUnregistered();
    _stop();
  }

  // ---- Что нужно от библиотеки звонков остальным частям движка ----

  /// Просит библиотеку начать вызов на [target]. false — соединения с сервером нет, вызов не начат.
  /// Сам звонок появится позже, событием в [onCallState].
  ///
  /// [camera] — свой поток с камерой для видеовызова; без него вызов только со звуком.
  /// [data] — пометки вызывающего: библиотека кладёт их в сессию будущего звонка (`session.data`),
  /// по ним звонок можно узнать, когда он появится. Словарь должен быть изменяемым — библиотека дописывает в него.
  Future<bool> call(String target, {rtc.MediaStream? camera, required Map<String, dynamic> data}) => _helper.call(
    target,
    voiceOnly: camera == null,
    mediaStream: camera,
    customOptions: <String, dynamic>{'data': data},
  );

  /// Параметры, с которыми библиотека отвечает на звонок: [voiceOnly] — только звук.
  Map<String, dynamic> callOptions({required bool voiceOnly}) => _helper.buildCallOptions(voiceOnly);

  /// Подписывается на статус номера («свободен», «говорит»). Уведомления приходят в [onNotify].
  void subscribePresence(String number) =>
      _helper.subscribe('sip:$number@${_account!.domain}', 'presence', 'application/pidf+xml');

  // ---- События sip_ua ----

  /// Если вход уже не приняли и мы только ждём конца разговора ([_stopWhenIdle]), «вход не принят» остаётся на экране,
  /// что бы ни происходило с соединением: это по-прежнему правда, пока АТС не примет вход снова (REGISTERED).
  void _transportStateChanged(sip.TransportState state) {
    switch (state.state) {
      case sip.TransportStateEnum.DISCONNECTED:
        _transportUp = false;
        final first = _firstResult;
        if (first != null && !first.isCompleted && !_keepTrying) {
          _settle(const LinkStatus(LinkState.failed, LinkError.network));
        } else if (_started && !_stopWhenIdle) {
          // Связь пропала уже после подключения — sip_ua переподключается сама.
          status.value = LinkStatus.connecting;
        }
        onLinkDown();
      case sip.TransportStateEnum.CONNECTING:
        // Сюда приходит и переподключение после обрыва (socket_transport.dart, _reconnect() → connect()).
        // Пока сокет соединяется, запросы не уходят (socket_transport.dart, send(): isConnected()).
        _transportUp = false;
        if (!status.value.isOnline && !_stopWhenIdle) status.value = LinkStatus.connecting;
      case sip.TransportStateEnum.CONNECTED:
        _transportUp = true;
      case sip.TransportStateEnum.NONE:
        break;
    }
  }

  void _registrationStateChanged(sip.RegistrationState state) {
    switch (state.state) {
      case sip.RegistrationStateEnum.REGISTERED:
        // Ответ АТС пришёл по сокету — значит, он на связи.
        _transportUp = true;
        _retryTimer?.cancel();
        _retryDelay = _retryMin;
        // Вход снова принят (пароль вернули, пока шёл разговор) — останавливаться уже незачем.
        _stopWhenIdle = false;
        _idleStopTimer?.cancel();
        _idleStopTimer = null;
        _settle(LinkStatus.online);
        onLinkUp();
      case sip.RegistrationStateEnum.REGISTRATION_FAILED:
        final code = state.cause?.status_code;
        final auth = code == 401 || code == 403 || code == 404;
        // Вход уже не приняли, ждём конца разговора, а после переподключения библиотека попробовала снова
        // (ua.dart, onTransportConnect(): register()) и получила не отказ, а сбой (нет ответа, сервер занят):
        // «вход не принят» по-прежнему правда, а свой повтор регистрации был бы ещё одной попыткой с тем же паролем.
        if (_stopWhenIdle && !auth) return;
        _settle(LinkStatus(LinkState.failed, auth ? LinkError.auth : LinkError.network));
        // С неверным паролем повторять бессмысленно, а сервер за перебор может заблокировать адрес.
        if (auth) {
          _retryTimer?.cancel();
          _retryTimer = null;
          if (_started && hasCalls()) {
            // Отказ пришёл посреди разговора (пароль сменили, а срок регистрации как раз вышел). Остановка
            // библиотеки кладёт трубку на всех звонках (ua.dart, stop()), а идущему разговору регистрация
            // не нужна — даём договорить и останавливаемся, когда звонков не станет ([callsEnded]).
            // Человек об отказе узнаёт сразу: [status] уже «вход не принят», новые звонки не начинаются.
            // Перебора пароля при этом нет: сама библиотека регистрацию не повторяет (только после обрыва
            // и восстановления соединения — один раз), а свой повтор мы сняли строкой выше и после сбоев
            // больше не заводим (см. начало этой ветки).
            _stopWhenIdle = true;
          } else {
            _stop();
          }
        } else if (_started) {
          // Сбой не из-за пароля (сервер перезапускается, ответ не дошёл): пробуем снова, с растущей паузой.
          // Без этого номер оставался бы «не на связи», пока приложение не перезапустят.
          _retryTimer?.cancel();
          _retryTimer = Timer(_retryDelay, () {
            if (_started) _helper.register();
          });
          final next = _retryDelay * 2;
          _retryDelay = next > _retryMax ? _retryMax : next;
        }
      case sip.RegistrationStateEnum.UNREGISTERED:
        // «Регистрация снята» сама по себе ничего нового не говорит: библиотека присылает её следом за другим
        // событием — за отказом или сбоем регистрации (registrator.dart, _registrationFailure()) и за обрывом
        // соединения (ua.dart, onTransportDisconnect() → _registrator.onTransportClosed()). Статус они уже
        // записали («вход не принят», «сбой сети», «подключаемся») — его не трогаем. Меняем только «на связи».
        if (_started && status.value.isOnline) status.value = LinkStatus.connecting;
      case sip.RegistrationStateEnum.NONE:
      case null:
        break;
    }
  }
}

/// Канал событий одного подключения к АТС (одного экземпляра sip_ua).
///
/// Пока подключение «живое», события идут дальше как обычно. После остановки из них нужны только два:
/// «регистрация снята» и «соединение закрыто» — по ним [SipConnection.sleep] понимает, что АТС получила запрос.
class _Link implements sip.SipUaHelperListener {
  _Link(this._owner, this.helper) {
    helper.addSipUaHelperListener(this);
  }

  final SipConnection _owner;
  final sip.SIPUAHelper helper;

  /// Этим экземпляром уже подключались — для следующего подключения нужен новый.
  bool used = false;

  /// Подключение действует: его события принадлежат движку.
  bool live = false;

  @override
  void transportStateChanged(sip.TransportState state) {
    if (live) {
      _owner._transportStateChanged(state);
    } else if (state.state == sip.TransportStateEnum.DISCONNECTED) {
      _owner._confirmUnregistered(this);
    }
  }

  @override
  void registrationStateChanged(sip.RegistrationState state) {
    if (live) {
      _owner._registrationStateChanged(state);
    } else if (state.state == sip.RegistrationStateEnum.UNREGISTERED) {
      _owner._confirmUnregistered(this);
    }
  }

  @override
  void callStateChanged(sip.Call call, sip.CallState state) {
    if (live) {
      _owner.onCallState(call, state);
    } else if (state.state == sip.CallStateEnum.CALL_INITIATION) {
      _owner.onLateCall(call);
    }
  }

  // Текстовые сообщения SIP приложению не нужны.
  @override
  void onNewMessage(sip.SIPMessageRequest msg) {}

  @override
  void onNewNotify(sip.Notify ntf) {
    if (live) _owner.onNotify(ntf);
  }

  @override
  void onNewReinvite(sip.ReInvite event) {
    if (live) _owner.onReinvite(event);
  }
}

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:sip_ua/sip_ua.dart' as sip;

import '../../core/diagnostics/diagnostics_log.dart';
import '../../core/models/account.dart';
import '../../core/models/push_info.dart';
import '../call_engine.dart';
import '../dial_target.dart';
import '../models/audio_route.dart';
import '../models/call_failure.dart';
import '../models/call_info.dart';
import '../models/link_status.dart';
import 'sip_audio.dart';
import 'sip_call_ops.dart';
import 'sip_connection.dart';
import 'sip_dialer.dart';
import 'sip_failures.dart';
import 'sip_guard.dart';
import 'sip_media.dart';
import 'sip_presence.dart';
import 'sip_transfer.dart';
import 'sip_video.dart';

/// Настоящие звонки: SIP поверх WebSocket (библиотека sip_ua), звук — WebRTC.
///
/// Приложение разговаривает с АТС тем же способом, что и софтфон в браузере:
/// телефон → WebSocket → Kamailio → Asterisk.
///
/// Здесь — сборка частей и сами звонки: текущий и второй, кто из них на удержании, что происходит, когда
/// один из них заканчивается. Остальное делают помощники: [SipConnection] — связь с АТС, [SipPresence] —
/// статусы номеров, [SipAudio] — устройства звука, [SipVideo] — камера и картинка, [SipDialer] — начало
/// исходящего вызова, [SipTransfer] — переводы и конференция.
///
/// В браузерной сборке этот движок не используется (см. real_engine_web.dart), поэтому отдельного
/// проигрывателя звука для браузера здесь нет: на телефоне WebRTC играет звук собеседника сам.
///
/// Кто пишет в поля звонка ([call] и [other]) — у каждой части свои поля [CallInfo], чужих она не трогает:
///  - движок (этот файл): появление и уход звонка, phase, since, held, muted;
///  - [SipAudio]: route (куда идёт звук);
///  - [SipVideo]: video и camera (ответ с камерой, кнопка «Камера», видео не приняли).
/// Одно пересечение: по событию библиотеки «микрофон/камеру включили или выключили» движок записывает muted
/// и camera одной записью ([_showMuted]) — но значение camera и тогда считает [SipVideo.cameraOn].
/// «Выключен ли микрофон» и «выключена ли камера» никто из них сам не помнит — спрашивают у библиотеки
/// (micMuted, cameraMuted): так экран не расходится с тем, что на самом деле уходит собеседнику.
///
/// Известные ограничения sip_ua 1.1.0, которые отсюда не обойти (проверять на настоящем телефоне с АТС):
///  - ответ АТС на наше удержание и снятие с него библиотека не применяет (rtc_session.dart, _sendReinvite():
///    `if (succeeded != null) return;`): колбэк `done` не срабатывает, встречное предложение АТС после нашего
///    удержания WebRTC может отклонить (библиотека ответит 488), а собеседник нас не слышит лишь потому, что
///    библиотека выключает наши дорожки;
///  - вызов, снятый в момент CALL_INITIATION (отмена до создания или чужой REFER, см. [_onNewCall]), даёт в журнале
///    InvalidStateError('terminated') из библиотеки; открытый для него микрофон закрываем сами ([SipMedia]) —
///    так же, как после «Завершить» или отмены звонящим в окне ответа;
///  - на 491 в ответ на наше удержание повтора нет (`late bool _reattempt` в dialog/request_sender.dart:23,29,84
///    всегда не null) — сразу «Hold Failed», и библиотека завершает разговор.
class SipEngine extends CallEngine {
  /// [newHelper] и [openCamera] нужны только тестам: первая подставляет подделку библиотеки звонков,
  /// вторая — подделку камеры. В приложении движок создаётся без них.
  SipEngine({
    sip.SIPUAHelper Function()? newHelper,
    Future<rtc.MediaStream> Function(Map<String, dynamic> constraints)? openCamera,
  }) {
    _connection = SipConnection(
      newHelper: newHelper,
      status: linkState,
      onCallState: _onCallState,
      onLateCall: _dismiss,
      onNotify: (ntf) {
        if (!_disposed) _presence.onNotify(ntf);
      },
      onReinvite: (event) {
        if (!_disposed) _video.onReinvite(event);
      },
      // То же правило, что в [sleep]: звонок — это то, что видит человек.
      hasCalls: () => !_disposed && (call.value != null || other.value != null),
      // Связь появилась — оформляем подписки на статусы; пропала — подписки и статусы больше не действуют.
      onLinkUp: () {
        if (!_disposed) _presence.subscribeMissing();
      },
      onLinkDown: () {
        if (!_disposed) _presence.forget();
      },
      onStopped: _dropAll,
    );
    _presence = SipPresence(
      statuses: presenceState,
      ready: () => _connection.registered,
      send: _connection.subscribePresence,
    );
    _audio = SipAudio(call: callState, routes: routesState, router: () => audioRouter);
    _video = SipVideo(
      call: callState,
      revision: videoRevisionState,
      current: () => _current,
      calls: () => [?_current, ?_other],
      slotOf: _slotOf,
      answerOptions: _connection.callOptions,
      speakerOn: () => setSpeaker(true),
      openCamera: openCamera,
    );
    _dialer = SipDialer(video: _video, start: _connection.call, failed: _dialFailed);
    _transfer = SipTransfer(
      call: callState,
      other: otherState,
      current: () => _current,
      held: () => _other,
      drop: _drop,
      resume: _resume,
      dial: _dial,
      connected: () => _connection.transportUp,
      failed: reportFailure,
      done: _releaseKeptAudio,
    );
  }

  late final SipConnection _connection;
  late final SipPresence _presence;
  late final SipAudio _audio;
  late final SipVideo _video;
  late final SipDialer _dialer;
  late final SipTransfer _transfer;

  /// Микрофон и соединение каждого звонка — чтобы с его концом они закрылись наверняка.
  final _media = SipMedia();

  /// Текущий звонок (его показывает [call]).
  sip.Call? _current;

  /// Второй звонок: ожидает ответа или на удержании (его показывает [other]).
  sip.Call? _other;

  /// Какой звонок мы сейчас сами снимаем с удержания (id звонка sip_ua; см. обработку UNHOLD).
  String? _unholding;

  /// Движок закрыт ([dispose]): запоздавшие события библиотеки и итоги начатых действий ничего не меняют —
  /// поля состояния уже закрыты, писать в них нельзя.
  bool _disposed = false;

  // ---- Связь с АТС и статусы номеров ----

  @override
  Future<LinkStatus> connect(Account account, String password, {bool keepTrying = false, PushInfo? push}) =>
      _connection.connect(account, password, keepTrying: keepTrying, push: push);

  @override
  Future<void> sleep() async {
    // Смотрим на то, что видит человек, а не на звонки библиотеки: вызов, который она ещё только создаёт, — тоже звонок.
    if (call.value != null || other.value != null) return;
    await _connection.sleep();
  }

  /// Подключение к АТС остановлено, пока шли звонки (новое подключение поверх прежнего; при отказе во входе
  /// соединение сперва даёт звонкам закончиться — SipConnection.callsEnded). Библиотека при остановке сама кладёт
  /// трубку на всех звонках (ua.dart, stop(): terminate() каждой
  /// сессии), но её события до нас уже не доходят. Поэтому убираем звонки сами — иначе экран разговора остался бы
  /// навсегда, и «Завершить» его бы не убрал. Сначала второй, потом текущий: так второй не займёт его место.
  void _dropAll() {
    _transfer.reset();
    _dialer.cancel();
    if (other.value != null) _clearOther();
    if (call.value != null) _clearCall();
    // «Конец связи» библиотека уже отправила, а событие о конце до нас не дойдёт.
    _media.releaseAll();
    _releaseKeptAudio();
  }

  @override
  void watchPresence(Set<String> numbers) {
    if (!_disposed) _presence.watch(numbers);
  }

  // ---- События звонков от sip_ua ----

  void _onCallState(sip.Call sipCall, sip.CallState state) {
    if (_disposed) return;
    switch (state.state) {
      case sip.CallStateEnum.CALL_INITIATION:
        _onNewCall(sipCall);
      case sip.CallStateEnum.ACCEPTED:
      case sip.CallStateEnum.CONFIRMED:
        if (!_isCurrent(sipCall)) return;
        final c = call.value;
        // since == null у активного — это второй звонок, на который мы только что ответили (см. acceptOther):
        // таймер пускаем, когда разговор действительно соединился.
        if (c != null && (c.phase != CallPhase.active || c.since == null)) {
          // Второй звонок — тот, на который ответили при удержанном первом, или вызов «Сначала поговорить»
          // (первый в это время на удержании): звук для них уже настроен первым разговором.
          final second = c.phase == CallPhase.active || other.value != null;
          callState.value = c.copyWith(phase: CallPhase.active, since: clock.now());
          _audio.connected(c.route, second: second);
        }
        if (state.state == sip.CallStateEnum.CONFIRMED) _video.onConfirmed(sipCall);
      case sip.CallStateEnum.STREAM:
        // О потоке библиотека сообщает с опозданием на 0,1 с (sip_ua_helper.dart, обработчик EventStream:
        // `Timer(Duration(milliseconds: 100), …)`; остальные части движка ссылаются сюда): звонок к этому времени
        // мог закончиться или получить «занято» — такой поток не запоминаем.
        if (_slotOf(sipCall) == null) return;
        _video.onStream(sipCall, state);
        // Микрофон или камеру могли выключить ещё до того, как библиотека получила поток.
        muteNewStream(sipCall, state);
      case sip.CallStateEnum.HOLD:
        final slot = _slotOf(sipCall);
        if (slot != null && state.originator == sip.Originator.local) {
          slot.value = slot.value?.copyWith(held: true);
        }
      case sip.CallStateEnum.UNHOLD:
        // В sip_ua 1.1.0 у события «удержание снято» не заполнено, кто его снял (ошибка в библиотеке:
        // конструктор EventCallUnhold в event_manager/call_events.dart не сохраняет originator),
        // поэтому сами помним, какой звонок снимали мы. Иначе кнопка «Удержать» навсегда оставалась нажатой.
        final slot = _slotOf(sipCall);
        if (slot != null && (_unholding == sipCall.id || state.originator == sip.Originator.local)) {
          slot.value = slot.value?.copyWith(held: false);
        }
      case sip.CallStateEnum.MUTED:
      case sip.CallStateEnum.UNMUTED:
        // Одно событие на микрофон и на камеру (rtc_session.dart, _onmute() и _onunmute()).
        _showMuted(sipCall);
      case sip.CallStateEnum.FAILED:
        if (_isOther(sipCall)) {
          final gone = _other;
          _clearOther();
          _endLeft(gone);
          return;
        }
        if (!_isCurrent(sipCall)) return;
        final failure = callFailureOf(state, wasIncoming: call.value?.incoming ?? false);
        final gone = _current;
        _clearCall();
        _endLeft(gone);
        if (failure != null) reportFailure(failure);
      case sip.CallStateEnum.ENDED:
        // Разговор мог оборваться и по сбою (пропал звук, не ответила АТС) — тогда говорим человеку почему.
        final failure = callEndFailureOf(state);
        final gone = _isOther(sipCall) ? _other : _current;
        if (_isOther(sipCall)) {
          _clearOther();
        } else if (_isCurrent(sipCall)) {
          _clearCall();
        } else {
          return;
        }
        _endLeft(gone);
        if (failure != null) reportFailure(failure);
      case sip.CallStateEnum.NONE:
      case sip.CallStateEnum.CONNECTING:
      case sip.CallStateEnum.PROGRESS:
      case sip.CallStateEnum.REFER:
        break;
    }
  }

  /// Библиотека создала звонок: входящий или исходящий.
  void _onNewCall(sip.Call sipCall) {
    if (identical(sipCall, _current) || identical(sipCall, _other)) return;
    // Номер тот же, а звонок другой: библиотека уже записала его поверх идущего. Сюда такое дойти не должно
    // (saferSipText), но если дошло — на экран не пускаем.
    if (_isCurrent(sipCall) || _isOther(sipCall)) return _dismiss(sipCall);
    _media.watch(sipCall);
    guardIncoming(sipCall, isLive: _media.holds);
    keepCameraOurs(sipCall, isVideo: () => _slotOf(sipCall)?.value?.video ?? false);
    if (sipCall.direction != sip.Direction.incoming) {
      // Из исходящих оставляем только свой вызов, которого ещё ждём. Проверка стоит первой: лишний вызов нужно
      // снять, даже если за это время пришёл другой звонок или человек уже набирает следующий номер.
      switch (_dialer.claim(sipCall)) {
        case DialClaim.awaited:
          _current = sipCall;
          // «Микрофон» или «Камеру» успели нажать, пока вызов создавался (см. setMuted и SipVideo.setCamera), —
          // теперь есть кому это передать. Одной просьбой: тогда и событие от библиотеки одно, и экран не покажет
          // на миг «включено» то, о чём библиотеке ещё не сказали.
          final asked = call.value;
          final micOff = asked?.muted ?? false;
          final cameraOff = asked != null && asked.video && !asked.camera;
          if (micOff || cameraOff) sipCall.mute(micOff, cameraOff);
          if (cameraOff) _video.muteFreshCamera(sipCall);
        case DialClaim.cancelled:
          // Человек отменил вызов раньше, чем библиотека его создала: иначе у собеседника зазвонил бы телефон,
          // а у нас не было бы ни экрана, ни уведомления. Снимаем как обычную отмену, без кода.
          _end(sipCall);
        case DialClaim.foreign:
          // Вызов начала сама библиотека по REFER от АТС (sip_ua_helper.dart, обработчик EventCallRefer): человек
          // о нём не знает, а собеседник слышал бы наш микрофон — снимаем, прежний разговор остаётся. Код 487
          // «запрос отменён» — чтобы АТС получила в NOTIFY окончательный итог: без кода terminate() сообщила бы 100
          // «ещё идёт» (rtc_session.dart, terminate(); refer_notifier.dart, notify()). INVITE ещё не ушёл.
          _end(sipCall, <String, dynamic>{'status_code': 487});
      }
      return;
    }
    // Пока идёт объединение в конференцию, входящие получают «занято» (так же, как третий звонок): иначе входящий
    // занял бы место переведённого звонка, и в комнату мы бы не вошли (SipTransfer.conferencing).
    final conferencing = _transfer.conferencing;
    if (!conferencing && call.value == null) {
      _current = sipCall;
      callState.value = _incomingInfo(sipCall);
    } else if (!conferencing && _other == null && _current != null && call.value?.phase == CallPhase.active) {
      // Второй входящий ждёт ответа, только пока первый звонок уже соединён.
      _other = sipCall;
      otherState.value = _incomingInfo(sipCall, first: false);
    } else {
      // Третий звонок, второй во время вызова или звонка, на который ещё не ответили, любой во время
      // объединения в конференцию — «занято». На экране такой звонок не появляется.
      _end(sipCall, <String, dynamic>{'status_code': 486});
    }
  }

  /// Снимает звонок, которого человек не увидит. Код 487 «запрос отменён» — INVITE мог ещё не уйти.
  void _dismiss(sip.Call sipCall) {
    _media.watch(sipCall);
    _media.end(sipCall, options: <String, dynamic>{'status_code': 487}, stuck: () {});
  }

  /// Звонок [gone] ушёл с экрана — значит, и у библиотеки его быть не должно. Обычно она его уже закончила; но событие
  /// о конце узнаёт звонок по номеру, и если номер совпал с чужим, прежний разговор шёл бы дальше с нашим микрофоном.
  void _endLeft(sip.Call? gone) {
    if (gone != null && !gone.session.isEnded()) _end(gone);
  }

  /// Завершает звонок. «Завершить» должно убирать звонок всегда: если библиотека его не завершила (она может сорваться,
  /// так и не сообщив о конце), убираем сами.
  void _end(sip.Call? sipCall, [Map<String, dynamic>? options]) {
    if (sipCall == null) return;
    _media.end(
      sipCall,
      options: options,
      stuck: () {
        if (_disposed) return;
        if (_isOther(sipCall)) {
          _clearOther();
        } else if (_isCurrent(sipCall)) {
          _clearCall();
        }
      },
    );
  }

  /// Подключение к АТС зашифровано — новые звонки отмечаем защищёнными.
  bool get _secure => _connection.account?.secureTransport ?? false;

  /// Входящий звонок, каким его видит приложение.
  CallInfo _incomingInfo(sip.Call sipCall, {bool first = true}) => incomingInfoOf(
    sipCall,
    secure: _secure,
    // Видеозвонок — только первый звонок и только если АТС разрешила нам видео; иначе это обычный входящий.
    video: first && videoAllowed && _video.offers(sipCall),
    id: nextCallId(),
  );

  // ---- Два звонка: кто текущий, кто второй ----

  bool _isCurrent(sip.Call sipCall) => _current != null && _current!.id == sipCall.id;

  bool _isOther(sip.Call sipCall) => _other != null && _other!.id == sipCall.id;

  /// Поле, в котором движок показывает этот звонок; null — звонок не наш (уже завершён или отклонён «занято»).
  ValueNotifier<CallInfo?>? _slotOf(sip.Call sipCall) => _isCurrent(sipCall)
      ? callState
      : _isOther(sipCall)
      ? otherState
      : null;

  /// Текущий звонок закончился. Если есть второй — он занимает место текущего.
  void _clearCall() {
    _forget(_current);
    final next = _other;
    final nextInfo = other.value;
    if (next != null && nextInfo != null) {
      // Экран и уведомление остаются. Звук оставляем там, куда его вывел человек.
      // Сначала [call], потом [other] — см. CallEngine.other.
      // Ожидавший ответа второй звонок дальше звонит как обычный входящий.
      final route = call.value?.route ?? nextInfo.route;
      _promotedAt = clock.now();
      _promotedId = nextInfo.id;
      _current = next;
      _other = null;
      callState.value = nextInfo.copyWith(route: route);
      otherState.value = null;
      // Удержанный снимаем с удержания ([_resume] при отказе библиотеки несколько секунд пробует снова). Пока идёт
      // перевод, не трогаем: АТС как раз переводит этот звонок, а с удержания его снимет SipTransfer._run, когда
      // придёт итог (там же — кто и когда снимает). По той же причине во время перевода не работают «Удержать»,
      // «Поменять», «Сначала поговорить» и ответ на второй звонок.
      if (nextInfo.phase == CallPhase.active && !_transfer.busy) _resume(next);
      return;
    }
    final hadSpeaker = call.value?.speaker ?? false;
    _current = null;
    callState.value = null;
    if (_transfer.conferencing) {
      // Идёт объединение в конференцию: следом движок звонит в комнату, и звук остаётся, где был
      // (SipTransfer.conference). Выключить громкую связь и через миг включить снова — это щелчок в динамике.
      // Если в комнату так и не пошли, звук отпустит [_releaseKeptAudio], когда объединение закончится.
      _keptSpeaker = hadSpeaker;
    } else {
      _releaseAudio(speaker: hadSpeaker);
    }
    // Звонков больше нет — соединение может сделать то, что откладывало ради них (SipConnection.callsEnded).
    if (other.value == null) _connection.callsEnded();
  }

  /// Звонков больше нет: список устройств звука больше не нужен, громкая связь выключается.
  void _releaseAudio({required bool speaker}) {
    _audio.stopWatching();
    if (speaker) unawaited(_audio.setSpeakerphone(false));
  }

  /// Звук последнего звонка не отпущен ради вызова в комнату конференции ([_clearCall]); значение — была ли
  /// включена громкая связь. null — ничего не отложено.
  bool? _keptSpeaker;

  /// Объединение в конференцию закончилось (или звонки убраны): если звук держали ради вызова в комнату,
  /// а вызова нет — отпускаем его сейчас.
  void _releaseKeptAudio() {
    final speaker = _keptSpeaker;
    _keptSpeaker = null;
    if (speaker != null && !_disposed && call.value == null && other.value == null) _releaseAudio(speaker: speaker);
  }

  /// Звонок [gone] уходит с экрана: помощники забывают всё, что к нему относилось (камеру и потоки, ожидание
  /// итога перевода). null — библиотека его так и не создала, забывать нечего.
  void _forget(sip.Call? gone) {
    _video.release(gone?.id);
    if (gone != null) _transfer.callGone(gone);
  }

  /// Второй звонок закончился (ожидающий не дождался ответа или удержанный положил трубку); текущий не трогаем.
  void _clearOther() {
    _forget(_other);
    _other = null;
    otherState.value = null;
  }

  /// Убирает звонки с экрана и кладёт на них трубку (АТС их перевела). Сначала убираем все, потом кладём
  /// трубки: так завершение одного не успеет «оживить» другой.
  void _drop(List<sip.Call> legs) {
    for (final leg in legs) {
      if (_isOther(leg)) _clearOther();
      if (_isCurrent(leg)) _clearCall();
    }
    // АТС могла уже сама завершить звонок — тогда [endCall] его не тронет.
    legs.forEach(_end);
  }

  /// Удерживает текущий звонок [sipCall] ради команды человека и возвращает его состояние; null — пока не вышло.
  /// Через эту функцию идут все удержания: «Удержать», ответ на второй звонок, «Поменять», «Сначала поговорить».
  /// Зовём сессию, а не обёртку sip.Call.hold(): та теряет ответ «получилось ли»; событие HOLD приходит прямо во время
  /// вызова. Библиотека отказывает, пока идёт другой обмен с АТС (rtc_session.dart, hold(): _isReadyToReOffer()), —
  /// тогда через [_retryGap] команда [again] повторяется, если текущий звонок тот же (а у команд двух звонков,
  /// [pair], — и второй); после [_retryTries] отказов — сбой. Если повтор отменён из-за второго звонка, зовём
  /// [dropped] — так «Сначала поговорить» не пропадает молча.
  /// Пока сокет переподключается, библиотеку не зовём вовсе ([_canReoffer]) — ждём связь в тех же повторах.
  CallInfo? _hold(
    sip.Call sipCall,
    int attempt,
    void Function(int attempt) again, {
    bool pair = true,
    void Function()? dropped,
  }) {
    _stopHoldRetry();
    if (call.value?.held ?? false) return call.value;
    if (_canReoffer) {
      try {
        if (sipCall.session.hold()) return call.value;
      } catch (e, stack) {
        diagnosticsLog.error('SipEngine.hold', e, stack: stack, text: 'удержание не отправлено');
        // Как и отказ библиотеки: попробуем ещё раз ниже.
      }
    }
    if (attempt >= _retryTries) {
      // Человек нажал кнопку, а ничего не произошло, — пусть узнает об этом, а не нажимает впустую.
      reportFailure(_retryFailure);
      return null;
    }
    final other = _other;
    _holdRetry = Timer(_retryGap, () {
      _holdRetry = null;
      if (_disposed || !identical(_current, sipCall)) return;
      // Пришёл или ушёл второй звонок: ответ, «Поменять» и консультация больше не к месту, а «Удержать» — по-прежнему.
      if (pair && !identical(_other, other)) {
        dropped?.call();
        return;
      }
      again(attempt + 1);
    });
    return null;
  }

  /// Повтор команды, которой библиотека не дала удержать звонок ([_hold]); null — повтора нет.
  Timer? _holdRetry;

  void _stopHoldRetry() {
    _holdRetry?.cancel();
    _holdRetry = null;
  }

  /// Снимает звонок с удержания. Событие UNHOLD приходит прямо во время вызова unhold(), поэтому отметку ставим до него.
  ///
  /// Библиотека отказывает (unhold() → false), пока по этому звонку идёт другой обмен с АТС (см. [_hold]) —
  /// например, ещё нет ответа на само удержание, если второй разговор закончился сразу после ответа на него.
  /// Узнать, когда обмен закончится, нельзя (см. ограничения в описании класса), поэтому пробуем снова через
  /// [_retryGap], пока это ещё имеет смысл: звонок по-прежнему текущий, на удержании, и перевод не идёт.
  /// Лишняя попытка ничего не портит. Так и не вышло — сообщаем: человек слышит тишину и должен знать почему.
  void _resume(sip.Call sipCall, {int attempt = 0}) {
    _resumeRetry?.cancel();
    _resumeRetry = null;
    var done = false;
    if (_canReoffer) {
      _unholding = sipCall.id;
      try {
        done = sipCall.session.unhold();
      } catch (e, stack) {
        diagnosticsLog.error('SipEngine.resume', e, stack: stack, text: 'снять с удержания не вышло');
        // Сейчас снять нельзя — звонок остаётся на удержании.
      } finally {
        _unholding = null;
      }
    }
    if (done) return;
    if (attempt >= _retryTries) return reportFailure(_retryFailure);
    _resumeRetry = Timer(_retryGap, () {
      _resumeRetry = null;
      final c = call.value;
      if (_disposed || !identical(_current, sipCall) || _transfer.busy) return;
      if (c == null || !c.held || c.phase != CallPhase.active) return;
      _resume(sipCall, attempt: attempt + 1);
    });
  }

  /// Повторы удержания ([_hold]) и снятия с него ([_resume]): пауза между попытками и сколько раз повторять (всего
  /// около 5 секунд — ответ АТС на re-INVITE обычно приходит за доли секунды).
  static const _retryGap = Duration(milliseconds: 500);
  static const _retryTries = 10;
  Timer? _resumeRetry;

  /// Можно ли сейчас отправить re-INVITE. Пока сокет переподключается, он не уйдёт, а библиотека из-за этого
  /// завершит весь разговор («Connection Error»; rtc_session.dart, _sendReinvite() → onTransportError()).
  bool get _canReoffer => _connection.transportUp;

  /// Что сказать человеку, когда повторы удержания или снятия с него кончились.
  CallFailure get _retryFailure => _canReoffer ? CallFailure.other : CallFailure.offline;

  // ---- Команды: один звонок ----

  @override
  void dial(String number, {String? name, bool video = false}) => _dial(number, name: name, video: video);

  /// Обычный исходящий вызов. [route] — куда выводить звук с самого начала: при входе в комнату конференции
  /// звук остаётся там, где шли объединённые разговоры ([SipTransfer.conference]).
  void _dial(String number, {String? name, bool video = false, AudioKind route = AudioKind.earpiece}) {
    final target = dialTarget(number);
    if (_disposed || call.value != null || target.isEmpty) return;
    if (!link.value.isOnline) {
      reportFailure(CallFailure.offline);
      return;
    }
    // Если звук ведёт система звонков телефона, новый звонок она устраивает сама — не спорим с ней.
    final start = _audio.bySystem ? AudioKind.earpiece : route;
    // Экран вызова показываем сразу, не дожидаясь ответа сети.
    callState.value = outgoingInfoOf(number, name: name, secure: _secure, video: video, route: start, id: nextCallId());
    unawaited(_audio.prepare(start));
    // Сам звонок появится позже, в [_onNewCall].
    _dialer.dial(target, video: video);
  }

  /// Вызов ([dial] или [consult]) не начался вовсе: убираем его экран (при консультации на его место
  /// возвращается удержанный звонок) и говорим человеку почему.
  void _dialFailed(CallFailure reason) {
    _clearCall();
    reportFailure(reason);
  }

  @override
  void accept() {
    final c = call.value;
    final current = _current;
    // Фаза остаётся «входящий», пока АТС не подтвердит ответ (ACCEPTED, до секунды): второе нажатие за это
    // время ничего не делает. Повторный answer() в библиотеке — ошибка, которую не поймать, а в видеозвонке
    // ещё и вторая камера.
    if (c == null || c.phase != CallPhase.incoming || current == null || _video.answered(current)) return;
    // Звук — туда, куда указывает звонок: у входящего, занявшего место ушедшего разговора, это устройство того
    // разговора (громкая связь, гарнитура), иначе — «в ухо». Систему звонков телефона не переспрашиваем, как в [_dial].
    unawaited(_audio.prepare(_audio.bySystem ? AudioKind.earpiece : c.route));
    c.video ? _video.answerWithCamera(current) : _video.answerAudio(current);
  }

  /// Когда на место ушедшего текущего звонка встал второй ([_clearCall]) и какой это звонок ([CallInfo.id]);
  /// null — ещё не вставал.
  DateTime? _promotedAt;
  int? _promotedId;

  /// Сколько после этого «Завершить» не действует на вставший звонок: второе нажатие двойного клика относилось
  /// к ушедшему, а положило бы удержанный (или отклонило бы ожидающий входящий).
  static const _hangUpPause = Duration(milliseconds: 700);

  @override
  void hangUp() {
    if (_disposed) return;
    final promoted = _promotedAt;
    // Пауза — только пока на месте тот самый звонок: новый вызов, начатый следом, «Завершить» отменяет сразу.
    final same = promoted != null && call.value?.id == _promotedId;
    if (same && clock.now().difference(promoted) < _hangUpPause) return;
    // Посреди перевода человек сам завершает разговор — в комнату не идём, а если звонков не осталось, это не сбой
    // (см. CallEngine.connectCalls и CallEngine.conference).
    _transfer.hungUp();
    final c = call.value;
    final current = _current;
    if (current == null) {
      // Сеть ещё не успела создать вызов — убираем экран и больше его не ждём: когда он появится, его снимут.
      if (c != null) {
        _dialer.cancel();
        _clearCall();
      }
      return;
    }
    // Библиотека звонок уже завершила, а экран ещё на месте (её событие о конце до нас не дошло) — убираем его сами:
    // «Завершить» должно убирать звонок всегда.
    if (current.session.isEnded()) {
      _media.release(current);
      return _clearCall();
    }
    // Неотвеченный входящий отклоняем явным «отклонено», а не «недоступен».
    final declining = c?.phase == CallPhase.incoming;
    _end(current, declining ? <String, dynamic>{'status_code': 603} : null);
  }

  @override
  void reject() {
    if (call.value?.phase == CallPhase.incoming) _end(_current, <String, dynamic>{'status_code': 486});
  }

  @override
  void setMuted(bool muted) {
    final current = _current;
    if (current == null) {
      // Вызов библиотека ещё создаёт: запоминаем отметку на экране, звонку её передаст [_onNewCall].
      final c = call.value;
      if (c != null && !_disposed) callState.value = c.copyWith(muted: muted);
      return;
    }
    muted ? current.mute(true, false) : current.unmute(true, false);
    // Не ждём события: на удержанном звонке библиотека микрофон «включает» молча (rtc_session.dart, unmute():
    // событие — только при _localHold == false), и кнопка осталась бы «выключен» при включённом микрофоне.
    _showMuted(current);
  }

  /// Показывает на экране то, что помнит о микрофоне и камере сама библиотека.
  void _showMuted(sip.Call sipCall) {
    final slot = _slotOf(sipCall);
    final info = slot?.value;
    if (slot == null || info == null) return;
    slot.value = info.copyWith(muted: micMuted(sipCall), camera: _video.cameraOn(sipCall, info));
  }

  @override
  void setHeld(bool held) {
    if (held) return _holdCurrent(0);
    final current = _current;
    // Пока АТС переводит звонки, удержание не трогаем: это помешало бы переводу (как и в [_clearCall]).
    if (current == null || call.value?.phase != CallPhase.active || _transfer.busy) return;
    // Человек передумал удерживать — недоделанное удержание ([_hold]) больше не повторяем.
    _stopHoldRetry();
    _resume(current);
  }

  /// «Удержать»; [attempt] — которая это попытка (см. [_hold]).
  void _holdCurrent(int attempt) {
    final current = _current;
    if (current == null || call.value?.phase != CallPhase.active || _transfer.busy) return;
    // Человек сам просит удержать — недоделанное снятие с удержания ([_resume]) больше не повторяем.
    _resumeRetry?.cancel();
    _resumeRetry = null;
    _hold(current, attempt, _holdCurrent, pair: false);
  }

  @override
  void sendDtmf(String tone) {
    final current = _current;
    final c = call.value;
    // Удержанный разговор «на паузе»: нажатие ушло бы туда (например, в голосовое меню) незаметно для человека.
    if (current != null && c != null && c.phase == CallPhase.active && !c.held) sendTones(current, tone);
  }

  // ---- Команды: два звонка ----

  @override
  void acceptOther() => _acceptOther(0);

  /// Ответ на второй звонок; [attempt] — которая это попытка (см. [_hold]).
  void _acceptOther(int attempt) {
    final current = _current;
    final waiting = _other;
    final c = call.value;
    final w = other.value;
    if (current == null || waiting == null || c == null || w == null) return;
    // Пока АТС переводит текущий звонок, на второй не отвечаем: ответ начинается с удержания текущего, а оно
    // помешало бы переводу (как в [setHeld] и [swap]). Второй звонок продолжает звонить — ответить можно,
    // когда перевод закончится.
    if (c.phase != CallPhase.active || w.phase != CallPhase.incoming || _transfer.busy) return;
    // Сначала удерживаем текущий и только потом отвечаем: пока удержать не вышло, не отвечаем —
    // иначе оба разговора шли бы вживую одновременно.
    final held = _hold(current, attempt, _acceptOther);
    if (held == null) return;
    _current = waiting;
    _other = current;
    // Ответ уходит сразу; таймер пойдёт, когда звонок соединится (since == null, см. ACCEPTED).
    // Звук — туда же, где шёл первый разговор: аудио уже настроено, его не сбрасываем (без повторной подготовки звука).
    // Звонки меняются местами двумя записями подряд: между ними первый не числится ни в одном поле — это оговорено
    // в CallEngine.other (как и в [swap]).
    callState.value = w.copyWith(phase: CallPhase.active, route: held.route);
    otherState.value = held;
    _video.answerAudio(waiting);
  }

  @override
  void rejectOther({bool busy = false}) {
    if (other.value?.phase != CallPhase.incoming) return;
    // Те же ответы, что и у обычного входящего: «Отклонить» — 603, «Не беспокоить» — 486 (см. hangUp и reject).
    _end(_other, <String, dynamic>{'status_code': busy ? 486 : 603});
  }

  @override
  void swap() => _swap(0);

  /// «Поменять»; [attempt] — которая это попытка (см. [_hold]).
  void _swap(int attempt) {
    final current = _current;
    final held = _other;
    final c = call.value;
    final h = other.value;
    if (current == null || held == null || c == null || h == null) return;
    // Пока АТС переводит звонки, местами их не меняем: снятие с удержания помешало бы переводу.
    if (c.phase != CallPhase.active || h.phase != CallPhase.active || _transfer.busy) return;
    // Сначала удерживаем текущий, потом снимаем с удержания второй: сбой на любом шаге оставит
    // оба звонка на удержании, но никогда — оба вживую.
    final nowHeld = _hold(current, attempt, _swap);
    if (nowHeld == null) return;
    _current = held;
    _other = current;
    callState.value = h.copyWith(route: nowHeld.route);
    otherState.value = nowHeld;
    _resume(held);
  }

  @override
  void consult(String number, {String? name}) => _consult(number, name, 0);

  /// «Сначала поговорить»; [attempt] — которая это попытка (см. [_hold]).
  void _consult(String number, String? name, int attempt) {
    final target = dialTarget(number);
    final current = _current;
    final c = call.value;
    if (target.isEmpty || current == null || c == null || c.phase != CallPhase.active) return;
    // Звонков не больше двух: консультация — только при одном звонке.
    if (_other != null || other.value != null || _transfer.busy) return;
    if (!link.value.isOnline) {
      reportFailure(CallFailure.offline);
      return;
    }
    // Сначала удерживаем текущий (как в acceptOther): пока не вышло — не звоним, иначе первый собеседник
    // слышал бы наш разговор со вторым. Пока ждали, пришёл второй звонок — звонить уже нельзя (звонков не больше
    // двух), но человек ждёт вызова: говорим, что не вышло.
    final held = _hold(
      current,
      attempt,
      (next) => _consult(number, name, next),
      dropped: () => reportFailure(CallFailure.other),
    );
    if (held == null) return;
    // Первый звонок становится вторым (удержанным), место текущего свободно до появления нового вызова:
    // тогда он займёт _current (см. _onNewCall), а входящий в это время получит «занято».
    // Если человек завершит вызов раньше, hangUp увидит _current == null, перестанет ждать вызов
    // и вернёт удержанный на место текущего (_clearCall).
    _other = current;
    _current = null;
    // Сначала [other], потом [call] — первый звонок ни на миг не пропадает из обоих полей (см. CallEngine.other).
    otherState.value = held;
    // Звук — туда же, где шёл первый разговор: аудио уже настроено, его не сбрасываем (без повторной подготовки звука).
    callState.value = outgoingInfoOf(number, name: name, secure: _secure, route: held.route, id: nextCallId());
    _dialer.dial(target);
  }

  @override
  void transfer(String target) => _transfer.blind(target);

  @override
  void connectCalls() => _transfer.connectCalls();

  @override
  void conference(String room, {String? name}) => _transfer.conference(room, name: name);

  // ---- Звук и видео ----

  @override
  void onAudioRouterChanged() => _audio.onRouterChanged();

  @override
  void setSpeaker(bool on) => _audio.setSpeaker(on);

  @override
  void setRoute(AudioRoute route) => _audio.setRoute(route);

  @override
  void setCamera(bool on) => _video.setCamera(on);

  @override
  void switchCamera() => _video.switchCamera();

  @override
  Widget buildVideo({required bool local}) => _video.buildVideo(local: local);

  // ---- Закрытие ----

  @override
  void dispose() {
    // Отметку ставим первой: всё, что библиотека пришлёт в ответ на завершение звонков ниже, уже не должно
    // менять состояние — его сейчас закроют.
    _disposed = true;
    // Звонков у закрытого движка нет: команды, которые экран пришлёт после закрытия, ничего не найдут и ничего
    // не сделают — ни с завершёнными звонками библиотеки, ни с закрытыми полями состояния. Поле [link] остаётся
    // каким было: записать в него «не на связи» значило бы известить слушателей посреди закрытия.
    _current = null;
    _other = null;
    _resumeRetry?.cancel();
    _stopHoldRetry();
    _transfer.close();
    _dialer.close();
    // Трубку на идущих звонках кладёт сама библиотека, когда останавливается подключение (ua.dart, stop()).
    // Своё завершение сюда добавлять нельзя: в соединённом разговоре ушло бы два BYE.
    _presence.stopQueue();
    _audio.close();
    _video.close();
    _connection.dispose();
    _media.releaseAll();
    super.dispose();
  }
}

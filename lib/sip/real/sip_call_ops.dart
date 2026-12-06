import 'dart:async';

import 'package:sip_ua/sip_ua.dart' as sip;

import '../../core/diagnostics/diagnostics_log.dart';
import '../models/audio_route.dart';
import '../models/call_info.dart';

// Действия над одним звонком sip_ua, которым не нужно знать, текущий это звонок или второй.

/// Входящий звонок, каким его видит приложение.
CallInfo incomingInfoOf(sip.Call sipCall, {required bool secure, required bool video, required int id}) {
  // Звонящий без номера приходит как «anonymous» — это не имя и не номер, показываем «Неизвестный номер».
  final raw = sipCall.remote_identity ?? '';
  final number = raw.toLowerCase() == 'anonymous' ? '' : raw;
  final rawName = sipCall.remote_display_name ?? '';
  final shown = rawName.toLowerCase() == 'anonymous' ? '' : rawName;
  return CallInfo(
    phase: CallPhase.incoming,
    number: number,
    name: shown.isEmpty || shown == number ? null : shown,
    incoming: true,
    secure: secure,
    video: video,
    id: id,
  );
}

/// Исходящий вызов, каким его видит приложение с первой секунды — ещё до того, как библиотека его создала.
/// [video] — видеовызов: своя камера включена с самого начала. [route] — куда выводить звук.
CallInfo outgoingInfoOf(
  String number, {
  required String? name,
  required bool secure,
  required AudioKind route,
  required int id,
  bool video = false,
}) => CallInfo(
  phase: CallPhase.outgoing,
  number: number,
  name: name,
  incoming: false,
  secure: secure,
  video: video,
  camera: video,
  route: route,
  id: id,
);

/// Завершает звонок sip_ua (или отклоняет его — тогда в [options] код ответа). Ровно один раз: что именно уйдёт
/// на АТС, библиотека решает сама по стадии звонка (rtc_session.dart, terminate()): до ответа — отмена вызова
/// (CANCEL) или отказ с кодом, в соединённом разговоре — «конец связи» (BYE).
///
/// Готовую обёртку sip.Call.hangup() не зовём, а делаем её работу сами, по двум причинам:
///  1) перед завершением она останавливает дорожки звука, и если на этом шаге она падает или встречает пустой
///     поток, до завершения дело не доходит вовсе (sip_ua_helper.dart, Call.hangup: `if (stream == null) return;`) —
///     человек остался бы в разговоре, который нельзя положить;
///  2) узнать снаружи, дошла ли она до завершения, нельзя: в соединённом разговоре terminate() отправляет BYE сразу,
///     а «завершённой» сессия становится позже (после `await _logCallStat()`). Проверка isEnded() сразу после
///     hangup() поэтому ничего не говорит — раньше из-за неё на один «Завершить» уходило два BYE.
void endCall(sip.Call? sipCall, [Map<String, dynamic>? options]) {
  if (sipCall == null) return;
  final session = sipCall.session;
  // Звонок уже завершён (например, АТС успела раньше) — класть трубку не на чем. Проверяем заранее: terminate()
  // асинхронная, и её ошибку «уже завершён» никакой try/catch не поймал бы.
  if (session.isEnded()) return;
  _stopTracks(sipCall);
  session.terminate(options);
}

/// Останавливает дорожки звука и видео звонка — то же, что делает sip.Call.hangup() перед завершением.
/// Что бы здесь ни сорвалось, завершению звонка это не мешает: соединение и свой поток библиотека
/// закрывает сама (rtc_session.dart, _close()), а камеру закрывает SipCameras.
void _stopTracks(sip.Call sipCall) {
  try {
    final connection = sipCall.peerConnection;
    if (connection == null) return;
    for (final stream in [...connection.getLocalStreams(), ...connection.getRemoteStreams()]) {
      for (final track in [...?stream?.getTracks()]) {
        unawaited(
          track.stop().catchError((Object e, StackTrace stack) {
            diagnosticsLog.error('stopTracks', e, stack: stack, text: 'дорожка звонка не остановилась');
          }),
        );
      }
    }
  } catch (e, stack) {
    diagnosticsLog.error('stopTracks', e, stack: stack, text: 'дорожки звонка не остановлены');
    // Потоки уже закрыты — останавливать нечего.
  }
}

/// Донабор в разговоре. Один знак — нажатие клавиши человеком. Несколько знаков — служебный код АТС
/// (например, запись разговора): его знаки должны идти плотно, иначе АТС не сочтёт их одним кодом.
///
/// Звонок может быть ещё не готов к донабору: на второй звонок мы уже ответили, экран показывает разговор,
/// а АТС ответ пока не подтвердила (SipEngine.acceptOther). Библиотека в таком состоянии бросает ошибку прямо
/// из вызова (rtc_session.dart, sendDTMF(): «Check Session Status» — InvalidStateError); неподходящий знак — тоже
/// ошибка. Нажатие клавиши при этом просто пропадает: ронять приложение из-за него нельзя.
void sendTones(sip.Call sipCall, String tone) {
  try {
    if (tone.length > 1) {
      sipCall.sendDTMF(tone, <String, dynamic>{'duration': 160, 'interToneGap': 120});
    } else {
      sipCall.sendDTMF(tone);
    }
  } catch (e, stack) {
    diagnosticsLog.error('sendTones', e, stack: stack, text: 'донабор не отправлен');
    // Звонок ещё не соединён (или уже завершён) — донабор слать некуда.
  }
}

/// Выключен ли наш микрофон в звонке — как это помнит библиотека (rtc_session.dart, isMuted()).
bool micMuted(sip.Call sipCall) => _muted(sipCall, 'audio');

/// Выключена ли наша камера в звонке — как это помнит библиотека (rtc_session.dart, isMuted()).
bool cameraMuted(sip.Call sipCall) => _muted(sipCall, 'video');

bool _muted(sip.Call sipCall, String kind) {
  try {
    return sipCall.session.isMuted()[kind] == true;
  } catch (e, stack) {
    diagnosticsLog.error('isMuted', e, stack: stack, text: 'не узнали, выключен ли микрофон или камера');
    return false;
  }
}

/// У звонка появился наш поток: библиотека открыла микрофон (или получила от нас поток с камерой). Если микрофон
/// или камеру к этому времени уже выключили (кнопку нажали в первые доли секунды вызова или сразу после
/// «Ответить»), выключаем дорожки сами.
///
/// Библиотека этого не делает: отметки «выключено» она применяет к дорожкам только в mute(), unmute(), при
/// удержании и снятии с него (rtc_session.dart, _setLocalMediaStatus()), а когда поток появляется — нет
/// (там же, answer() и _sendInitialRequest(): после `_localMediaStream = stream` этого вызова нет).
/// Без этого экран показывал бы «микрофон выключен», а собеседник нас слышал; повторное нажатие не помогло бы
/// (mute() на уже выключенном ничего не делает). Делаем то же, что её _toggleMuteAudio() и _toggleMuteVideo():
/// выключаем дорожки. Только выключаем и только один раз, у нового потока: дальше дорожки ведёт сама библиотека.
///
/// Событие о потоке опаздывает на 0,1 с (см. SipEngine._onCallState, STREAM), но звук за это время уйти
/// не успевает: соединение со звуком устанавливается только после ответа на вызов.
void muteNewStream(sip.Call sipCall, sip.CallState state) {
  final stream = state.stream;
  if (stream == null || state.originator != sip.Originator.local) return;
  try {
    if (micMuted(sipCall)) {
      for (final track in stream.getAudioTracks()) {
        track.enabled = false;
      }
    }
    if (cameraMuted(sipCall)) {
      for (final track in stream.getVideoTracks()) {
        track.enabled = false;
      }
    }
  } catch (e, stack) {
    diagnosticsLog.error('muteNewStream', e, stack: stack, text: 'новый поток не заглушён');
    // Поток уже закрыт (звонок кончился) — выключать нечего.
  }
}

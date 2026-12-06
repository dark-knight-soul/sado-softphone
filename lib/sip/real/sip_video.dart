import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:sip_ua/sip_ua.dart' as sip;

import '../../core/diagnostics/diagnostics_log.dart';
import '../call_engine.dart';
import '../models/audio_route.dart';
import '../models/call_info.dart';
import 'sdp.dart';
import 'sip_call_ops.dart';
import 'sip_cameras.dart';
import 'stream_video.dart';

/// Видео в звонках: своя камера, картинка собеседника, ответ на видеозвонок и проверка «это ещё видеозвонок?»
/// после ответа и после повторного согласования с АТС.
///
/// Про сами звонки (какой текущий, какой второй) не знает — спрашивает у движка через [current], [calls]
/// и [slotOf]; состояние звонка меняет только в части видео (поля [CallInfo.video] и [CallInfo.camera]).
///
/// Включена ли камера, помнит библиотека звонков, а не мы (как и про микрофон): экран показывает то, что
/// отвечает она ([cameraOn]).
class SipVideo {
  SipVideo({
    required this.call,
    required ValueNotifier<int> revision,
    required this.current,
    required this.calls,
    required this.slotOf,
    required this.answerOptions,
    required this.speakerOn,
    Future<rtc.MediaStream> Function(Map<String, dynamic> constraints)? openCamera,
  }) : _revision = revision,
       _cameras = SipCameras(revision: revision, capture: openCamera);

  /// Текущий звонок, каким его видит приложение (то же поле, что [CallEngine.call]).
  final ValueNotifier<CallInfo?> call;

  /// Текущий звонок в библиотеке звонков; null — его нет или библиотека его ещё не создала.
  final sip.Call? Function() current;

  /// Все идущие звонки (текущий и второй).
  final Iterable<sip.Call> Function() calls;

  /// Поле, в котором движок показывает этот звонок; null — звонок не наш.
  final ValueNotifier<CallInfo?>? Function(sip.Call sipCall) slotOf;

  /// Параметры, с которыми библиотека отвечает на звонок ([SipConnection.callOptions]).
  final Map<String, dynamic> Function({required bool voiceOnly}) answerOptions;

  /// Увести звук из трубки в динамик: в видеозвонке телефон держат перед собой.
  final void Function() speakerOn;

  final ValueNotifier<int> _revision;
  final SipCameras _cameras;

  /// Картинка собеседника каждого звонка (id звонка → поток).
  final Map<String?, rtc.MediaStream> _remote = {};

  /// Наш поток каждого звонка, каким его держит библиотека (её _localMediaStream: микрофон, который она открыла
  /// сама, или наш поток с камерой). Нужен, чтобы убирать из него камеру, которую библиотека открыла без нас
  /// ([_dropForeignVideo]).
  final Map<String?, rtc.MediaStream> _local = {};

  /// Звонки, на которые мы уже отвечаем или ответили (id звонка), — до конца звонка ([release]). Ответ уходит
  /// не мгновенно (открывается камера, АТС подтверждает ответ), и второе нажатие «Ответить» за это время не должно
  /// ни открыть вторую камеру, ни ответить ещё раз: повторный answer() библиотека встречает ошибкой, которую
  /// не поймать (rtc_session.dart, answer(): InvalidStateError внутри асинхронной функции).
  final Set<String?> _answered = {};

  /// На звонок [sipCall] уже отвечаем (или ответили).
  bool answered(sip.Call sipCall) => _answered.contains(sipCall.id);

  /// Движок закрыт: то, что ещё не успело завершиться, ничего не должно менять.
  bool _closed = false;

  // ---- Камера ----

  /// Открывает микрофон и камеру для видеозвонка; [owner] — метка, по которой камеру потом отдадут звонку
  /// ([adopt]) или закроют ([releasePending]).
  /// null — видео в этом звонке не будет (его не просили, камеры нет или к ней не дали доступ).
  ///
  /// Экран здесь не трогаем: пока камера открывалась, вызов могли отменить и начать следующий — и отказ камеры
  /// отменённого вызова снял бы пометку «видео» с чужого экрана. Кто просил камеру, тот сам проверяет, что его
  /// звонок ещё на экране, и зовёт [withoutCamera].
  Future<rtc.MediaStream?> openCamera(Object owner, {required bool wanted}) async {
    if (!wanted) return null;
    final stream = await _cameras.open(owner);
    if (_closed) {
      _cameras.releasePending(owner);
      return null;
    }
    return stream;
  }

  /// Камеры у текущего звонка не будет (её нет или к ней не дали доступ) — дальше это обычный звонок со звуком.
  void withoutCamera() {
    final c = call.value;
    if (c != null && c.video) call.value = c.copyWith(video: false, camera: false);
  }

  /// Библиотека создала вызов — камера, открытая для [owner], теперь принадлежит звонку [id].
  void adopt(Object owner, String? id) => _cameras.adopt(owner, id);

  /// Вызов так и не появился (или его отменили) — закрываем камеру, открытую для [owner].
  void releasePending(Object owner) => _cameras.releasePending(owner);

  /// Звонок закончился — забываем его потоки и закрываем его камеру.
  void release(String? id) {
    _answered.remove(id);
    _remote.remove(id);
    _local.remove(id);
    _cameras.release(id);
  }

  /// «Камеру» выключили, пока библиотека создавала наш вызов [sipCall] ([setCamera] без звонка). Отметку
  /// библиотеке передаёт движок (SipEngine._onNewCall), а саму дорожку выключаем здесь: наш поток библиотека ещё
  /// не получила (rtc_session.dart, connect(): о вызове объявляет раньше, чем _sendInitialRequest() берёт поток),
  /// а когда получит, отметку к нему не применит.
  void muteFreshCamera(sip.Call sipCall) => _cameras.muteFresh(sipCall.id);

  /// Включает или выключает свою камеру в текущем видеозвонке. Собеседник при выключенной видит чёрный экран.
  ///
  /// Выключаем через библиотеку (rtc_session.dart, mute(false, true): звук она при этом не трогает), а не сами:
  /// она должна знать, что камера выключена. Свои отметки библиотека заново применяет ко всем дорожкам нашего
  /// потока при каждом нажатии «Микрофон», удержании и снятии с него — нашем и со стороны собеседника
  /// (_setLocalMediaStatus()). Дорожку, выключенную мимо неё, она при этом включала обратно: экран показывал
  /// «камера выключена», а собеседник нас видел.
  void setCamera(bool on) {
    final c = call.value;
    if (_closed || c == null || !c.video) return;
    final sipCall = current();
    if (sipCall == null) {
      // Вызов библиотека ещё создаёт: запоминаем отметку на экране, звонку её передаст движок (SipEngine._onNewCall).
      call.value = c.copyWith(camera: on);
      return;
    }
    on ? sipCall.unmute(false, true) : sipCall.mute(false, true);
    // Не ждём события: на удержанном звонке библиотека камеру «включает» молча (rtc_session.dart, unmute():
    // событие — только при _localHold == false), и кнопка осталась бы «выключена» при включённой камере.
    final now = call.value;
    if (now != null) call.value = now.copyWith(camera: cameraOn(sipCall, now));
  }

  /// Показывать ли камеру звонка [sipCall] включённой: это видеозвонок, камера у него есть и библиотека
  /// не помнит её выключенной. [info] — звонок, каким его сейчас видит приложение.
  bool cameraOn(sip.Call sipCall, CallInfo info) =>
      info.video && _cameras.streamOf(sipCall.id) != null && !cameraMuted(sipCall);

  void switchCamera() => _cameras.switchFacing(current()?.id);

  /// Картинка текущего звонка: [local] — своя камера, иначе собеседник. Пока картинки нет — пустое место.
  Widget buildVideo({required bool local}) {
    final id = current()?.id;
    final stream = local ? _cameras.streamOf(id) : _remote[id];
    if (stream == null) return const SizedBox.expand();
    return StreamVideo(key: ValueKey('${local ? 'local' : 'remote'}-${stream.id}'), stream: stream, mirror: local);
  }

  // ---- Ответ на звонок ----

  /// Предлагает ли звонящий видео.
  bool offers(sip.Call sipCall) {
    try {
      return sipCall.remote_has_video;
    } catch (e, stack) {
      diagnosticsLog.error('SipVideo.offers', e, stack: stack, text: 'не узнали, предлагают ли видео');
      return false;
    }
  }

  /// Ответить только звуком. Если звонящий предлагал ещё и видео — прямо отказываемся от него: иначе
  /// в ответе осталось бы «видео принимаю», звонящий считал бы звонок видеозвонком и слал бы картинку,
  /// которую у нас никто не видит.
  void answerAudio(sip.Call sipCall) {
    _answered.add(sipCall.id);
    final options = answerOptions(voiceOnly: true);
    final constraints = options['rtcAnswerConstraints'];
    if (constraints is Map<String, dynamic> && offers(sipCall)) {
      // sip_ua зовёт эти функции после составления ответа и до его отправки (название у неё одно
      // и для предложения, и для ответа).
      constraints['offerModifiers'] = <Future<rtc.RTCSessionDescription> Function(rtc.RTCSessionDescription)>[
        (answer) => _withoutVideo(sipCall, answer),
      ];
    }
    sipCall.answer(options);
  }

  /// Ответ, в котором видео отклонено: останавливаем приём видео в соединении и составляем ответ заново
  /// (в нём у видео будет «не принимаю и не шлю»). АТС после такого ответа сама убирает видео у звонящего.
  /// Не получилось — оставляем ответ как был: разговор важнее.
  Future<rtc.RTCSessionDescription> _withoutVideo(sip.Call sipCall, rtc.RTCSessionDescription answer) async {
    try {
      final connection = sipCall.peerConnection;
      if (connection == null) return answer;
      var stopped = false;
      for (final transceiver in await connection.getTransceivers()) {
        if (transceiver.receiver.track?.kind == 'video') {
          await transceiver.stop();
          stopped = true;
        }
      }
      return stopped ? await connection.createAnswer() : answer;
    } catch (e, stack) {
      diagnosticsLog.error('SipVideo.withoutVideo', e, stack: stack, text: 'видео из ответа не убрано');
      return answer;
    }
  }

  /// Ответить на видеозвонок [sipCall] со своей камерой, как принято в видеозвонках; выключить её можно сразу
  /// кнопкой на экране. Если камеру открыть не удалось — отвечаем как на обычный звонок.
  ///
  /// Открытие камеры не падает (при сбое даёт null). Сам ответ библиотека делает в асинхронной функции, которую
  /// не ждут (sip.Call.answer() → `void RTCSession.answer() async`), поэтому её ошибки сюда не доходят. О сбое
  /// ответа она сообщает событием FAILED (rtc_session.dart, answer(): WebRTC не принял предложение — 488,
  /// ответ не ушёл — «Transport Error»): движок убирает звонок с экрана и закрывает камеру, человек видит
  /// причину. Ответить ещё раз нельзя — звонящему библиотека уже ответила отказом. Без события остаются случаи,
  /// когда не удалось завести соединение WebRTC или составить ответ (там же: исключение из _createRTCConnection(),
  /// `request.reply(500)` без _failed()): звонок остаётся на экране, пока звонящий не положит трубку или человек
  /// не нажмёт «Завершить».
  void answerWithCamera(sip.Call sipCall) {
    _answered.add(sipCall.id);
    unawaited(
      openCamera(sipCall, wanted: true).then((camera) {
        if (_closed) return;
        // Пока открывали камеру, звонящий мог положить трубку.
        if (!identical(current(), sipCall) || call.value?.phase != CallPhase.incoming) {
          _cameras.releasePending(sipCall);
          return;
        }
        if (camera == null) {
          withoutCamera();
          answerAudio(sipCall);
          return;
        }
        _cameras.adopt(sipCall, sipCall.id);
        // «Камеру» могли выключить ещё до ответа: библиотека это помнит, но к потоку, который сейчас
        // получит, сама отметку не применит — выключаем его дорожку до того, как отдать.
        final off = cameraMuted(sipCall);
        if (off) _cameras.muteFresh(sipCall.id);
        call.value = call.value!.copyWith(camera: !off);
        sipCall.answer(answerOptions(voiceOnly: false), mediaStream: camera);
      }),
    );
  }

  // ---- События звонка ----

  /// У нашего звонка появился поток: собеседника (его картинка) или наш. Чужие звонки (уже завершённые,
  /// отклонённые «занято») сюда не доходят — их отсеивает движок.
  void onStream(sip.Call sipCall, sip.CallState state) {
    final stream = state.stream;
    if (stream == null) return;
    if (state.originator == sip.Originator.remote) {
      _remote[sipCall.id] = stream;
      _revision.value++;
    }
    if (state.originator == sip.Originator.local) {
      _local[sipCall.id] = stream;
      _dropForeignVideo(sipCall, stream);
    }
  }

  /// Убирает из нашего потока [stream] видеодорожки, которые открыли не мы.
  ///
  /// Их открывает сама библиотека. На любое повторное согласование от АТС (re-INVITE или UPDATE), в описании
  /// которого есть видеочасть — даже отклонённая, с портом 0, — она включает камеру и дописывает её дорожку
  /// в наш поток и в соединение (rtc_session.dart, _processInDialogSdpOffer(): `upgradeToVideo`). Спросить нас
  /// она не даёт: это делается до события о повторном согласовании, а для UPDATE события нет вовсе. Так камера
  /// включалась бы в обычном разговоре (звонок с видео приняли звуком, АТС позже прислала re-INVITE),
  /// а в видеозвонке при удержании со стороны собеседника появлялась бы вторая камера.
  ///
  /// Убираем в двух местах — что наступит раньше:
  ///  - при событии о повторном согласовании ([onReinvite]) — до того, как мы ответим АТС «да»;
  ///  - при событии о нашем потоке ([onStream]): библиотека присылает его, дописав дорожку, но с опозданием
  ///    на 0,1 с (см. SipEngine._onCallState, STREAM) — уже после события о повторном согласовании.
  ///    Для UPDATE это единственный сигнал.
  /// Дорожку сначала гасим (кадры перестают уходить сразу), потом вынимаем из потока — чтобы библиотека больше
  /// её не включала (_setLocalMediaStatus() трогает только дорожки потока), — и останавливаем: камера гаснет.
  /// Свои дорожки узнаём по списку, запомненному при открытии камеры ([SipCameras.videoTracksOf]); у звонка
  /// без видео своих нет.
  ///
  /// Чего отсюда не исправить (нужна правка самой библиотеки — не открывать камеру без спроса, а спрашивать
  /// приложение или следовать отметке «видео в этом звонке не нужно»):
  ///  - камера всё же включается на время обработки предложения АТС (для UPDATE — ещё и на 0,1 с после неё);
  ///  - отправитель этой дорожки в соединении остаётся (убрать его можно только новым согласованием), поэтому
  ///    в нашем ответе АТС видеочасть значится «шлю», хотя кадров нет;
  ///  - вместе с камерой библиотека второй раз открывает микрофон и эту дорожку звука нигде не сохраняет
  ///    (getUserMedia с `audio: true`) — остановить её некому до конца звонка;
  ///  - если камера занята (наш же видеозвонок) и открыть её второй раз не вышло, ошибка вылетает из
  ///    _receiveReinvite() наружу, и на re-INVITE библиотека не отвечает вовсе.
  void _dropForeignVideo(sip.Call sipCall, rtc.MediaStream stream) {
    final own = _cameras.videoTracksOf(sipCall.id);
    try {
      for (final track in [...stream.getVideoTracks()]) {
        if (own.any((mine) => identical(mine, track) || (mine.id != null && mine.id == track.id))) continue;
        track.enabled = false;
        unawaited(
          stream.removeTrack(track).catchError((Object e, StackTrace stack) {
            diagnosticsLog.error('SipVideo.dropForeignVideo', e, stack: stack, text: 'чужая дорожка не убрана');
          }),
        );
        unawaited(
          track.stop().catchError((Object e, StackTrace stack) {
            diagnosticsLog.error('SipVideo.dropForeignVideo', e, stack: stack, text: 'чужая дорожка не остановлена');
          }),
        );
      }
    } catch (e, stack) {
      diagnosticsLog.error('SipVideo.dropForeignVideo', e, stack: stack, text: 'чужая камера не убрана из потока');
      // Поток уже закрыт (звонок кончился) — убирать нечего.
    }
  }

  /// Текущий звонок [sipCall] соединён окончательно.
  void onConfirmed(sip.Call sipCall) {
    final c = call.value;
    if (c == null || !c.video) return;
    if (c.incoming) {
      // Входящий видеозвонок, на который мы ответили: звук из трубки сразу уводим в динамик.
      if (c.route == AudioKind.earpiece) speakerOn();
    } else {
      // Наш видеовызов подтверждён: теперь известно, приняла ли другая сторона видео.
      unawaited(_settle(sipCall));
    }
  }

  /// АТС посреди разговора заново договаривается о звуке и видео (например, убирает видео, когда собеседник
  /// ответил обычным звонком). Библиотека новое предложение уже применила и ждёт только нашего «да»;
  /// без него АТС осталась бы без ответа и могла бы оборвать разговор.
  void onReinvite(sip.ReInvite event) {
    // Если в предложении было видео, библиотека к этому моменту уже открыла камеру и дописала её в наш поток —
    // убираем её сразу, не дожидаясь запоздалого события о потоке. О каком звонке речь, библиотека не говорит,
    // поэтому смотрим все: свои дорожки при этом не трогаются.
    for (final sipCall in calls()) {
      final stream = _local[sipCall.id];
      if (stream != null) _dropForeignVideo(sipCall, stream);
    }
    final accept = event.accept;
    if (accept == null) return;
    unawaited(
      accept(<String, dynamic>{}).then(
        (_) {
          if (_closed) return;
          // О каком из звонков шла речь, библиотека не говорит — сверяем все наши видеозвонки.
          for (final sipCall in calls()) {
            if (slotOf(sipCall)?.value?.video ?? false) unawaited(_settle(sipCall, first: false));
          }
        },
        onError: (Object e, StackTrace stack) {
          diagnosticsLog.error('SipVideo.onReinvite', e, stack: stack, text: 'ответ на новое согласование не ушёл');
        },
      ),
    );
  }

  /// После ответа на наш видеовызов: приняла ли другая сторона видео. Если нет — это обычный разговор:
  /// убираем пометку «видео» и выключаем камеру (иначе она оставалась бы занятой до конца звонка).
  ///
  /// То же — после повторного согласования посреди разговора ([first] = false): АТС могла убрать видео.
  Future<void> _settle(sip.Call sipCall, {bool first = true}) async {
    var accepted = false;
    try {
      final answer = await sipCall.peerConnection?.getRemoteDescription();
      // Посреди разговора видео «никуда» — это удержание со стороны собеседника, а не отказ (см. sdpAcceptsVideo).
      accepted = sdpAcceptsVideo(answer?.sdp ?? '', midCall: !first);
    } catch (e, stack) {
      diagnosticsLog.error('SipVideo.settle', e, stack: stack, text: 'ответ АТС о видео не прочитан');
      // Ответ прочитать не удалось — считаем, что видео нет: лишняя включённая камера хуже.
    }
    if (_closed) return;
    if (accepted) {
      // В видеозвонке телефон держат перед собой — звук из трубки сразу уводим в динамик.
      if (first && identical(slotOf(sipCall), call) && call.value?.route == AudioKind.earpiece) speakerOn();
      return;
    }
    for (final track in _cameras.videoTracksOf(sipCall.id)) {
      try {
        await track.stop();
      } catch (e, stack) {
        diagnosticsLog.error('SipVideo.settle', e, stack: stack, text: 'камера не остановлена');
        // Камера уже остановлена.
      }
    }
    if (_closed) return;
    final slot = slotOf(sipCall);
    final info = slot?.value;
    if (slot != null && info != null && info.video) slot.value = info.copyWith(video: false, camera: false);
  }

  /// Движок закрывают: камеры закрываем, запоздавшие итоги больше ничего не меняют.
  void close() {
    _closed = true;
    _answered.clear();
    _remote.clear();
    _local.clear();
    _cameras.closeAll();
  }
}

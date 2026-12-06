import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;

import '../../core/diagnostics/diagnostics_log.dart';

/// Камеры видеозвонков.
///
/// Камеру открываем сами, а не отдаём библиотеке звонков: так движок может выключить её,
/// если видео не приняли, и закрыть после звонка (библиотека поток, полученный извне, сама не закрывает).
class SipCameras {
  SipCameras({required this.revision, this._capture});

  /// Меняется, когда у звонка появляется или пропадает своя картинка ([CallEngine.videoRevision]).
  final ValueNotifier<int> revision;

  /// Подделка камеры для тестов; null — настоящая камера телефона. К настоящей обращаемся только
  /// в момент открытия: само обращение уже будит звуковую часть телефона, до звонка это ни к чему.
  final Future<rtc.MediaStream> Function(Map<String, dynamic> constraints)? _capture;

  /// Камера, открытая для звонка, который библиотека звонков ещё не создала (или на который ещё не ответили),
  /// и для кого её открывали. Хозяина помним, чтобы камеру одного вызова не забрал и не закрыл другой:
  /// человек мог отменить вызов и сразу начать новый.
  rtc.MediaStream? _pending;
  Object? _pendingOwner;

  /// Для кого камеру просили открыть в последний раз. Открытие занимает время, и два открытия могут
  /// завершиться не в том порядке, в каком начались, — нужна только камера последнего просившего.
  Object? _latest;

  /// Камеры идущих видеозвонков (id звонка → поток).
  final Map<String?, rtc.MediaStream> _byCall = {};

  /// Видеодорожки этих камер, какими мы их открыли (id звонка → дорожки). Запоминаем отдельно от потока:
  /// библиотека звонков может сама дописать в наш поток ещё одну видеодорожку (rtc_session.dart,
  /// _processInDialogSdpOffer(): `_localMediaStream?.addTrack(track)`), и по одному потоку свою дорожку
  /// от чужой уже не отличить.
  final Map<String?, List<rtc.MediaStreamTrack>> _tracks = {};

  /// Открывает микрофон и камеру для видеозвонка; [owner] — для кого (любая метка, по которой его потом узнают).
  /// null — камеры нет или к ней не дали доступ.
  Future<rtc.MediaStream?> open(Object owner) async {
    _latest = owner;
    // Прежняя открытая камера так и не понадобилась (её вызов не появился) — закрываем её до открытия новой:
    // иначе она осталась бы включённой, а на части телефонов вторая камера при занятой первой не откроется.
    await _closePending();
    try {
      final capture = _capture ?? rtc.navigator.mediaDevices.getUserMedia;
      final stream = await capture(<String, dynamic>{
        'audio': true,
        'video': <String, dynamic>{
          'facingMode': 'user',
          'width': <String, dynamic>{'ideal': 640},
          'height': <String, dynamic>{'ideal': 480},
        },
      });
      // Пока открывали, камеру попросили уже для другого вызова (этот отменили и начали новый). Эта камера
      // больше никому не нужна — закрываем её саму, а камеру нового вызова не трогаем, даже если она открылась
      // раньше: иначе новый вызов ушёл бы с закрытой камерой.
      if (_latest != owner) {
        await _close(stream);
        return null;
      }
      await _closePending();
      _pending = stream;
      _pendingOwner = owner;
      return stream;
    } catch (e, stack) {
      diagnosticsLog.error('SipCameras.open', e, stack: stack, text: 'камера не открылась');
      return null;
    }
  }

  /// Библиотека создала вызов (или мы ответили на звонок) — камера, открытая для [owner], теперь принадлежит
  /// звонку [id].
  void adopt(Object owner, String? id) {
    final stream = _pending;
    if (stream == null || _pendingOwner != owner) return;
    _pending = null;
    _pendingOwner = null;
    _byCall[id] = stream;
    _tracks[id] = _videoOf(stream);
    revision.value++;
  }

  List<rtc.MediaStreamTrack> _videoOf(rtc.MediaStream stream) {
    try {
      return [...stream.getVideoTracks()];
    } catch (e, stack) {
      diagnosticsLog.error('SipCameras.videoOf', e, stack: stack, text: 'дорожки камеры не прочитаны');
      // Поток уже закрыт.
      return const [];
    }
  }

  /// Вызов так и не появился — закрываем камеру, открытую для [owner] (чужую не трогаем).
  void releasePending(Object owner) {
    if (_pendingOwner == owner) unawaited(_closePending());
  }

  Future<void> _closePending() {
    final stream = _pending;
    _pending = null;
    _pendingOwner = null;
    return _close(stream);
  }

  /// Звонок закончился — закрываем его камеру.
  void release(String? id) {
    final stream = _byCall.remove(id);
    _tracks.remove(id);
    if (stream == null) return;
    revision.value++;
    unawaited(_close(stream));
  }

  /// Движок закрывают: закрываем все камеры, никого об этом не извещая.
  void closeAll() {
    unawaited(_closePending());
    for (final stream in _byCall.values.toList()) {
      unawaited(_close(stream));
    }
    _byCall.clear();
    _tracks.clear();
  }

  /// Поток камеры звонка; null — у звонка её нет.
  rtc.MediaStream? streamOf(String? id) => _byCall[id];

  /// Видеодорожки камеры звонка — те, что открыли мы (пусто, если камеры нет).
  List<rtc.MediaStreamTrack> videoTracksOf(String? id) => _tracks[id] ?? const [];

  /// «Глушит» только что отданную звонку камеру: её выключили раньше, чем библиотека звонков получила поток,
  /// и сама она к новому потоку эту отметку не применит (см. muteNewStream в sip_call_ops.dart). Камеру
  /// не закрываем: так её можно включить снова без нового согласования с АТС.
  ///
  /// Дальше, пока идёт звонок, дорожку включает и выключает только библиотека (SipVideo.setCamera): если бы мы
  /// выключали её здесь сами, библиотека об этом не знала бы и включила бы камеру обратно при первом же
  /// удержании или нажатии «Микрофон».
  void muteFresh(String? id) {
    for (final track in videoTracksOf(id)) {
      track.enabled = false;
    }
  }

  /// Переключает камеру звонка: передняя или задняя.
  void switchFacing(String? id) {
    final tracks = videoTracksOf(id);
    if (tracks.isEmpty) return;
    unawaited(
      rtc.Helper.switchCamera(tracks.first).then<void>((_) {}).catchError((Object e, StackTrace stack) {
        diagnosticsLog.error('SipCameras.switchFacing', e, stack: stack, text: 'камера не переключилась');
      }),
    );
  }

  Future<void> _close(rtc.MediaStream? stream) async {
    if (stream == null) return;
    try {
      for (final track in stream.getTracks()) {
        await track.stop();
      }
      await stream.dispose();
    } catch (e, stack) {
      diagnosticsLog.error('SipCameras.close', e, stack: stack, text: 'камера не закрылась');
      // Поток уже закрыт.
    }
  }
}

import 'dart:async';

import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:sip_ua/sip_ua.dart' as sip;

import '../../core/diagnostics/diagnostics_log.dart';
import '../models/call_failure.dart';
import 'sip_video.dart';

/// Чей исходящий вызов создала библиотека ([SipDialer.claim]).
enum DialClaim {
  /// Наш вызов, которого ещё ждут: он становится текущим звонком.
  awaited,

  /// Наш вызов, который человек отменил, пока библиотека его создавала, — снять.
  cancelled,

  /// Не наш: библиотека начала его сама, по REFER от АТС, — снять (см. SipEngine._onNewCall).
  foreign,
}

/// Начало исходящего вызова: открыть камеру (если это видеовызов), попросить библиотеку звонков начать вызов
/// и дождаться, пока она его создаст.
///
/// Между просьбой и появлением звонка проходит время (открывается камера, библиотека готовит звук), и человек
/// успевает вызов отменить или даже набрать следующий. Поэтому каждый вызов получает свою метку: она уезжает
/// в данные будущей сессии, и по ней видно, ждут ли ещё этот вызов. Счётчик отмен здесь не годится: если
/// библиотека так и не создаст отменённый вызов, счётчик снял бы вместо него следующий, настоящий.
class SipDialer {
  SipDialer({required this._video, required this.start, required this.failed});

  /// Камеры видеовызовов: здесь её открываем, а потом отдаём звонку или закрываем.
  final SipVideo _video;

  /// Просит библиотеку начать вызов (SipConnection.call); false — соединения с сервером нет.
  final Future<bool> Function(String target, {rtc.MediaStream? camera, required Map<String, dynamic> data}) start;

  /// Вызов, которого ещё ждали, так и не начался: пора убрать его экран и сказать человеку почему.
  final void Function(CallFailure reason) failed;

  /// Под этим именем метка вызова лежит в данных сессии sip_ua.
  static const _key = 'sadoDial';

  /// Последняя выданная метка.
  int _last = 0;

  /// Метка вызова, который мы начали и чьей сессии ещё ждём от sip_ua; null — такого вызова нет (не звонили,
  /// сессия уже появилась или человек отменил вызов).
  int? _awaited;

  /// Сколько ждать, пока библиотека создаст вызов, который согласилась начать. Между её «начала» и появлением
  /// вызова она только создаёт у себя соединение для звука (rtc_session.dart, connect(): _createRTCConnection) —
  /// это доли секунды, сеть тут ещё не участвует. Если этот шаг срывается или зависает, библиотека не сообщает
  /// ничего: её собственные сроки (ответ сервера — 32 с, «не отвечают» — 60 с) отсчитываются уже у созданного
  /// вызова. Без своего срока экран вызова висел бы до ручного «Завершить», а входящие получали бы «занято».
  static const _timeout = Duration(seconds: 10);

  /// Срок ожидания вызова [_awaited] (идёт с момента, когда библиотека согласилась его начать).
  Timer? _deadline;

  /// Движок закрыт: звонить уже незачем.
  bool _closed = false;

  /// Начинает вызов на [target]; [video] — со своей камерой. Сам звонок появится позже — см. [claim].
  void dial(String target, {bool video = false}) {
    final mark = ++_last;
    _awaited = mark;
    _deadline?.cancel();
    // Вызов не начался вовсе. Если его к этому времени отменили (или набрали следующий), молчим: экран на месте
    // уже чужой, а человеку незачем узнавать о сбое вызова, от которого он сам отказался.
    void notStarted(CallFailure reason) {
      if (_closed || _awaited != mark) return;
      _stopWaiting();
      _video.releasePending(mark);
      failed(reason);
    }

    unawaited(
      _video
          .openCamera(mark, wanted: video)
          .then<bool>((camera) {
            // Пока открывалась камера, вызов отменили (или закрыли движок) — не звоним вовсе, а камеру закрываем
            // сразу: иначе она горела бы, пока библиотека не создаст вызов, который мы тут же снимем.
            if (_closed || _awaited != mark) {
              _video.releasePending(mark);
              return true;
            }
            // Камеры нет или к ней не дали доступ — звоним как обычно, со звуком.
            if (video && camera == null) _video.withoutCamera();
            return start(target, camera: camera, data: <String, dynamic>{_key: mark});
          })
          .then((started) {
            if (!started) return notStarted(CallFailure.offline);
            // Библиотека согласилась — ждём сам вызов, но не вечно.
            if (!_closed && _awaited == mark) _deadline = Timer(_timeout, () => notStarted(CallFailure.other));
          })
          .catchError((Object e, StackTrace stack) {
            diagnosticsLog.error('SipDialer.dial', e, stack: stack, text: 'вызов не начался');
            notStarted(CallFailure.other);
          }),
    );
  }

  /// Человек отменил вызов раньше, чем библиотека его создала: больше его не ждём (когда появится — снимем,
  /// см. [claim]), а камеру закрываем сразу.
  void cancel() {
    final mark = _awaited;
    if (mark == null) return;
    _stopWaiting();
    _video.releasePending(mark);
  }

  /// Вызова больше не ждём: он появился, не начался или его отменили.
  void _stopWaiting() {
    _awaited = null;
    _deadline?.cancel();
    _deadline = null;
  }

  /// Библиотека создала исходящий вызов [sipCall] — чей он. Если это наш вызов, которого ещё ждут, открытая
  /// для него камера теперь принадлежит ему.
  DialClaim claim(sip.Call sipCall) {
    final mark = _markOf(sipCall);
    if (mark == null) return DialClaim.foreign;
    if (mark != _awaited) {
      _video.releasePending(mark);
      return DialClaim.cancelled;
    }
    _stopWaiting();
    _video.adopt(mark, sipCall.id);
    return DialClaim.awaited;
  }

  /// Метка нашего вызова в сессии звонка; null — звонок начали не мы.
  int? _markOf(sip.Call sipCall) {
    try {
      final mark = sipCall.session.data?[_key];
      return mark is int ? mark : null;
    } catch (e, stack) {
      diagnosticsLog.error('SipDialer.markOf', e, stack: stack, text: 'метка вызова не прочитана');
      return null;
    }
  }

  /// Движок закрывают: то, что ещё не успело начаться, уже не начнётся.
  void close() {
    _closed = true;
    _deadline?.cancel();
  }
}

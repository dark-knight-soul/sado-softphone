import 'dart:async';

import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:sip_ua/sip_ua.dart' as sip;
// Событий самой сессии sip_ua наружу не отдаёт. Версия пакета закреплена.
// ignore: implementation_imports
import 'package:sip_ua/src/event_manager/event_manager.dart' show EventCallEnded, EventCallFailed, EventStream;
// ignore: implementation_imports
import 'package:sip_ua/src/event_manager/internal_events.dart' show EventPeerConnection;

import '../../core/diagnostics/diagnostics_log.dart';
import 'sip_call_ops.dart';

/// Следит, чтобы с концом звонка закрывались его микрофон, камера и соединение WebRTC.
///
/// Библиотека закрывает их не всегда, а незакрытый микрофон — это прослушка: экрана звонка уже нет, а он включён.
///  - АТС ответила на вызов, но её описание звонка негодное: _acceptAndTerminate() (rtc_session.dart) помечает сессию
///    завершённой раньше, чем _failed() зовёт _close(), а тот завершённую сессию не трогает;
///  - поток открылся, когда звонок уже сняли (REFER, отмена, «Завершить» сразу после «Ответить»): там же, answer()
///    и _sendInitialRequest() бросают ошибку раньше, чем запомнят поток;
///  - terminate() сорвался (АТС ответила, а разговор библиотека завести не смогла): события о конце не будет вовсе.
///
/// Поэтому закрываем сами по событиям самой сессии: до обычных слушателей доходит не всё. Закрыть второй раз то, что
/// библиотека уже закрыла, безвредно: часть WebRTC на телефоне такой просьбы просто не находит, к чему отнести.
class SipMedia {
  final _watched = <sip.Call, _Watched>{};

  /// Держит ли ещё микрофон или соединение звонок библиотеки с номером [id].
  bool holds(String id) => _watched.keys.any((c) => c.session.id == id);

  /// Сколько ждать от библиотеки конца звонка после [end]. Она сообщает о нём сразу, ответа АТС не дожидаясь.
  static const endTimeout = Duration(seconds: 2);

  /// Библиотека создала звонок [sipCall]. Звать один раз, раньше всех остальных действий с ним.
  void watch(sip.Call sipCall) {
    final watched = _watched[sipCall] = _Watched();
    final session = sipCall.session;
    session.on(EventStream(), (EventStream event) {
      final stream = event.stream;
      if (stream == null || event.originator != sip.Originator.local) return;
      watched.streams.add(stream);
      // Звонка уже нет — закрыть этот поток больше некому.
      if (watched.released || session.isEnded()) _closeStreams(watched);
    });
    // То же с соединением: пока библиотека его создавала, звонок могли снять.
    session.on(EventPeerConnection(null), (EventPeerConnection _) {
      if (watched.released || session.isEnded()) _closeConnection(sipCall);
    });
    session.on(EventCallFailed(), (EventCallFailed _) => release(sipCall));
    session.on(EventCallEnded(), (EventCallEnded _) => release(sipCall));
  }

  /// Завершает звонок ([endCall]). Если библиотека за [endTimeout] так и не сообщила о конце, закрываем всё сами
  /// и зовём [stuck] — убрать звонок с экрана.
  void end(sip.Call sipCall, {Map<String, dynamic>? options, required void Function() stuck}) {
    endCall(sipCall, options);
    if (sipCall.session.isEnded()) return release(sipCall);
    // Повторное нажатие «Завершить» срок не отодвигает.
    _watched[sipCall]?.timer ??= Timer(endTimeout, () {
      diagnosticsLog.error(
        'SipMedia.end',
        'нет события о конце',
        text: 'библиотека не завершила звонок, закрываем сами',
      );
      release(sipCall);
      // Иначе библиотека при остановке завершала бы его снова — с той же ошибкой.
      final session = sipCall.session;
      session.ua.destroyRTCSession(session);
      stuck();
    });
  }

  /// Звонка больше нет: закрываем всё, что он держал.
  void release(sip.Call sipCall) {
    final watched = _watched.remove(sipCall);
    if (watched == null) return;
    watched.released = true;
    watched.timer?.cancel();
    _closeStreams(watched);
    _closeConnection(sipCall);
  }

  static void _closeConnection(sip.Call sipCall) {
    // Берём его сейчас: библиотека, закрыв соединение, о нём забывает.
    final connection = sipCall.peerConnection;
    if (connection == null) return;
    unawaited(_quietly(connection.close).then((_) => _quietly(connection.dispose)));
  }

  /// Подключение остановлено или движок закрыт: звонков не осталось.
  void releaseAll() => _watched.keys.toList().forEach(release);

  static void _closeStreams(_Watched watched) {
    for (final stream in watched.streams) {
      unawaited(_closeStream(stream));
    }
    watched.streams.clear();
  }

  static Future<void> _closeStream(rtc.MediaStream stream) async {
    for (final track in [...stream.getTracks()]) {
      await _quietly(track.stop);
    }
    await _quietly(stream.dispose);
  }

  /// Сбой на одном шаге не должен помешать остальным: иначе микрофон остался бы включён.
  static Future<void> _quietly(Future<void> Function() step) async {
    try {
      await step();
    } catch (e, stack) {
      diagnosticsLog.error('SipMedia.close', e, stack: stack, text: 'микрофон или соединение звонка не закрылись');
    }
  }
}

class _Watched {
  /// Наши потоки (микрофон, камера), которые получила библиотека.
  final streams = <rtc.MediaStream>[];

  /// Ждём от библиотеки конца звонка ([SipMedia.end]).
  Timer? timer;

  bool released = false;
}

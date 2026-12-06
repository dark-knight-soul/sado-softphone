import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;

import '../../core/diagnostics/diagnostics_log.dart';

/// Картинка одного видеопотока (собеседник или своя камера). Сам заводит и закрывает «экран» для видео,
/// поэтому его можно просто вставить в дерево и убрать.
class StreamVideo extends StatefulWidget {
  const StreamVideo({super.key, required this.stream, this.mirror = false});

  final rtc.MediaStream stream;

  /// Зеркально — для своей передней камеры, чтобы человек видел себя как в зеркале.
  final bool mirror;

  @override
  State<StreamVideo> createState() => _StreamVideoState();
}

class _StreamVideoState extends State<StreamVideo> {
  final _renderer = rtc.RTCVideoRenderer();
  bool _ready = false;

  /// Когда телефон закончит заводить «экран» для видео (удачно или нет).
  late final Future<void> _initialized;

  @override
  void initState() {
    super.initState();
    _initialized = _renderer
        .initialize()
        .then((_) {
          if (!mounted) return;
          _renderer.srcObject = widget.stream;
          setState(() => _ready = true);
        })
        .catchError((Object e, StackTrace stack) {
          diagnosticsLog.error('StreamVideo.initState', e, stack: stack, text: 'экран для видео не заведён');
          // Телефон не дал «экран» для видео — остаётся пустое место, разговор продолжается.
        });
  }

  @override
  void didUpdateWidget(StreamVideo old) {
    super.didUpdateWidget(old);
    if (_ready && !identical(old.stream, widget.stream)) _renderer.srcObject = widget.stream;
  }

  @override
  void dispose() {
    if (_ready) _renderer.srcObject = null;
    // Закрываем «экран» только после того, как телефон его завёл. Если картинку убрали раньше, закрывать ещё
    // нечего (номера «экрана» пока нет), и закрытие прошло бы впустую: «экран» появился бы позже и остался бы
    // незакрытым до конца работы приложения.
    unawaited(
      _initialized.whenComplete(
        () => _renderer.dispose().catchError((Object e, StackTrace stack) {
          diagnosticsLog.error('StreamVideo.dispose', e, stack: stack, text: 'экран для видео не закрыт');
        }),
      ),
    );
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) return const SizedBox.expand();
    return rtc.RTCVideoView(
      _renderer,
      mirror: widget.mirror,
      objectFit: rtc.RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
    );
  }
}

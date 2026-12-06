import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../session/engine_provider.dart';

/// Видеокартинка идущего звонка — всё, что экрану видеозвонка нужно от движка звонков, и ничего сверх того.
@immutable
class VideoPicture {
  const VideoPicture({required this.revision, required this.build});

  /// Номер «версии» картинки. Меняется, когда изображение нужно построить заново: появилось или пропало
  /// видео собеседника, включили или сменили камеру.
  final ValueListenable<int> revision;

  /// Строит изображение: своё ([local]) или собеседника. Вызывать заново при каждой смене [revision].
  final Widget Function({required bool local}) build;
}

/// Видеокартинка текущей учётной записи; null — движка нет (человек вышел из учётной записи).
///
/// Экран видеозвонка берёт картинку отсюда, а не из движка напрямую: так по строкам `import` видно, что
/// экрану от движка нужно только изображение.
final videoPictureProvider = Provider<VideoPicture?>((ref) {
  final engine = ref.watch(engineProvider);
  if (engine == null) return null;
  return VideoPicture(revision: engine.videoRevision, build: engine.buildVideo);
});

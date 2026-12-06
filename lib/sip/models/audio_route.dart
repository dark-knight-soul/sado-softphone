import 'package:flutter/foundation.dart';

/// Куда может идти звук разговора.
enum AudioKind { earpiece, speaker, bluetooth, wired }

/// Одно из доступных устройств вывода звука.
@immutable
class AudioRoute {
  const AudioRoute(this.kind, [this.label]);

  final AudioKind kind;

  /// Название от телефона (например, имя Bluetooth-гарнитуры); null — названия нет.
  final String? label;

  @override
  bool operator ==(Object other) => other is AudioRoute && other.kind == kind && other.label == label;

  @override
  int get hashCode => Object.hash(kind, label);

  @override
  String toString() => 'AudioRoute(${kind.name}${label == null ? '' : ', $label'})';
}

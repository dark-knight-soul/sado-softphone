import 'package:flutter/foundation.dart';

import 'audio_route.dart';

enum CallPhase { incoming, outgoing, active }

@immutable
class CallInfo {
  const CallInfo({
    required this.phase,
    required this.number,
    required this.incoming,
    this.name,
    this.since,
    this.muted = false,
    this.route = AudioKind.earpiece,
    this.held = false,
    this.secure = false,
    this.video = false,
    this.camera = false,
    this.id = 0,
  });

  /// Номер звонка внутри движка: отличает два одновременных звонка друг от друга
  /// (по нему, например, история понимает, какой из них закончился). Не меняется за всю жизнь звонка.
  final int id;

  final CallPhase phase;
  final String number;

  /// Звонок пришёл нам (а не мы звоним). Не меняется, когда входящий становится разговором.
  final bool incoming;
  final String? name;

  /// Когда начался разговор (для таймера); null, пока идёт вызов.
  final DateTime? since;
  final bool muted;
  final bool held;

  /// Куда сейчас идёт звук.
  final AudioKind route;

  /// Включена ли громкая связь (звук идёт в динамик). Остальное — в [route].
  bool get speaker => route == AudioKind.speaker;

  /// Звонок зашифрован целиком. Надпись «Защищённый звонок» показываем только при true.
  final bool secure;

  /// Звонок с видео. У исходящего — с момента вызова (мы видео предложили); если собеседник или АТС
  /// видео не приняли, после ответа становится false, и это обычный разговор.
  final bool video;

  /// Включена ли наша камера (имеет смысл только в звонке с видео).
  final bool camera;

  /// Тот же звонок, но с именем (подставляется из контактов).
  CallInfo withName(String? value) => CallInfo(
    phase: phase,
    number: number,
    incoming: incoming,
    name: value,
    since: since,
    muted: muted,
    route: route,
    held: held,
    secure: secure,
    video: video,
    camera: camera,
    id: id,
  );

  /// [speaker] — короткий путь для «громкая связь вкл/выкл»: сводится к [route]. Если заданы оба, главнее [speaker]:
  /// true — динамик, false — трубка, а переданный [route] не учитывается.
  CallInfo copyWith({
    CallPhase? phase,
    DateTime? since,
    bool? muted,
    bool? speaker,
    bool? held,
    AudioKind? route,
    bool? video,
    bool? camera,
  }) => CallInfo(
    phase: phase ?? this.phase,
    number: number,
    incoming: incoming,
    name: name,
    since: since ?? this.since,
    muted: muted ?? this.muted,
    route: speaker != null ? (speaker ? AudioKind.speaker : AudioKind.earpiece) : (route ?? this.route),
    held: held ?? this.held,
    secure: secure,
    video: video ?? this.video,
    camera: camera ?? this.camera,
    id: id,
  );

  @override
  bool operator ==(Object other) =>
      other is CallInfo &&
      other.phase == phase &&
      other.number == number &&
      other.incoming == incoming &&
      other.name == name &&
      other.since == since &&
      other.muted == muted &&
      other.route == route &&
      other.held == held &&
      other.video == video &&
      other.camera == camera &&
      other.secure == secure &&
      other.id == id;

  @override
  int get hashCode => Object.hash(phase, number, incoming, name, since, muted, route, held, secure, video, camera, id);
}

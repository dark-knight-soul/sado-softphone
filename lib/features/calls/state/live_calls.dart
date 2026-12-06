import 'package:flutter/foundation.dart';

import '../../../sip/models/call_info.dart';

/// Звонки на один момент: текущий и второй разом.
@immutable
class LiveCalls {
  const LiveCalls({this.current, this.other});

  /// Текущий звонок — тот, с которым идёт разговор и к которому относятся кнопки экрана.
  final CallInfo? current;

  /// Второй звонок рядом с текущим: ожидает ответа или стоит на удержании.
  final CallInfo? other;

  bool get isEmpty => current == null && other == null;

  /// Оба звонка по порядку: сначала текущий, потом второй.
  List<CallInfo> get all => [?current, ?other];

  /// Есть ли среди них звонок с этим номером ([CallInfo.id]).
  bool has(int id) => current?.id == id || other?.id == id;

  @override
  bool operator ==(Object other) => other is LiveCalls && other.current == current && other.other == this.other;

  @override
  int get hashCode => Object.hash(current, other);
}

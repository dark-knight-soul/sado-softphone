import 'package:flutter/foundation.dart';

/// Состояние связи с АТС.
enum LinkState { offline, connecting, online, failed }

/// Почему связь не установилась.
enum LinkError {
  /// Сервер ответил, но номер или пароль не подошли.
  auth,

  /// До сервера не достучались.
  network,
  other,
}

@immutable
class LinkStatus {
  const LinkStatus(this.state, [this.error]);

  static const offline = LinkStatus(LinkState.offline);
  static const connecting = LinkStatus(LinkState.connecting);
  static const online = LinkStatus(LinkState.online);

  final LinkState state;
  final LinkError? error;

  bool get isOnline => state == LinkState.online;

  @override
  bool operator ==(Object other) => other is LinkStatus && other.state == state && other.error == error;

  @override
  int get hashCode => Object.hash(state, error);

  @override
  String toString() => 'LinkStatus(${state.name}${error == null ? '' : ', ${error!.name}'})';
}

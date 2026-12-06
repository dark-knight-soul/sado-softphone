import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'setup_link.dart';

/// Ссылка настройки, которую ещё не обработал экран. Пока не обработана — не null.
/// Пароль живёт здесь лишь до применения: экран входа переносит его в поле и сразу стирает запрос.
class SetupRequestController extends Notifier<SetupLink?> {
  @override
  SetupLink? build() => null;

  /// Принимает ссылку снаружи; недействительная просто не замечается.
  void request(String raw) {
    final link = parseSetupLink(raw);
    if (link != null) state = link;
  }

  /// Запрос выполнен (или отклонён) — забываем его вместе с паролем.
  void clear() => state = null;
}

final setupRequestProvider = NotifierProvider<SetupRequestController, SetupLink?>(SetupRequestController.new);

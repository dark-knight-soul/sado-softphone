import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../session/session_controller.dart';

/// Просят ли показать историю: человек нажал на уведомление о пропущенном. Вкладку открывает главный экран
/// (`app/home_shell.dart`) и сразу забывает просьбу.
class HistoryRequestController extends Notifier<bool> {
  @override
  bool build() => false;

  /// Без входа в учётную запись просьба отбрасывается: истории нет, и после входа она была бы уже некстати.
  void request() {
    if (ref.read(sessionProvider) == null) return;
    state = true;
  }

  /// Просьба выполнена — забываем её.
  void clear() => state = false;
}

final historyRequestProvider = NotifierProvider<HistoryRequestController, bool>(HistoryRequestController.new);

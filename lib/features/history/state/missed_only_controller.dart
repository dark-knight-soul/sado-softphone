import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../session/session_controller.dart';

/// Показывать в истории только пропущенные. Вынесено из экрана истории, потому что в «Материале»
/// фильтр стоит в общей верхней строке главного экрана, а не внутри самой истории.
class MissedOnlyController extends Notifier<bool> {
  @override
  bool build() {
    // Вышли из учётной записи или вошли в другую — фильтр начинается с «Все», как и поиск по контактам:
    // следующему человеку не должен достаться чужой выбор.
    ref.watch(sessionProvider.select((account) => account?.number));
    return false;
  }

  void set(bool value) => state = value;
}

final missedOnlyProvider = NotifierProvider<MissedOnlyController, bool>(MissedOnlyController.new);

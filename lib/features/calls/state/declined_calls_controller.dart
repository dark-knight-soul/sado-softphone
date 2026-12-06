import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../session/engine_provider.dart';

/// Входящие, которые человек отклонил сам, — их номера (`CallInfo.id`).
///
/// В истории такой звонок остаётся «пропущенным», но уведомлять о нём незачем: человек о нём и так знает.
/// Отмечает звонок тот, кто выполняет команду «Отклонить» (`CallController`); журнал звонков смотрит сюда,
/// когда звонок закончился.
class DeclinedCallsController extends Notifier<Set<int>> {
  @override
  Set<int> build() {
    // Другой движок (вход под другой учётной записью) нумерует звонки заново — прежние отметки не годятся.
    // До тех пор они копятся: это по одному числу на отклонённый звонок.
    ref.watch(engineProvider);
    return const {};
  }

  void add(int id) => state = {...state, id};
}

final declinedCallsProvider = NotifierProvider<DeclinedCallsController, Set<int>>(DeclinedCallsController.new);

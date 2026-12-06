import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../session/engine_provider.dart';
import '../../../sip/models/call_info.dart';

/// Последний входящий, который правило «Не беспокоить» отклонило, не показав человеку; null — таких не было.
///
/// Такой звонок не становится ни текущим, ни вторым, поэтому среди живых звонков его нет, и журнал звонков
/// узнаёт о нём отсюда — чтобы записать в историю как пропущенный. Сообщает сюда только тот, кто применяет
/// правило (`ShownCallsController`), и ровно один раз на звонок.
class DndRejectedController extends Notifier<CallInfo?> {
  @override
  CallInfo? build() {
    // Другой движок (вход под другой учётной записью) нумерует звонки заново — начинаем с чистого листа,
    // иначе его первый звонок мог бы совпасть с запомненным и остаться незамеченным.
    ref.watch(engineProvider);
    return null;
  }

  void report(CallInfo call) => state = call;
}

final dndRejectedProvider = NotifierProvider<DndRejectedController, CallInfo?>(DndRejectedController.new);

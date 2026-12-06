import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../sip/models/call_info.dart';
import 'shown_calls_controller.dart';

/// Второй звонок рядом с текущим: ожидает ответа ([CallPhase.incoming]) или на удержании; null — его нет.
/// Команды для него — у `CallController` (acceptOther, rejectOther, swap).
///
/// Своей логики здесь нет: это второй из звонков, которые видит человек ([shownCallsProvider]).
class OtherCallController extends Notifier<CallInfo?> {
  @override
  CallInfo? build() {
    ref.listen(shownCallsProvider.select((calls) => calls.other), (_, next) => state = next);
    return ref.read(shownCallsProvider).other;
  }
}

final otherCallProvider = NotifierProvider<OtherCallController, CallInfo?>(OtherCallController.new);

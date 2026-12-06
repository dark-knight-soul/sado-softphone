import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../sip/models/call_info.dart';
import 'call_controller.dart';

/// Нажата ли «Без звука» у текущего входящего. Сбрасывается, как только звонок перестаёт быть входящим.
class RingSilencedController extends Notifier<bool> {
  @override
  bool build() {
    ref.listen(callProvider, (_, next) {
      if (next?.phase != CallPhase.incoming) state = false;
    });
    return false;
  }

  void silence() => state = true;
}

final ringSilencedProvider = NotifierProvider<RingSilencedController, bool>(RingSilencedController.new);

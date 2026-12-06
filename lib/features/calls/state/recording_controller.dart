import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/pbx_features.dart';
import 'call_controller.dart';
import 'live_calls_controller.dart';
import 'pbx_features_controller.dart';

/// Какие разговоры сейчас записываются по кнопке — номера звонков ([CallInfo.id]).
///
/// Запись ведёт АТС: приложение лишь набирает во время разговора служебный код, который включает и выключает
/// её ([PbxFeatures.recordCode]). Сообщить приложению, идёт ли запись, АТС не может, поэтому состояние здесь —
/// это то, что нажал человек. Если АТС отказала (она даёт звуковой сигнал ошибки), пометка «идёт запись»
/// останется до следующего нажатия.
class RecordingController extends Notifier<Set<int>> {
  @override
  Set<int> build() {
    // Звонок закончился — его записи тоже конец. Смотрим на снимок живых звонков, а не на текущий и второй
    // по отдельности: пока два разговора меняются местами, один из них на миг не числится нигде.
    ref.listen(liveCallsProvider, (_, live) {
      final kept = state.where(live.has).toSet();
      if (kept.length != state.length) state = kept;
    });
    return const {};
  }

  /// Включить или выключить запись текущего разговора. Ничего не делает, если АТС не сообщила код записи
  /// (значит, этому номеру запись не разрешена или АТС её не умеет) или разговор ещё не соединён.
  void toggle() {
    final code = ref.read(pbxFeaturesProvider).recordCode;
    final call = ref.read(callProvider);
    if (code == null || call == null || call.since == null || call.held) return;
    ref.read(callProvider.notifier).sendDtmf(code);
    state = state.contains(call.id) ? ({...state}..remove(call.id)) : {...state, call.id};
  }
}

final recordingProvider = NotifierProvider<RecordingController, Set<int>>(RecordingController.new);

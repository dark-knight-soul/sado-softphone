import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/strings.dart';
import '../../../../core/theme/sado_style.dart';
import '../../../../core/widgets/recheck_on_resume.dart';
import '../../../../platform/phone_settings_provider.dart';

/// Строка про ограничение батареи: кнопка, пока оно не снято, и подтверждение, когда снято.
/// Без снятия ограничения телефон в глубоком сне отключает приложению сеть.
class BatteryRow extends ConsumerStatefulWidget {
  const BatteryRow({super.key});

  @override
  ConsumerState<BatteryRow> createState() => _BatteryRowState();
}

class _BatteryRowState extends ConsumerState<BatteryRow> with RecheckOnResume<BatteryRow> {
  bool? _unrestricted;

  // При открытии и когда человек вернулся из системного окна.
  @override
  Future<void> recheck() async {
    final value = await ref.read(phoneSettingsProvider).batteryUnrestricted();
    if (mounted) setState(() => _unrestricted = value);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final p = SadoStyle.of(context).palette;
    final unrestricted = _unrestricted;
    if (unrestricted == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
      child: unrestricted
          ? Padding(
              padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
              child: Text(s.batteryOk, style: TextStyle(fontSize: 13, color: p.success)),
            )
          : Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                key: const Key('settings.battery'),
                onPressed: () => ref.read(phoneSettingsProvider).askBatteryExemption(),
                child: Text(s.batteryAsk),
              ),
            ),
    );
  }
}

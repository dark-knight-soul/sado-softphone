import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/demo/demo_data.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/theme/sado_icons.dart';
import '../../../../core/theme/sado_style.dart';
import '../../../../core/widgets/avatar.dart';
import '../../../../core/widgets/list_group.dart';
import '../../../../core/widgets/section_label.dart';
import '../../../calls/state/call_controller.dart';
import 'setting_note.dart';

/// Раздел настроек «Демонстрация»: кнопка, которая показывает экран входящего звонка.
/// Виден только у учебной учётной записи.
class DemoSection extends ConsumerWidget {
  const DemoSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final p = SadoStyle.of(context).palette;
    final ic = SadoIcons.of(context);
    return SliverList.list(
      children: [
        SectionLabel(s.demo),
        ListGroup(
          children: [
            // Для озвучки экрана: строка — кнопка (на вид это понятно по стрелке справа).
            Semantics(
              button: true,
              child: InkWell(
                key: const Key('settings.demoIncoming'),
                onTap: () =>
                    ref.read(callProvider.notifier).simulateIncoming(number: demoCallerNumber, name: demoCallerName),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Row(
                    children: [
                      Avatar(icon: ic.ring),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(s.demoIncoming, style: TextStyle(fontSize: 16, color: p.text)),
                      ),
                      Icon(ic.chevron, color: p.muted),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        SettingNote(s.demoNote, padding: const EdgeInsets.fromLTRB(20, 12, 20, 0)),
      ],
    );
  }
}

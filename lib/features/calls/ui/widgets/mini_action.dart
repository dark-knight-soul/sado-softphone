import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/sado_style.dart';
import '../../../../core/widgets/round_icon_button.dart';

/// Маленькая круглая кнопка с подписью — такие стоят над ползунком ответа в стиле «Купертино».
/// Сам круг — общий `RoundIconButton`; здесь к нему добавлены подпись и «приглушение», когда нажать нельзя.
///
/// С `CallActionButton` не объединена нарочно: та подстраивается под стиль (форма и ширина кнопки, цвет подписи,
/// состояние «включено»), а эта во всех стилях одна — маленький круг 52 с белой подписью вплотную.
class MiniAction extends StatelessWidget {
  const MiniAction({super.key, required this.icon, required this.label, required this.palette, this.onTap});

  final IconData icon;
  final String label;
  final CallPalette palette;

  /// null — нажать нельзя, кнопка бледнеет.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    // Для озвучки экрана круг и подпись под ним — одна кнопка с названием (подпись стоит вне нажимаемого круга).
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: Opacity(
        opacity: onTap == null ? 0.45 : 1,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            RoundIconButton(
              icon: icon,
              size: 52,
              iconSize: 24,
              color: palette.surface,
              iconColor: palette.text,
              onTap: onTap,
            ),
            const SizedBox(height: 6),
            Text(label, style: TextStyle(fontSize: 12.5, color: palette.text)),
          ],
        ),
      ),
    );
  }
}

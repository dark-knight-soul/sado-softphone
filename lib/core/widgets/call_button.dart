import 'package:material_ui/material_ui.dart';

import '../theme/sado_style.dart';
import 'round_icon_button.dart';

/// Главная кнопка звонка: «Позвонить», «Принять», «Завершить».
/// В одних стилях круглая (подпись — под ней, если [showLabel]), в других широкая с подписью внутри.
class CallButton extends StatelessWidget {
  const CallButton({
    super.key,
    required this.icon,
    required this.label,
    required this.color,
    required this.onColor,
    required this.onTap,
    this.showLabel = false,
    this.labelColor,
    this.size = 68,
    this.tapHint,
  });

  final IconData icon;
  final String label;
  final Color color;
  final Color onColor;
  final VoidCallback? onTap;
  final bool showLabel;
  final Color? labelColor;
  final double size;

  /// Что сделает нажатие, если это не то, что написано на кнопке (озвучка скажет это заранее); null — как
  /// написано.
  final String? tapHint;

  @override
  Widget build(BuildContext context) {
    final style = SadoStyle.of(context);
    if (style.wideCallButton) {
      return ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 230),
        child: SizedBox(
          height: 58,
          width: double.infinity,
          child: Material(
            color: color,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(style.callButtonRadius)),
            clipBehavior: Clip.antiAlias,
            // Для озвучки экрана: это кнопка (название — подпись внутри).
            child: Semantics(
              button: true,
              enabled: onTap != null,
              onTapHint: tapHint,
              child: InkWell(
                onTap: onTap,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icon, color: onColor, size: 24),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: onColor,
                          fontSize: style.numberInSheet ? 17 : 16,
                          // В стиле «Материал» подпись на кнопке вызова не жирная.
                          fontWeight: style.numberInSheet ? FontWeight.w500 : FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }
    final button = RoundIconButton(
      icon: icon,
      size: size,
      iconSize: size * 0.44,
      color: color,
      iconColor: onColor,
      semanticLabel: label,
      tapHint: tapHint,
      onTap: onTap,
    );
    if (!showLabel) return button;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        button,
        const SizedBox(height: 8),
        // Озвучке подпись не читаем: название уже есть у самой кнопки, иначе оно прозвучало бы дважды.
        ExcludeSemantics(
          child: Text(label, style: TextStyle(fontSize: 13, color: labelColor ?? style.palette.muted)),
        ),
      ],
    );
  }
}

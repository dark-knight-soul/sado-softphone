import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/sado_style.dart';
import '../../../../core/widgets/round_icon_button.dart';

/// Кнопка действия во время звонка (микрофон, динамик и т. д.) с подписью.
/// Без [onTap] кнопка неактивна и выглядит бледнее — так честнее, чем кнопка, которая ничего не делает.
class CallActionButton extends StatelessWidget {
  const CallActionButton({
    super.key,
    required this.icon,
    required this.label,
    required this.palette,
    this.active = false,
    this.onTap,
    this.size = CallActionButton.defaultSize,
    this.width,
    this.toggles = false,
    this.semanticLabel,
  });

  static const defaultSize = 70.0;

  final IconData icon;
  final String label;
  final CallPalette palette;
  final bool active;
  final VoidCallback? onTap;

  /// Высота кнопки (у круглой — и ширина).
  final double size;

  /// Ширина кнопки-овала; null — по форме из стиля.
  final double? width;

  /// Кнопка-переключатель («Динамик», «Удержать»): озвучка экрана скажет, включена ли она ([active]).
  final bool toggles;

  /// Название для озвучки экрана, если подписи мало. Так кнопка микрофона говорит, что с ним сейчас:
  /// «Микрофон выключен», — а не одно слово «Микрофон». null — читается [label].
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final style = SadoStyle.of(context);
    final radius = style.actionRadius ?? (style.keyShape == KeyShape.rounded ? style.keyRadius + 2 : null);
    final ShapeBorder shape = radius != null
        ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius.clamp(0.0, size / 2)))
        : const CircleBorder();
    // У «плиток» кнопка шире, чем высота, — в духе Material Design.
    final buttonWidth = width ?? (style.actionRadius != null ? size * 1.24 : size);
    final enabled = onTap != null;
    // Для озвучки экрана значок и подпись под ним — одна кнопка с названием: без этого кнопка читалась
    // безымянной (подпись стоит вне нажимаемой области), а её состояние не сообщалось вовсе.
    return Semantics(
      button: true,
      enabled: enabled,
      label: semanticLabel ?? label,
      toggled: toggles ? active : null,
      onTap: onTap,
      excludeSemantics: true,
      child: Opacity(
        opacity: enabled ? 1 : 0.38,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            RoundIconButton(
              icon: icon,
              size: size,
              width: buttonWidth,
              iconSize: 28,
              shape: shape,
              color: active ? palette.accent : palette.surface,
              iconColor: active ? palette.onAccent : palette.text,
              onTap: onTap,
            ),
            const SizedBox(height: 8),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                // В стиле «Купертино» подписи под кнопками белые, в остальных стилях — приглушённые.
                color: style.callLayout == CallLayout.cupertino ? palette.text : palette.muted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

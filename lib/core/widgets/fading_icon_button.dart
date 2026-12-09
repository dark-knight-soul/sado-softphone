import 'package:material_ui/material_ui.dart';

import 'press_fade.dart';

/// Значок-кнопка без подложки, который плавно пропадает, когда он не нужен ([hidden]): тогда его не видно
/// и не нажать, но место за ним остаётся. Так сделаны «стереть» и «видеозвонок» у набранного номера.
///
/// Без стандартной «волны» Android: у кнопки нет своей подложки, и волна расплывалась серым пятном на соседние
/// клавиши. Вместо неё значок коротко приглушается и сжимается (см. [PressFade]).
class FadingIconButton extends StatelessWidget {
  const FadingIconButton({
    super.key,
    required this.icon,
    required this.iconSize,
    required this.color,
    required this.width,
    required this.height,
    required this.hidden,
    required this.onTap,
    this.onLongPress,
    this.longPressHint,
    this.semanticLabel,
  });

  final IconData icon;
  final double iconSize;
  final Color color;

  /// Размер нажимаемой области (значок стоит в её середине).
  final double width;
  final double height;

  /// Спрятать: кнопка прозрачна и не нажимается.
  final bool hidden;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  /// Что сделает долгое нажатие — для озвучки (на глаз этого не видно); null — без подсказки.
  final String? longPressHint;

  /// Что произнесёт озвучка экрана; null — значок без названия.
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final label = semanticLabel;
    final button = PressFade(
      onTap: onTap,
      onLongPress: onLongPress,
      child: SizedBox(
        width: width,
        height: height,
        child: Icon(icon, size: iconSize, color: color),
      ),
    );
    return IgnorePointer(
      ignoring: hidden,
      child: AnimatedOpacity(
        opacity: hidden ? 0 : 1,
        duration: const Duration(milliseconds: 120),
        // Для озвучки экрана: кнопка с названием. Спрятанную (прозрачную) озвучка не видит вовсе.
        child: label == null
            ? button
            : Semantics(button: true, label: label, onLongPressHint: longPressHint, child: button),
      ),
    );
  }
}

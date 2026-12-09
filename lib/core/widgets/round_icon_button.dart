import 'package:material_ui/material_ui.dart';

/// Значок на цветной подложке, который можно нажать: круг (или другая [shape]) с «волной» от нажатия.
/// Основа всех круглых кнопок приложения: «Позвонить» и «Завершить», кнопки разговора, кнопки поверх видео,
/// маленькие кнопки над ползунком ответа. Подписи, прозрачность и выбор цветов добавляет тот, кто её показывает.
class RoundIconButton extends StatelessWidget {
  const RoundIconButton({
    super.key,
    required this.icon,
    required this.size,
    required this.iconSize,
    required this.color,
    required this.iconColor,
    required this.onTap,
    this.width,
    this.shape = const CircleBorder(),
    this.semanticLabel,
    this.toggled,
    this.tapHint,
  });

  final IconData icon;

  /// Высота кнопки (у круглой — и ширина).
  final double size;
  final double iconSize;

  /// Цвет подложки и цвет значка.
  final Color color;
  final Color iconColor;

  /// null — нажать нельзя.
  final VoidCallback? onTap;

  /// Ширина, если кнопка не круглая; null — как высота.
  final double? width;
  final ShapeBorder shape;

  /// Что произнесёт озвучка экрана; null — значок без названия (название даёт подпись рядом).
  final String? semanticLabel;

  /// Для кнопки-переключателя с названием: включена ли она сейчас (озвучка скажет «включено» / «выключено»).
  /// null — обычная кнопка.
  final bool? toggled;

  /// Что сделает нажатие, если это не ясно из названия: озвучка скажет «Нажмите дважды, чтобы …».
  /// Работает вместе с [semanticLabel]; null — обычная подсказка.
  final String? tapHint;

  @override
  Widget build(BuildContext context) {
    final button = SizedBox(
      width: width ?? size,
      height: size,
      child: Material(
        color: color,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Icon(icon, size: iconSize, color: iconColor),
        ),
      ),
    );
    final label = semanticLabel;
    if (label == null) return button;
    // Для озвучки экрана: это кнопка с названием, а не безымянная картинка, которую можно нажать.
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: label,
      toggled: toggled,
      onTapHint: tapHint,
      child: button,
    );
  }
}

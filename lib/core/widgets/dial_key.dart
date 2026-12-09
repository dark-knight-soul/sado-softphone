import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/sado_style.dart';

/// Одна клавиша набора номера. Вид зависит от стиля.
class DialKey extends StatelessWidget {
  const DialKey({
    super.key,
    required this.label,
    required this.size,
    required this.onTap,
    this.onLongPress,
    this.longPressHint,
    this.letters,
    this.letters2,
    this.background,
    this.foreground,
  });

  /// Буквы под цифрами, как на телефонах. У «1», «*» и «#» букв нет.
  static const lettersOf = <String, String>{
    '2': 'ABC',
    '3': 'DEF',
    '4': 'GHI',
    '5': 'JKL',
    '6': 'MNO',
    '7': 'PQRS',
    '8': 'TUV',
    '9': 'WXYZ',
    '0': '+',
  };

  /// Русские буквы — второй строкой, когда приложение на русском.
  static const cyrillicOf = <String, String>{
    '2': 'АБВГ',
    '3': 'ДЕЁЖЗ',
    '4': 'ИЙКЛ',
    '5': 'МНОП',
    '6': 'РСТУ',
    '7': 'ФХЦЧ',
    '8': 'ШЩЪЫ',
    '9': 'ЬЭЮЯ',
  };

  final String label;
  final double size;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  /// Что сделает долгое нажатие — для озвучки («Нажмите дважды и удерживайте, чтобы …»); null — без подсказки.
  final String? longPressHint;

  /// Подпись под цифрой. null — стиль без букв; пустая строка — буквы есть, но не у этой клавиши
  /// (место под них всё равно оставляем, чтобы цифры стояли на одной линии).
  final String? letters;

  /// Вторая строка букв (русские); null — без неё.
  final String? letters2;

  /// Свои цвета — для клавиш на экране звонка, у которого отдельная палитра.
  final Color? background;
  final Color? foreground;

  /// Высота клавиши при данном размере: «плитки» ниже круга.
  static double heightFor(SadoStyle style, double size) => style.keyShape == KeyShape.rounded ? size * 0.86 : size;

  /// Ширина клавиши: по пропорции из стиля, а если её нет — по форме.
  static double widthFor(SadoStyle style, double size) {
    final aspect = style.keyAspect;
    if (aspect != null) return heightFor(style, size) * aspect;
    return style.keyShape == KeyShape.rounded ? size * 1.12 : size;
  }

  @override
  Widget build(BuildContext context) {
    final style = SadoStyle.of(context);
    final p = style.palette;
    final bare = style.keyShape == KeyShape.bare;
    final rounded = style.keyShape == KeyShape.rounded;
    final height = heightFor(style, size);
    final ShapeBorder shape = rounded
        // Радиус не больше половины высоты: при большом значении получается овал-«стадион».
        ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(style.keyRadius.clamp(0.0, height / 2)))
        : const CircleBorder();
    final color = foreground ?? p.text;
    final withLetters = letters != null;
    final twoLines = withLetters && letters2 != null;
    // Клавиша — фиксированного размера, поэтому её подписи не увеличиваем вместе с системным шрифтом:
    // при «очень крупном» тексте они вылезали бы за края.
    final digit = Text(
      label,
      textScaler: TextScaler.noScaling,
      style: TextStyle(
        fontSize: size * (bare ? 0.46 : 0.4) * (twoLines ? 0.9 : (withLetters ? 0.86 : 1)),
        fontWeight: bare || twoLines ? FontWeight.w300 : FontWeight.w400,
        color: color,
        height: 1,
      ),
    );
    Widget small(String text) => SizedBox(
      height: size * (twoLines ? 0.15 : 0.2),
      child: Text(
        text,
        textScaler: TextScaler.noScaling,
        style: TextStyle(
          fontSize: (size * (twoLines ? 0.125 : 0.14)).clamp(8.0, 11.5),
          // В стиле «Материал» буквы тонкие, у остальных стилей — плотные.
          fontWeight: twoLines ? FontWeight.w400 : FontWeight.w600,
          letterSpacing: twoLines ? 0.6 : 1.4,
          color: color.withValues(alpha: 0.6),
          height: twoLines ? 1.25 : 1.5,
        ),
      ),
    );
    return SizedBox(
      width: widthFor(style, size),
      height: height,
      child: Material(
        color: bare ? Colors.transparent : (background ?? p.surface),
        shape: shape,
        clipBehavior: Clip.antiAlias,
        // Для озвучки экрана: клавиша — кнопка.
        child: Semantics(
          button: true,
          onLongPressHint: longPressHint,
          child: InkWell(
            onTap: () {
              unawaited(HapticFeedback.selectionClick());
              onTap();
            },
            onLongPress: onLongPress,
            child: Center(
              child: withLetters
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [digit, small(letters!), if (twoLines) small(letters2!)],
                    )
                  : digit,
            ),
          ),
        ),
      ),
    );
  }
}

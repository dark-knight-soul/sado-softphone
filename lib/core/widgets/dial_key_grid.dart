import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../l10n/strings.dart';
import '../theme/sado_style.dart';
import 'dial_key.dart';
import 'min_tap_target.dart';

/// Сетка клавиш 4×3: цифры, «*» и «#». Одна на всё приложение — экран набора, донабор во время разговора
/// и окно перевода. Размер клавиш и просвет между рядами считает тот, кто её показывает: места везде разное.
class DialKeyGrid extends StatelessWidget {
  const DialKeyGrid({
    super.key,
    required this.keySize,
    required this.rowGap,
    required this.onKey,
    this.keyPrefix = 'key.',
    this.longZeroIsPlus = false,
    this.cyrillic = false,
    this.background,
    this.foreground,
  });

  /// Клавиши по порядку, слева направо и сверху вниз.
  static const keys = ['1', '2', '3', '4', '5', '6', '7', '8', '9', '*', '0', '#'];

  /// Размер клавиши (см. [DialKey.size]).
  final double keySize;

  /// Просвет под каждым рядом, в точках. Ряд вместе с просветом — не ниже 48 точек: если клавиши низкие,
  /// просвет больше заданного.
  final double rowGap;

  /// Нажали клавишу: приходит её знак. При [longZeroIsPlus] долгое нажатие на «0» присылает «+».
  final ValueChanged<String> onKey;

  /// Начало ключа каждой клавиши (`key.5`, `dtmf.5`, `transfer.key.5`) — по ним клавиши ищут тесты.
  final String keyPrefix;

  /// Долгое нажатие на «0» ставит «+» для международных номеров.
  final bool longZeroIsPlus;

  /// Вторая строка букв — русские (в стилях, где под цифрами есть буквы).
  final bool cyrillic;

  /// Свои цвета клавиш — для экрана звонка, у которого отдельная палитра.
  final Color? background;
  final Color? foreground;

  @override
  Widget build(BuildContext context) {
    final style = SadoStyle.of(context);
    final gap = keySize * style.keyGap;
    final keyWidth = DialKey.widthFor(style, keySize);
    final keyHeight = DialKey.heightFor(style, keySize);
    // Нажимается каждая клавиша не меньше чем на 48×48 точек, даже когда сама она мельче (маленький экран,
    // «плитки» ниже круга): нажимаемая область — вся её клетка, то есть клавиша и половина просветов вокруг.
    // На вид клавиша прежнего размера, а нажатие в просвете достаётся ближайшей клавише (см. MinTapTarget).
    //
    // По высоте клетка — клавиша и просвет под ней, но не меньше 48 точек: если ряды стоят теснее, сетка
    // становится чуть выше. Клавиша — посередине клетки, просвет делится поровну между соседними рядами.
    final rowHeight = math.max(keyHeight + rowGap, minTapTargetSize.height);
    // По ширине у крайних клавиш поле только со стороны соседа: сетка не шире, чем три клавиши и два просвета.
    final edgeWidth = math.max(keyWidth + gap / 2, minTapTargetSize.width);
    final middleWidth = math.max(keyWidth + gap, minTapTargetSize.width);
    Widget keyOf(String k, int col) => MinTapTarget(
      size: Size(col == 1 ? middleWidth : edgeWidth, rowHeight),
      alignment: switch (col) {
        0 => Alignment.centerLeft,
        2 => Alignment.centerRight,
        _ => Alignment.center,
      },
      child: DialKey(
        key: Key('$keyPrefix$k'),
        label: k,
        letters: style.keyLetters ? (DialKey.lettersOf[k] ?? '') : null,
        letters2: style.keyLetters && cyrillic ? (DialKey.cyrillicOf[k] ?? '') : null,
        size: keySize,
        background: background,
        foreground: foreground,
        onTap: () => onKey(k),
        onLongPress: longZeroIsPlus && k == '0' ? () => onKey('+') : null,
        longPressHint: longZeroIsPlus && k == '0' ? S.of(context).typePlus : null,
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var row = 0; row < 4; row++)
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [for (var col = 0; col < 3; col++) keyOf(keys[row * 3 + col], col)],
          ),
      ],
    );
  }
}

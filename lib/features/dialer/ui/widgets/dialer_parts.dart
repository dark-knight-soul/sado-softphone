import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/strings.dart';
import '../../../../core/theme/sado_icons.dart';
import '../../../../core/theme/sado_style.dart';
import '../../../../core/utils/formatting.dart';
import '../../../../core/widgets/dial_key.dart';
import '../../../../core/widgets/fading_icon_button.dart';

/// Размеры клавиш набора, подогнанные под место на экране.
@immutable
class DialerKeys {
  const DialerKeys({
    required this.keySize,
    required this.keyWidth,
    required this.keyHeight,
    required this.gap,
    required this.rowGap,
  });

  /// Подбирает размер клавиш и под высоту, и под ширину экрана: всё должно помещаться и на маленьких
  /// телефонах, и у стилей с широкими клавишами.
  factory DialerKeys.fit(SadoStyle style, BoxConstraints box) {
    // В стиле «Материал» просветы между клавишами одинаковые по горизонтали и по вертикали.
    final gapV = style.numberInSheet ? style.keyGap : style.keyGap * 0.55;
    final byHeight = (box.maxHeight - (style.numberInSheet ? 290 : 250)) / (4 * (DialKey.heightFor(style, 1) + gapV));
    final byWidth = (box.maxWidth - 24) / (3 * DialKey.widthFor(style, 1) + 2 * style.keyGap);
    final keySize = math.min(byHeight, byWidth).clamp(44.0, style.keyAspect == null ? 78.0 : 92.0);
    return DialerKeys(
      keySize: keySize,
      keyWidth: DialKey.widthFor(style, keySize),
      keyHeight: DialKey.heightFor(style, keySize),
      gap: keySize * style.keyGap,
      rowGap: keySize * gapV,
    );
  }

  /// Условный размер клавиши (см. `DialKey.size`) и её настоящие ширина и высота в этом стиле.
  final double keySize;
  final double keyWidth;
  final double keyHeight;

  /// Просвет между клавишами в ряду и просвет под каждым рядом.
  final double gap;
  final double rowGap;

  /// Ширина всей сетки: три клавиши и два просвета.
  double get gridWidth => keyWidth * 3 + gap * 2;
}

/// Готовые части экрана набора. Их собирает `DialerScreen`, а раскладка стиля расставляет по местам.
@immutable
class DialerParts {
  const DialerParts({
    required this.number,
    required this.keys,
    required this.canVideo,
    required this.status,
    required this.numberText,
    required this.grid,
    required this.callButton,
    required this.onVideo,
    required this.onBackspace,
    required this.onClear,
  });

  /// Набранный номер, как есть.
  final String number;
  final DialerKeys keys;

  /// Можно ли позвонить на набранный номер с видео (тогда рядом с номером есть кнопка «видеозвонок»).
  final bool canVideo;

  /// Строка состояния связи, набранный номер, сетка клавиш и кнопка вызова.
  final Widget status;
  final Widget numberText;
  final Widget grid;
  final Widget callButton;

  final VoidCallback onVideo;

  /// «Стереть»: короткое нажатие — одну цифру, долгое ([onClear]) — весь номер.
  final VoidCallback onBackspace;
  final VoidCallback onClear;

  bool get empty => number.isEmpty;
}

/// Набранный номер крупно; если он не помещается в строку, шрифт уменьшается.
class DialerNumber extends StatelessWidget {
  const DialerNumber(this.number, {super.key});

  final String number;

  @override
  Widget build(BuildContext context) {
    final style = SadoStyle.of(context);
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        formatNumber(number),
        key: const Key('dialer.number'),
        maxLines: 1,
        style: TextStyle(
          fontSize: 36,
          fontWeight: style.keyShape == KeyShape.bare || style.numberInSheet ? FontWeight.w300 : FontWeight.w500,
          color: style.palette.text,
          letterSpacing: 0.5,
        ),
      ),
    );
  }
}

/// Кнопка «видеозвонок» рядом с номером. Показывают её, только если АТС разрешила видео и нам, и набранному
/// сотруднику; пока номера нет, её не видно и не нажать.
class DialerVideoButton extends StatelessWidget {
  const DialerVideoButton({super.key, required this.parts, required this.width, required this.height});

  final DialerParts parts;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    return FadingIconButton(
      key: const Key('dialer.video'),
      icon: SadoIcons.of(context).videoCall,
      iconSize: 28,
      color: SadoStyle.of(context).palette.muted,
      semanticLabel: S.of(context).videoCall,
      width: width,
      height: height,
      hidden: parts.empty,
      onTap: parts.onVideo,
    );
  }
}

/// Кнопка «стереть». Короткое нажатие стирает цифру, долгое — весь номер.
/// Пока номера нет, её не видно и не нажать.
class DialerBackspaceButton extends StatelessWidget {
  const DialerBackspaceButton({super.key, required this.parts, required this.width, required this.height});

  final DialerParts parts;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    return FadingIconButton(
      key: const Key('dialer.backspace'),
      icon: SadoIcons.of(context).backspace,
      iconSize: 28,
      color: SadoStyle.of(context).palette.muted,
      semanticLabel: S.of(context).backspace,
      width: width,
      height: height,
      hidden: parts.empty,
      onTap: parts.onBackspace,
      onLongPress: parts.onClear,
      longPressHint: S.of(context).eraseAll,
    );
  }
}

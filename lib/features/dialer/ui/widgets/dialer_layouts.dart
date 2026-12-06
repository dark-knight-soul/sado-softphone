import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/strings.dart';
import '../../../../core/theme/sado_icons.dart';
import '../../../../core/theme/sado_style.dart';
import '../../../../core/widgets/min_tap_target.dart';
import 'dialer_parts.dart';

/// Набор номера в духе Material Design: сверху — действия с номером, ниже «лист» с номером, клавишами
/// и кнопкой вызова по центру. «Стереть» стоит в строке номера справа.
class DialerSheetLayout extends StatelessWidget {
  const DialerSheetLayout({super.key, required this.parts, required this.onSaveContact});

  final DialerParts parts;

  /// «Новый контакт» над листом; null — строки нет (номер пуст или уже есть в контактах).
  final VoidCallback? onSaveContact;

  @override
  Widget build(BuildContext context) {
    final p = SadoStyle.of(context).palette;
    final gridWidth = parts.keys.gridWidth;
    return Column(
      children: [
        const SizedBox(height: 14),
        parts.status,
        Expanded(
          child: onSaveContact == null
              ? const SizedBox.shrink()
              : Align(
                  alignment: Alignment.topLeft,
                  child: _SaveContact(onTap: onSaveContact!),
                ),
        ),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.only(top: 6),
          decoration: BoxDecoration(
            color: p.card,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: 62,
                child: Row(
                  children: [
                    if (parts.canVideo)
                      DialerVideoButton(parts: parts, width: 56, height: 56)
                    else
                      const SizedBox(width: 56),
                    Expanded(child: Center(child: parts.numberText)),
                    DialerBackspaceButton(parts: parts, width: 56, height: 56),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              parts.grid,
              const SizedBox(height: 6),
              // Кнопка вызова — чуть больше трети ширины, но не уже, чем нужно для подписи.
              SizedBox(width: math.min(gridWidth, math.max(150.0, gridWidth * 0.4)), child: parts.callButton),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ],
    );
  }
}

/// Строка «Новый контакт» — сохранить набранный номер, которого ещё нет в контактах.
class _SaveContact extends StatelessWidget {
  const _SaveContact({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final p = SadoStyle.of(context).palette;
    final ic = SadoIcons.of(context);
    // Для озвучки экрана: строка — кнопка (на вид это понятно по цвету и значку), и отдельным элементом,
    // а не вместе со строкой связи над ней.
    return Semantics(
      container: true,
      button: true,
      child: InkWell(
        key: const Key('dialer.saveContact'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(28, 18, 24, 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(ic.addCall, color: p.accent, size: 26),
              const SizedBox(width: 24),
              Flexible(
                child: Text(
                  s.newContact,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 18, color: p.accent),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Обычный набор номера: номер крупно посередине, под ним клавиши, в последнем ряду — «видеозвонок»,
/// кнопка вызова и «стереть».
class DialerClassicLayout extends StatelessWidget {
  const DialerClassicLayout({super.key, required this.parts});

  final DialerParts parts;

  @override
  Widget build(BuildContext context) {
    final style = SadoStyle.of(context);
    final keys = parts.keys;
    // «Видеозвонок» и «стереть» на вид — значок размером с клавишу, а нажимаются, как и клавиши, не меньше
    // чем на 48×48 (MinTapTarget): ряд с кнопкой вызова и так выше 48 точек, место по высоте есть. По ширине
    // область добирается в сторону кнопки вызова ([extra]) — значок остаётся ровно под своим столбцом клавиш.
    // Пока номера нет, кнопки спрятаны, и своего элемента для озвучки у них нет.
    Widget side(Widget button, Alignment alignment, {double extra = 0}) => MinTapTarget(
      size: Size(math.max(keys.keyWidth + extra, minTapTargetSize.width), minTapTargetSize.height),
      alignment: alignment,
      semanticsContainer: !parts.empty,
      child: button,
    );
    final video = DialerVideoButton(parts: parts, width: keys.keyWidth, height: keys.keyHeight);
    final backspace = DialerBackspaceButton(parts: parts, width: keys.keyWidth, height: keys.keyHeight);
    // Крайние места круглой раскладки: столбец клавиши и половина просвета до кнопки вызова.
    final sideWidth = math.max(keys.keyWidth + keys.gap / 2, minTapTargetSize.width);
    final keypad = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        parts.grid,
        const SizedBox(height: 6),
        SizedBox(
          width: keys.gridWidth,
          child: style.wideCallButton
              // Широкая кнопка вызова занимает два левых столбца, «стереть» — третий.
              ? Row(
                  children: [
                    if (parts.canVideo) ...[side(video, Alignment.centerLeft), SizedBox(width: keys.gap)],
                    Expanded(child: parts.callButton),
                    SizedBox(width: keys.gap),
                    side(backspace, Alignment.centerRight),
                  ],
                )
              // Круглая кнопка вызова — под средним столбцом, «стереть» — ровно под правым. Середина — всё, что
              // осталось между крайними местами (средний столбец и два полупросвета): на маленьком экране клавиша
              // уже кнопки вызова, и та не должна сжиматься до ширины клавиши.
              : Row(
                  children: [
                    if (parts.canVideo)
                      side(video, Alignment.centerLeft, extra: keys.gap / 2)
                    else
                      SizedBox(width: sideWidth),
                    Expanded(child: Center(child: parts.callButton)),
                    side(backspace, Alignment.centerRight, extra: keys.gap / 2),
                  ],
                ),
        ),
        const SizedBox(height: 18),
      ],
    );

    return Column(
      children: [
        const SizedBox(height: 14),
        parts.status,
        Expanded(
          child: Center(
            child: Padding(padding: const EdgeInsets.symmetric(horizontal: 24), child: parts.numberText),
          ),
        ),
        if (style.keypadSheet)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.only(top: 18),
            decoration: BoxDecoration(
              color: style.palette.card,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            ),
            child: keypad,
          )
        else
          keypad,
      ],
    );
  }
}

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/strings.dart';
import '../../../../core/theme/sado_icons.dart';
import '../../../../core/theme/sado_style.dart';
import '../../../../core/widgets/dial_key.dart';
import '../../../../core/widgets/dial_key_grid.dart';

/// Клавиши донабора во время разговора.
///
/// Раскладка кладёт блок в отведённое ему место (Expanded), и размер клавиш считается от этого места, а не от
/// высоты экрана: над клавишами бывают кнопка записи и строка второго звонка. Каждая клавиша и «Скрыть клавиши»
/// нажимаются не меньше чем на 48×48. Места мало — сначала уступают просветы между рядами и строка набранных тонов.
class DtmfPad extends StatelessWidget {
  const DtmfPad({super.key, required this.palette, required this.tones, required this.onKey, required this.onClose});

  /// Меньше этой высоты блоку не хватит: четыре ряда клавиш по 48 точек и «Скрыть клавиши» (строки тонов нет).
  /// Раскладки отдают клавишам не меньше — за счёт имени и подписей вверху (см. `CallColumn`).
  static const minHeight = 4 * _row + _close;

  /// Наименьший ряд клавиш (клетка клавиши по высоте) и высота «Скрыть клавиши» вместе с полями.
  static const _row = 48.0;
  static const _close = 48.0;

  /// Строка набранных тонов, когда места хватает, и самая низкая, которую ещё показываем.
  static const _tonesHeight = 32.0;
  static const _tonesMin = 16.0;

  final CallPalette palette;
  final String tones;
  final ValueChanged<String> onKey;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final style = SadoStyle.of(context);
    // Системная кнопка «Назад» закрывает клавиши, а не пытается уйти с экрана разговора.
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) onClose();
      },
      child: LayoutBuilder(
        builder: (context, box) {
          final width = box.hasBoundedWidth ? box.maxWidth : MediaQuery.sizeOf(context).width;
          final fit = _fit(style, width: width, height: box.maxHeight);
          // Строке тонов досталось меньше обычного — цифры мельче, по её высоте (нет строки — нечего уменьшать).
          final tonesScale = fit.tones > 0 ? fit.tones / _tonesHeight : 1.0;
          // FittedBox — только на крайний случай: места меньше [minHeight] (раскладка такого не допускает,
          // но если всё же случится, блок уменьшится, а не вылезет за край). Обычно он ничего не меняет.
          return FittedBox(
            fit: BoxFit.scaleDown,
            child: SizedBox(
              width: width,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Высота строки задана явно: иначе у крупного шрифта строка выше отведённого места. Короткая
                  // строка — посередине. Длинная (код в голосовом меню) не помещается — видно её конец, то есть
                  // последние нажатые цифры, а начало уходит за левый край.
                  SizedBox(
                    height: fit.tones,
                    child: Center(
                      child: UnconstrainedBox(
                        key: const Key('call.tonesBox'),
                        constrainedAxis: Axis.vertical,
                        alignment: Alignment.centerRight,
                        clipBehavior: Clip.hardEdge,
                        child: Text(
                          tones,
                          key: const Key('call.tones'),
                          maxLines: 1,
                          softWrap: false,
                          style: TextStyle(
                            fontSize: 20 * tonesScale,
                            height: 1.2,
                            color: palette.text,
                            letterSpacing: 2 * tonesScale,
                          ),
                        ),
                      ),
                    ),
                  ),
                  DialKeyGrid(
                    keyPrefix: 'dtmf.',
                    keySize: fit.keySize,
                    rowGap: fit.rowGap,
                    background: palette.surface,
                    foreground: palette.text,
                    onKey: onKey,
                  ),
                  IconButton(
                    key: const Key('call.keypadClose'),
                    onPressed: onClose,
                    icon: Icon(
                      SadoIcons.of(context).arrowDown,
                      color: palette.muted,
                      size: 28,
                      semanticLabel: S.of(context).hideKeypad,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  /// Размер клавиш, просвет между рядами и высота строки тонов для места [width]×[height].
  ///
  /// Клавиши — как на экране набора: до 78 точек, а по ширине три в ряд (у стилей с широкими клавишами это
  /// главное ограничение). По высоте четыре ряда делят то, что осталось от строки тонов и «Скрыть клавиши».
  /// Ряд — клавиша и просвет под ней, но не меньше 48 точек ([DialKeyGrid] держит клетку). Если ряды упёрлись
  /// в 48, просвет уменьшается (не меньше 4 точек между клавишами), а строка тонов получает только остаток.
  /// Остаток меньше [_tonesMin] — строки нет: обрезанные цифры хуже, чем никаких.
  static ({double keySize, double rowGap, double tones}) _fit(
    SadoStyle style, {
    required double width,
    required double height,
  }) {
    final byWidth = (width - 32) / (3 * DialKey.widthFor(style, 1) + 2 * style.keyGap);
    final perKey = DialKey.heightFor(style, 1);
    // Обычный просвет под рядом: у крупных клавиш больше.
    double gapFor(double key) => key > 60 ? 12 : 8;
    final row = math.max(_row, (height - _tonesHeight - _close) / 4);
    // Самая крупная клавиша, которая с обычным просветом помещается в ряд.
    final large = (row - 12) / perKey;
    var keySize = large > 60 ? large : math.min(60.0, (row - 8) / perKey);
    // Ниже 44 точек клавиша не опускается из-за высоты: ряд и так не меньше 48, уступает просвет.
    keySize = math.min(math.max(keySize, 44), math.min(byWidth, 78));
    final keyHeight = DialKey.heightFor(style, keySize);
    final rowGap = math.min(gapFor(keySize), math.max(4.0, row - keyHeight));
    final grid = 4 * math.max(keyHeight + rowGap, _row);
    final rest = height.isFinite ? (height - grid - _close).clamp(0.0, _tonesHeight) : _tonesHeight;
    final tones = rest < _tonesMin ? 0.0 : rest;
    return (keySize: keySize, rowGap: rowGap, tones: tones);
  }
}

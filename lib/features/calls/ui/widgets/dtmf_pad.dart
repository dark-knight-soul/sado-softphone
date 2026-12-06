import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/strings.dart';
import '../../../../core/theme/sado_icons.dart';
import '../../../../core/theme/sado_style.dart';
import '../../../../core/widgets/dial_key.dart';
import '../../../../core/widgets/dial_key_grid.dart';

/// Клавиши донабора во время разговора.
class DtmfPad extends StatelessWidget {
  const DtmfPad({super.key, required this.palette, required this.tones, required this.onKey, required this.onClose});

  final CallPalette palette;
  final String tones;
  final ValueChanged<String> onKey;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final style = SadoStyle.of(context);
    // Размер клавиш — как на экране набора: крупные на обычном телефоне, меньше на маленьком.
    // Считаем и по высоте, и по ширине: у стилей с широкими клавишами три клавиши иначе не помещаются в ряд.
    final screen = MediaQuery.sizeOf(context);
    // Из высоты вычитаем строку состояния и полоску навигации: на телефоне с тремя кнопками внизу их немало.
    final byHeight = (screen.height - MediaQuery.paddingOf(context).vertical - 330) / 4.6;
    final byWidth = (screen.width - 32) / (3 * DialKey.widthFor(style, 1) + 2 * style.keyGap);
    final keySize = math.min(byHeight, byWidth).clamp(44.0, 78.0);
    // Системная кнопка «Назад» закрывает клавиши, а не пытается уйти с экрана разговора.
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) onClose();
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Высота строки задана явно: иначе у крупного шрифта строка выше отведённого места и цифры обрезаются снизу.
          // Короткая строка — посередине. Длинная (код в голосовом меню) не помещается — видно её конец, то есть
          // последние нажатые цифры, а начало уходит за левый край.
          SizedBox(
            height: 32,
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
                  style: TextStyle(fontSize: 20, height: 1.2, color: palette.text, letterSpacing: 2),
                ),
              ),
            ),
          ),
          DialKeyGrid(
            keyPrefix: 'dtmf.',
            keySize: keySize,
            rowGap: keySize > 60 ? 12 : 8,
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
    );
  }
}

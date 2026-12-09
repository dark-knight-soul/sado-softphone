import 'package:material_ui/material_ui.dart';

import 'call_frame.dart';
import 'call_parts.dart';
import 'dtmf_pad.dart';

/// Обычная раскладка разговора: имя и аватар сверху, кнопки сеткой посередине, «Завершить» отдельно внизу.
class StandardCallLayout extends StatelessWidget {
  const StandardCallLayout({super.key, required this.parts});

  final CallParts parts;

  @override
  Widget build(BuildContext context) {
    final short = parts.short;
    // На невысоком экране сжимаем просветы между частями экрана — и при одном звонке тоже: иначе на маленьком
    // телефоне с тремя кнопками навигации «Завершить» уходила под нижнюю панель.
    final tight = short;
    // С открытыми клавишами аватар прячем, иначе на маленьком экране всё не поместится. Кнопка записи тоже
    // занимает строку под именем — на невысоком экране аватар уступает место и ей, и второму звонку.
    final hideAvatar = parts.keypadOpen || (short && (parts.hasOther || parts.showRecord));
    // Верх экрана: «Защищённый звонок», аватар, имя, подпись ([caller]) и под ними то, что нажимается, —
    // запись и второй звонок.
    final caller = [
      if (parts.crowded)
        const SizedBox(height: 6)
      else ...[
        SizedBox(height: tight ? 8 : 18),
        parts.secure,
        SizedBox(height: parts.keypadOpen || tight ? 8 : 24),
      ],
      CallerView(
        call: parts.call,
        palette: parts.palette,
        status: parts.status,
        avatar: hideAvatar ? 0 : (short ? 64 : 92),
        showNumber: !parts.keypadTight,
      ),
    ];
    // Части экрана (см. [CallColumn]): верх (имя и подписи, под ними запись и второй звонок), кнопки или клавиши,
    // «Завершить». Без клавиш свободное место — два равных просвета; клавишам — всё место между верхом и
    // «Завершить», но не меньше [DtmfPad.minHeight]. Не хватает места — уменьшаются только имя и подписи: всё,
    // что нажимается, остаётся в полный размер (уменьшенная кнопка — уменьшенная область нажатия).
    return CallColumn(
      fill: parts.keypadOpen,
      middleMin: DtmfPad.minHeight,
      caller: ShrinkToFit(
        child: Column(mainAxisSize: MainAxisSize.min, children: caller),
      ),
      extras: Column(mainAxisSize: MainAxisSize.min, children: [parts.record, parts.second]),
      middle: parts.keypadOpen
          ? parts.pad
          : Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CallButtonRow([parts.mic, parts.keypad, parts.speaker]),
                  // При двух звонках строка удержания выше (кнопки под надписью) — на коротком экране
                  // отдаём ей часть просвета между рядами, чтобы «Завершить» осталась над нижней полосой.
                  // 11, а не 12: с одним звонком на экране 320×568 с полосами системы в стиле с крупными
                  // кнопками всё не помещалось на 0,44 пикселя (видно, когда открывали окно перевода).
                  SizedBox(height: tight ? (parts.hasOther ? 6 : 11) : 22),
                  CallButtonRow([parts.hold, parts.transfer]),
                ],
              ),
            ),
      bottom: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(padding: const EdgeInsets.symmetric(horizontal: 24), child: parts.end),
          SizedBox(height: parts.keypadTight ? 8 : (tight ? 16 : 30)),
        ],
      ),
    );
  }
}

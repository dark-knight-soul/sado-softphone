import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/strings.dart';
import '../../../../core/theme/sado_icons.dart';
import '../../../../core/widgets/avatar.dart';
import '../../../../core/widgets/round_icon_button.dart';
import 'call_frame.dart';
import 'call_parts.dart';

/// Раскладка разговора в духе Material Design: таймер и имя сверху, крупный аватар посередине,
/// кнопки — на нижнем «листе».
class MaterialCallLayout extends StatelessWidget {
  const MaterialCallLayout({super.key, required this.parts});

  final CallParts parts;

  @override
  Widget build(BuildContext context) {
    final c = parts.palette;
    final call = parts.call;
    // Три части: верх (подписи, имя, запись, второй звонок), середина (аватар или клавиши) и нижний лист.
    // Лист и верх занимают столько, сколько им нужно, середине достаётся остальное. Если на маленьком экране
    // верх и лист вместе не помещаются (раскрыто «Ещё», а под именем ещё кнопка записи и второй звонок) —
    // уступают имя и подписи вверху: они немного уменьшаются. Всё, что нажимается, — запись и строка второго
    // звонка вверху, кнопки на листе — остаётся в полный размер: уменьшенная кнопка — это и уменьшенная
    // область нажатия.
    return CustomMultiChildLayout(
      delegate: _TopMiddleSheet(),
      children: [
        LayoutId(
          id: _Part.top,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: ShrinkToFit(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // При двух звонках на коротком экране строка «Защищённый звонок» уступает место строке
                      // удержания (в ней кнопки под надписью): иначе нижний лист с «Завершить» не помещался.
                      if (parts.hasOther && parts.short)
                        const SizedBox(height: 6)
                      else ...[
                        const SizedBox(height: 14),
                        parts.secure,
                        SizedBox(height: parts.keypadOpen ? 2 : 10),
                      ],
                      CallerView(
                        call: call,
                        palette: c,
                        status: parts.status,
                        avatar: 0,
                        large: true,
                        statusAbove: true,
                      ),
                    ],
                  ),
                ),
              ),
              parts.record,
              parts.second,
            ],
          ),
        ),
        LayoutId(
          id: _Part.middle,
          child: parts.keypadOpen
              ? FittedBox(fit: BoxFit.scaleDown, child: parts.pad)
              : LayoutBuilder(
                  builder: (context, box) {
                    final size = math.min(box.maxHeight - 32, math.min(box.maxWidth * 0.46, 176.0));
                    // На маленьком экране аватару может не хватить места — тогда обходимся без него.
                    if (size < 72) return const SizedBox.shrink();
                    return Center(
                      child: Avatar(name: call.name, size: size, background: c.surface, foreground: c.text),
                    );
                  },
                ),
        ),
        LayoutId(
          id: _Part.sheet,
          child: _ButtonSheet(parts: parts),
        ),
      ],
    );
  }
}

/// Части экрана разговора в стиле «Материал».
enum _Part { top, middle, sheet }

/// Расставляет части экрана: лист прижат к низу, верх — к верху, середина занимает всё между ними.
/// Верху разрешено занять не больше, чем осталось над листом (сам он при нехватке места уменьшается).
class _TopMiddleSheet extends MultiChildLayoutDelegate {
  @override
  void performLayout(Size size) {
    final sheet = layoutChild(_Part.sheet, BoxConstraints(minWidth: size.width, maxWidth: size.width));
    final room = math.max(0.0, size.height - sheet.height);
    final top = layoutChild(_Part.top, BoxConstraints(minWidth: size.width, maxWidth: size.width, maxHeight: room));
    layoutChild(_Part.middle, BoxConstraints.tight(Size(size.width, math.max(0.0, room - top.height))));
    positionChild(_Part.top, Offset.zero);
    positionChild(_Part.middle, Offset(0, top.height));
    positionChild(_Part.sheet, Offset(0, size.height - sheet.height));
  }

  @override
  bool shouldRelayout(_TopMiddleSheet oldDelegate) => false;
}

/// Нижний «лист» с кнопками разговора и широкой красной кнопкой «Завершить».
class _ButtonSheet extends StatelessWidget {
  const _ButtonSheet({required this.parts});

  final CallParts parts;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final c = parts.palette;
    final ic = SadoIcons.of(context);
    // Невысокий экран с раскрытым «Ещё»: второй ряд кнопок ставим плотнее, иначе лист не помещается на несколько
    // точек (особенно со вторым звонком или кнопкой записи под именем).
    final tightMore = parts.short && parts.moreOpen;
    return Container(
      width: double.infinity,
      // Лист доходит до самого низа экрана (рамка звонка у «Материала» нижнюю полосу системы не отступает),
      // поэтому отступ под полосу добавляем сами.
      padding: EdgeInsets.fromLTRB(12, 18, 12, 18 + MediaQuery.paddingOf(context).bottom),
      decoration: BoxDecoration(
        color: c.sheet ?? c.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!parts.keypadOpen) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final b in [parts.keypad, parts.mic, parts.speaker, parts.more]) Expanded(child: Center(child: b)),
              ],
            ),
            // «Ещё» раскрывает второй ряд: удержание и перевод.
            AnimatedSize(
              duration: const Duration(milliseconds: 180),
              alignment: Alignment.topCenter,
              child: parts.moreOpen
                  ? Padding(
                      padding: EdgeInsets.only(top: tightMore ? 8 : 16),
                      child: CallButtonRow([parts.hold, parts.transfer]),
                    )
                  : const SizedBox(width: double.infinity),
            ),
            // Просвет меняется плавно, вместе с раскрытием ряда.
            AnimatedContainer(duration: const Duration(milliseconds: 180), height: tightMore ? 12 : 18),
          ],
          // Широкая красная «пилюля» со значком.
          RoundIconButton(
            key: const Key('call.hangup'),
            icon: ic.callEnd,
            size: 64,
            width: math.max(150.0, MediaQuery.sizeOf(context).width * 0.44),
            iconSize: 30,
            shape: const StadiumBorder(),
            color: c.hangup,
            iconColor: c.onHangup,
            semanticLabel: s.hangUp,
            onTap: parts.onHangUp,
          ),
        ],
      ),
    );
  }
}

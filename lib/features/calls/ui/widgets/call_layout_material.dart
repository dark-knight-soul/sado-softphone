import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/strings.dart';
import '../../../../core/theme/sado_icons.dart';
import '../../../../core/widgets/avatar.dart';
import '../../../../core/widgets/round_icon_button.dart';
import 'call_frame.dart';
import 'call_parts.dart';
import 'dtmf_pad.dart';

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
    // Лист и верх занимают столько, сколько им нужно, середине достаётся остальное (клавишам — не меньше их
    // наименьшей высоты). Если на маленьком экране места не хватает, уступают имя и подписи вверху: они немного
    // уменьшаются. Всё, что нажимается, — запись, строка второго звонка, клавиши, кнопки на листе — остаётся
    // в полный размер: уменьшенная кнопка — это и уменьшенная область нажатия.
    return CallColumn(
      fill: true,
      middleMin: parts.keypadOpen ? DtmfPad.minHeight : 0,
      caller: ShrinkToFit(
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
              showNumber: !parts.keypadTight,
            ),
          ],
        ),
      ),
      extras: Column(mainAxisSize: MainAxisSize.min, children: [parts.record, parts.second]),
      middle: parts.keypadOpen
          ? parts.pad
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
      bottom: _ButtonSheet(parts: parts),
    );
  }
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
    // С клавишами донабора на тесном экране лист тоньше: место нужнее клавишам.
    final inset = parts.keypadTight ? 10.0 : 18.0;
    return Container(
      width: double.infinity,
      // Лист доходит до самого низа экрана (рамка звонка у «Материала» нижнюю полосу системы не отступает),
      // поэтому отступ под полосу добавляем сами.
      padding: EdgeInsets.fromLTRB(12, inset, 12, inset + MediaQuery.paddingOf(context).bottom),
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

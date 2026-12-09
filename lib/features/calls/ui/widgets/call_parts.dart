import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/sado_style.dart';
import '../../../../sip/models/call_info.dart';

/// Готовые части экрана разговора. Их один раз собирает `CallScreen` (кнопки, таймер, клавиши донабора),
/// а раскладка стиля только расставляет по местам: у «Купертино», «Материала» и обычных стилей — по-своему.
@immutable
class CallParts {
  const CallParts({
    required this.call,
    required this.palette,
    required this.short,
    required this.hasOther,
    required this.showRecord,
    required this.keypadOpen,
    required this.moreOpen,
    required this.status,
    required this.secure,
    required this.record,
    required this.second,
    required this.pad,
    required this.mic,
    required this.keypad,
    required this.speaker,
    required this.hold,
    required this.transfer,
    required this.more,
    required this.end,
    required this.onHangUp,
  });

  final CallInfo call;
  final CallPalette palette;

  /// Невысокий экран: просветы между частями сжимаются, а аватар первым уступает место.
  final bool short;

  /// Есть ли второй звонок (ждёт ответа или стоит на удержании).
  final bool hasOther;

  /// Видна ли под именем кнопка записи разговора.
  final bool showRecord;

  /// Открыты ли клавиши донабора.
  final bool keypadOpen;

  /// Раскрыт ли второй ряд кнопок под «Ещё» (раскладка «Материала»).
  final bool moreOpen;

  /// Подпись под именем: «Вызов…», «На удержании» или таймер разговора.
  final Widget status;

  /// Строка «Защищённый звонок» (место под неё занято всегда).
  final Widget secure;

  /// Кнопка-пометка записи разговора; пусто, если запись недоступна.
  final Widget record;

  /// Карточка второго звонка или строка «На удержании»; пусто, если звонок один.
  final Widget second;

  /// Клавиши донабора.
  final Widget pad;

  /// Кнопки разговора.
  final Widget mic;
  final Widget keypad;
  final Widget speaker;
  final Widget hold;
  final Widget transfer;

  /// «Ещё» — раскрывает второй ряд кнопок (нужна только раскладке «Материала»).
  final Widget more;

  /// Круглая кнопка «Завершить». У «Материала» вместо неё своя широкая, поэтому ему передан [onHangUp].
  final Widget end;
  final VoidCallback onHangUp;

  /// Самый тесный случай: невысокий экран, второй звонок и кнопка записи разом. Тогда строка «Защищённый
  /// звонок» уступает место: кнопки и «Завершить» важнее.
  bool get crowded => short && hasOther && showRecord;

  /// Клавиши донабора на невысоком экране, где под именем ещё запись или второй звонок: места клавишам мало.
  /// Номер под именем прячем, просветы вокруг сжимаем — чтобы имя и подписи уменьшались поменьше.
  bool get keypadTight => keypadOpen && short && (hasOther || showRecord);
}

/// Показывает [child] в его обычном размере, а если по высоте он не помещается — целиком уменьшает, сохраняя
/// ширину экрана. Нужен там, где часть экрана должна «уступить» на маленьком телефоне несколько точек, а не
/// вылезти за край. [alignment] — куда прижато уменьшенное: по умолчанию к верху посередине.
class ShrinkToFit extends StatelessWidget {
  const ShrinkToFit({super.key, required this.child, this.alignment = Alignment.topCenter});

  final Widget child;
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      // Ширину задаём явно: внутри FittedBox она иначе не ограничена, а содержимому нужна ширина экрана. Снаружи —
      // тоже, чтобы уменьшенное содержимое прижималось по [alignment] внутри всей ширины.
      builder: (context, box) => SizedBox(
        width: box.maxWidth,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: alignment,
          child: SizedBox(width: box.maxWidth, child: child),
        ),
      ),
    );
  }
}

/// Экран разговора сверху вниз: имя и подписи ([caller]), под ними запись и второй звонок ([extras]), середина
/// ([middle]: кнопки, аватар или клавиши донабора) и низ ([bottom]: «Завершить» или нижний лист).
///
/// Всё, что нажимается, остаётся в полный размер. Не хватает места — уменьшается только [caller] (обёрнутый в
/// [ShrinkToFit]): имя и подписи. Части стоят в одних и тех же местах дерева при любом [fill]: открыли клавиши —
/// строка под именем и строка второго звонка остаются теми же узлами, и озвучка не объявляет их заново.
class CallColumn extends StatelessWidget {
  const CallColumn({
    super.key,
    required this.caller,
    required this.extras,
    required this.middle,
    required this.bottom,
    this.fill = false,
    this.middleMin = 0,
    this.middleAt = 0.5,
  });

  final Widget caller;
  final Widget extras;
  final Widget middle;
  final Widget bottom;

  /// Середина занимает всё место между верхом и низом, но не меньше [middleMin]: недостающее отдаёт [caller].
  final bool fill;
  final double middleMin;

  /// Без [fill] середина своего размера, а [middleAt] — где она в свободном месте между верхом и низом:
  /// 0,5 — посередине, 1 — у самого низа.
  final double middleAt;

  @override
  Widget build(BuildContext context) {
    return CustomMultiChildLayout(
      delegate: _CallColumnLayout(fill: fill, middleMin: middleMin, middleAt: middleAt),
      children: [
        LayoutId(id: _CallPart.caller, child: caller),
        LayoutId(id: _CallPart.extras, child: extras),
        LayoutId(id: _CallPart.middle, child: middle),
        LayoutId(id: _CallPart.bottom, child: bottom),
      ],
    );
  }
}

enum _CallPart { caller, extras, middle, bottom }

/// Расставляет части [CallColumn]: низ прижат к низу, верх — к верху, всё по центру по ширине. Сначала меряются
/// низ, запись со вторым звонком и (без [fill]) середина; имени и подписям достаётся то, что осталось.
class _CallColumnLayout extends MultiChildLayoutDelegate {
  _CallColumnLayout({required this.fill, required this.middleMin, required this.middleAt});

  final bool fill;
  final double middleMin;
  final double middleAt;

  @override
  void performLayout(Size size) {
    final loose = BoxConstraints(maxWidth: size.width, maxHeight: size.height);
    final bottom = layoutChild(_CallPart.bottom, loose);
    final extras = layoutChild(_CallPart.extras, loose);
    final middleOwn = fill ? null : layoutChild(_CallPart.middle, loose);
    final callerRoom = size.height - bottom.height - extras.height - (middleOwn?.height ?? middleMin);
    final caller = layoutChild(
      _CallPart.caller,
      BoxConstraints(maxWidth: size.width, maxHeight: math.max(0, callerRoom)),
    );
    final top = caller.height + extras.height;
    final Size middle;
    final double middleY;
    if (middleOwn == null) {
      middle = layoutChild(
        _CallPart.middle,
        BoxConstraints.tight(Size(size.width, math.max(0, size.height - bottom.height - top))),
      );
      middleY = top;
    } else {
      middle = middleOwn;
      final free = size.height - top - middle.height - bottom.height;
      // Не поместилось даже без имени: сообщаем, как сообщает о переполнении Column (тесты вёрстки это ловят).
      if (free < -0.5) {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: FlutterError('CallColumn: части экрана разговора не помещаются по высоте на ${-free} точек'),
            library: 'sado',
          ),
        );
      }
      middleY = top + math.max(0, free) * middleAt;
    }
    double centered(Size child) => (size.width - child.width) / 2;
    positionChild(_CallPart.caller, Offset(centered(caller), 0));
    positionChild(_CallPart.extras, Offset(centered(extras), caller.height));
    positionChild(_CallPart.middle, Offset(centered(middle), middleY));
    positionChild(_CallPart.bottom, Offset(centered(bottom), size.height - bottom.height));
  }

  @override
  bool shouldRelayout(_CallColumnLayout old) =>
      fill != old.fill || middleMin != old.middleMin || middleAt != old.middleAt;
}

/// Ряд кнопок разговора: каждая занимает ровно треть ширины, поэтому ряд помещается на любом экране.
/// Если кнопок две, они стоят по центру, занимая те же трети.
class CallButtonRow extends StatelessWidget {
  const CallButtonRow(this.children, {super.key});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (children.length == 2) const Spacer(),
        for (final child in children) Expanded(flex: 2, child: Center(child: child)),
        if (children.length == 2) const Spacer(),
      ],
    );
  }
}

/// Строка «Защищённый звонок · HD» над именем. Место под неё держим всегда, чтобы экран не прыгал,
/// но показываем только у действительно зашифрованного звонка.
class SecureLine extends StatelessWidget {
  const SecureLine({super.key, required this.visible, required this.palette, required this.icon, required this.text});

  final bool visible;
  final CallPalette palette;
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Visibility(
      visible: visible,
      maintainSize: true,
      maintainAnimation: true,
      maintainState: true,
      child: Row(
        key: const Key('call.secure'),
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 14, color: palette.muted),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, color: palette.muted),
            ),
          ),
        ],
      ),
    );
  }
}

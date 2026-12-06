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
}

/// Показывает [child] в его обычном размере, а если по высоте он не помещается — целиком уменьшает, сохраняя
/// ширину экрана и положение по центру. Нужен там, где часть экрана должна «уступить» на маленьком телефоне
/// несколько точек, а не вылезти за край.
class ShrinkToFit extends StatelessWidget {
  const ShrinkToFit({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) => FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.topCenter,
        // Ширину задаём явно: внутри FittedBox она иначе не ограничена, а содержимому нужна ширина экрана.
        child: SizedBox(width: box.maxWidth, child: child),
      ),
    );
  }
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

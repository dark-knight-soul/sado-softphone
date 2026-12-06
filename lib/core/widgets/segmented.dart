import 'package:material_ui/material_ui.dart';

import '../theme/sado_style.dart';
import 'min_tap_target.dart';

/// Переключатель из нескольких вариантов («Все / Пропущенные», тема, язык).
///
/// На вид — невысокая плашка (около 40 точек), а нажимается она с прозрачными полями сверху и снизу
/// до 48 точек ([MinTapTarget]): нажатие в поле достаётся варианту, над или под которым палец.
class Segmented<T> extends StatelessWidget {
  const Segmented({super.key, required this.options, required this.selected, required this.onChanged, this.groupLabel});

  /// Значение → подпись, в порядке показа.
  final Map<T, String> options;
  final T selected;
  final ValueChanged<T> onChanged;

  /// Название настройки, к которой относятся варианты («Не беспокоить»); null — без названия.
  ///
  /// Только для озвучки экрана: на экране название стоит подзаголовком над переключателем, а озвучка читает
  /// вариант отдельно от него — и «Выключено» без названия непонятно о чём. С названием вариант звучит
  /// «Не беспокоить: Выключено».
  final String? groupLabel;

  @override
  Widget build(BuildContext context) {
    final style = SadoStyle.of(context);
    final p = style.palette;
    final radius = style.controlRadius;
    final group = groupLabel;
    String spoken(String option) => group == null ? option : '$group: $option';
    final look = Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(radius)),
      child: Row(
        children: [
          for (final entry in options.entries)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onChanged(entry.key),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: entry.key != selected ? Colors.transparent : (style.groupedLists ? p.card : p.accent),
                    borderRadius: BorderRadius.circular(radius - 3),
                  ),
                  child: Text(
                    entry.value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: entry.key == selected ? FontWeight.w600 : FontWeight.w400,
                      color: entry.key != selected ? p.text : (style.groupedLists ? p.text : p.onAccent),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
    return Stack(
      children: [
        // Вид и нажатия пальцем. Озвучке экрана варианты описаны отдельно, слоем ниже.
        MinTapTarget(semanticsContainer: false, child: ExcludeSemantics(child: look)),
        // Для озвучки экрана: каждый вариант — кнопка, и какой из них сейчас выбран (на экране это видно только
        // по цвету). Описание лежит прозрачным слоем поверх переключателя во всю высоту нажимаемой области:
        // озвучка рисует рамку по нему и считает его размером кнопки. Нажатия пальцем этот слой не ловит —
        // они проходят к вариантам под ним.
        Positioned.fill(
          child: Row(
            children: [
              for (final entry in options.entries)
                Expanded(
                  child: Semantics(
                    container: true,
                    button: true,
                    selected: entry.key == selected,
                    inMutuallyExclusiveGroup: true,
                    label: spoken(entry.value),
                    onTap: () => onChanged(entry.key),
                    child: const SizedBox.expand(),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

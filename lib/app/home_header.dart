import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/l10n/strings.dart';
import '../core/theme/sado_icons.dart';
import '../core/theme/sado_style.dart';
import '../core/widgets/min_tap_target.dart';
import '../features/contacts/state/contacts_query_controller.dart';
import '../features/history/state/missed_only_controller.dart';

/// Верх главного экрана в духе Material Design: строка поиска (слева — меню с настройками)
/// и ряд фильтров: «Все», «Пропущенные», «Контакты».
class HomeHeader extends ConsumerStatefulWidget {
  const HomeHeader({super.key, required this.tab, required this.onTab});

  /// Какая вкладка сейчас открыта: от неё зависит, какой фильтр отмечен.
  final AppTab tab;

  /// Просьба открыть вкладку — её выполняет главный экран.
  final ValueChanged<AppTab> onTab;

  @override
  ConsumerState<HomeHeader> createState() => _HomeHeaderState();
}

class _HomeHeaderState extends ConsumerState<HomeHeader> {
  late final TextEditingController _search = TextEditingController(text: ref.read(contactsQueryProvider));

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final p = SadoStyle.of(context).palette;
    final ic = SadoIcons.of(context);
    final missed = ref.watch(missedOnlyProvider);
    final onHistory = widget.tab == AppTab.history;

    void showHistory(bool missedOnly) {
      ref.read(missedOnlyProvider.notifier).set(missedOnly);
      widget.onTab(AppTab.history);
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          // Снизу всего 2 точки: у фильтров ниже свои прозрачные поля до 48 точек высотой (около восьми точек
          // над рамкой), так что видимый просвет между строкой поиска и фильтрами — прежние 10 точек.
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
          child: Material(
            color: p.card,
            shape: const StadiumBorder(),
            clipBehavior: Clip.antiAlias,
            child: SizedBox(
              height: 52,
              child: Row(
                children: [
                  const SizedBox(width: 4),
                  IconButton(
                    // Ключ вкладки «Ещё»: в этом стиле настройки открываются отсюда.
                    key: Key('tab.${AppTab.more.index}'),
                    tooltip: s.tabMore,
                    onPressed: () => widget.onTab(AppTab.more),
                    icon: Icon(ic.menu, color: p.text),
                  ),
                  Expanded(
                    child: TextField(
                      key: const Key('home.search'),
                      controller: _search,
                      textInputAction: TextInputAction.search,
                      // Текст — посередине поля: поле выше строки текста (см. constraints ниже), и надпись
                      // стоит там же, где стояла.
                      textAlignVertical: TextAlignVertical.center,
                      // Поиск идёт по контактам, поэтому сразу показываем их список.
                      onTap: () => widget.onTab(AppTab.contacts),
                      onChanged: (v) {
                        ref.read(contactsQueryProvider.notifier).set(v);
                        if (widget.tab != AppTab.contacts) widget.onTab(AppTab.contacts);
                      },
                      style: TextStyle(fontSize: 16, color: p.text),
                      decoration: InputDecoration(
                        hintText: s.searchHint,
                        filled: false,
                        isDense: true,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
                        // Нажимаемая высота поля — не меньше 48 точек (было 44). Строка поиска и так 52 точки
                        // высотой, поэтому на вид ничего не меняется.
                        constraints: const BoxConstraints(minHeight: 48),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(right: 18),
                    child: Icon(ic.search, color: p.muted),
                  ),
                ],
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(left: 16, right: 8),
          child: Row(
            children: [
              _HomeFilter(
                s.filterAll,
                tapKey: const Key('home.all'),
                selected: onHistory && !missed,
                onTap: () => showHistory(false),
              ),
              _HomeFilter(
                s.filterMissed,
                tapKey: const Key('home.missed'),
                selected: onHistory && missed,
                onTap: () => showHistory(true),
              ),
              _HomeFilter(
                s.tabContacts,
                // Ключ вкладки «Контакты»: в этом стиле она открывается фильтром.
                tapKey: Key('tab.${AppTab.contacts.index}'),
                selected: !onHistory,
                onTap: () => widget.onTab(AppTab.contacts),
              ),
            ],
          ),
        ),
        // Просвет под фильтрами дают их собственные прозрачные поля (см. выше).
      ],
    );
  }
}

/// Один фильтр из ряда под строкой поиска: «Все», «Пропущенные», «Контакты».
class _HomeFilter extends StatelessWidget {
  const _HomeFilter(this.label, {required this.selected, required this.onTap, required this.tapKey});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  /// Ключ самой нажимаемой области: по нему фильтр находят тесты.
  final Key tapKey;

  @override
  Widget build(BuildContext context) {
    final p = SadoStyle.of(context).palette;
    // Flexible: на узком экране фильтры сжимаются (подпись обрезается), а не уезжают за край.
    // Доля ширины — по длине подписи, иначе длинное «Пропущенные» обрезалось бы и на обычном экране.
    return Flexible(
      flex: label.length + 4,
      child: Padding(
        padding: const EdgeInsets.only(right: 8),
        // Рамка фильтра невысокая (около 33 точек), а нажимается он с прозрачными полями до 48.
        child: MinTapTarget(
          child: Material(
            color: selected ? p.accent.withValues(alpha: 0.16) : Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: selected ? BorderSide.none : BorderSide(color: p.divider),
            ),
            clipBehavior: Clip.antiAlias,
            // Для озвучки экрана: это кнопка-вариант, и какой из вариантов выбран.
            child: Semantics(
              button: true,
              selected: selected,
              inMutuallyExclusiveGroup: true,
              child: InkWell(
                key: tapKey,
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: p.text),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

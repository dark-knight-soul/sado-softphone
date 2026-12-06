import 'package:material_ui/material_ui.dart';

import '../core/theme/sado_style.dart';

/// Нижнее меню главного экрана: кнопки вкладок в том порядке, который задаёт стиль.
class HomeNavBar extends StatelessWidget {
  const HomeNavBar({super.key, required this.current, required this.onTap, required this.items});

  /// Вкладка, отмеченная как открытая.
  final AppTab current;
  final ValueChanged<AppTab> onTap;

  /// Кнопки по порядку: вкладка, значок и подпись.
  final List<(AppTab, IconData, String)> items;

  @override
  Widget build(BuildContext context) {
    final style = SadoStyle.of(context);
    final p = style.palette;
    // Material, а не просто закрашенная коробка: иначе волна от нажатия рисуется под фоном меню.
    return Material(
      color: style.groupedLists ? p.card : p.bg,
      shape: Border(top: BorderSide(color: p.divider, width: 0.5)),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: style.navPill ? 68 : 60,
          child: Row(
            children: [
              for (final (tab, icon, label) in items)
                Expanded(
                  // Для озвучки экрана: вкладка — кнопка, и какая из вкладок сейчас открыта.
                  child: Semantics(
                    button: true,
                    selected: tab == current,
                    inMutuallyExclusiveGroup: true,
                    child: InkWell(
                      // Ключ привязан к самой вкладке, а не к её месту в меню.
                      key: Key('tab.${tab.index}'),
                      onTap: () => onTap(tab),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (style.navPill)
                            // В духе Material Design: активная вкладка отмечена «пилюлей» под значком.
                            AnimatedContainer(
                              duration: const Duration(milliseconds: 180),
                              width: 60,
                              height: 30,
                              decoration: BoxDecoration(
                                color: tab == current ? p.accent.withValues(alpha: 0.16) : Colors.transparent,
                                borderRadius: BorderRadius.circular(15),
                              ),
                              child: Icon(icon, size: 22, color: tab == current ? p.accent : p.muted),
                            )
                          else
                            Icon(icon, size: 24, color: tab == current ? p.accent : p.muted),
                          const SizedBox(height: 4),
                          Text(
                            label,
                            // Меню фиксированной высоты: подпись растёт с системным шрифтом, но не больше чем на треть.
                            textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: tab == current ? FontWeight.w600 : FontWeight.w400,
                              color: tab == current ? (style.navPill ? p.text : p.accent) : p.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

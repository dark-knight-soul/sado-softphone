import 'package:material_ui/material_ui.dart';

import '../theme/sado_icons.dart';
import '../theme/sado_style.dart';

/// Вариант в списке нижнего листа: название, слева значок (если нужен), у выбранного справа галочка.
///
/// Озвучке экрана вариант читается одной кнопкой с названием и словом «выбрано»: на глаз выбор виден
/// по галочке, а на слух без этого его не узнать.
class SheetOption extends StatelessWidget {
  const SheetOption({
    super.key,
    required this.title,
    required this.selected,
    required this.onTap,
    this.icon,
    this.locale,
  });

  final String title;
  final bool selected;
  final VoidCallback onTap;

  /// Значок слева; null — без значка.
  final IconData? icon;

  /// Язык названия, если он не язык приложения (названия языков в списке выбора): озвучка прочтёт
  /// «Deutsch» по-немецки. null — как всё приложение.
  final Locale? locale;

  @override
  Widget build(BuildContext context) {
    final leading = icon;
    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      label: title,
      onTap: onTap,
      excludeSemantics: true,
      // Язык держится только у своего узла: слитый со строкой списка вариант его теряет.
      container: locale != null,
      localeForSubtree: locale,
      child: ListTile(
        leading: leading == null ? null : Icon(leading),
        title: Text(title),
        trailing: selected ? Icon(SadoIcons.of(context).check, color: SadoStyle.of(context).palette.accent) : null,
        onTap: onTap,
      ),
    );
  }
}

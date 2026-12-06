import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/strings.dart';
import '../../../../core/theme/sado_icons.dart';
import '../../../../core/theme/sado_style.dart';
import '../../../../core/widgets/screen_title.dart';

/// Верх экрана контактов: заголовок с кнопкой «+» и строка поиска.
/// В стиле «Материал» ([unifiedHome]) заголовок и поиск стоят в общей верхней строке главного экрана
/// (см. `HomeShell`), поэтому здесь остаётся только кнопка «Новый контакт».
class ContactsHeader extends StatelessWidget {
  const ContactsHeader({
    super.key,
    required this.unifiedHome,
    required this.search,
    required this.onSearch,
    required this.onAdd,
  });

  final bool unifiedHome;

  /// Поле поиска и что делать, когда в нём печатают.
  final TextEditingController search;
  final ValueChanged<String> onSearch;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final p = SadoStyle.of(context).palette;
    if (unifiedHome) {
      return Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.only(left: 12),
          child: TextButton.icon(
            key: const Key('contacts.add'),
            onPressed: onAdd,
            icon: Icon(SadoIcons.of(context).addCall, size: 22),
            label: Text(s.newContact, style: const TextStyle(fontSize: 15)),
          ),
        ),
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: ScreenTitle(s.contacts)),
            Padding(
              padding: const EdgeInsets.only(right: 8, top: 8),
              child: IconButton(
                key: const Key('contacts.add'),
                tooltip: s.newContact,
                onPressed: onAdd,
                icon: Icon(SadoIcons.of(context).add, color: p.accent, size: 28),
              ),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TextField(
            key: const Key('contacts.search'),
            controller: search,
            onChanged: onSearch,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: s.searchHint,
              prefixIcon: Icon(SadoIcons.of(context).search, color: p.muted),
              isDense: true,
            ),
          ),
        ),
      ],
    );
  }
}

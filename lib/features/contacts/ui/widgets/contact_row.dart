import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/strings.dart';
import '../../../../core/models/contact.dart';
import '../../../../core/theme/sado_icons.dart';
import '../../../../core/theme/sado_style.dart';
import '../../../../core/utils/formatting.dart';
import '../../../../core/widgets/avatar.dart';

/// Строка контакта: аватар, имя, под ним статус или номер, справа — кнопка «позвонить».
///
/// Для программы чтения с экрана строка — одна остановка: имя и статус, двойное нажатие — «позвонить»
/// (это и подсказка к нажатию). Кнопка справа делает то же, что нажатие на строку, поэтому отдельно не
/// озвучивается: иначе в длинном списке на каждый контакт приходилось бы по две остановки, и вторая — безымянное
/// «Позвонить» без имени. «Изменить» и «Удалить» своего контакта — в действиях строки, без долгого нажатия и меню.
class ContactRow extends StatelessWidget {
  const ContactRow({
    super.key,
    required this.contact,
    required this.onCall,
    this.onLongPress,
    this.onEdit,
    this.onDelete,
    this.presence,
  });

  final Contact contact;

  /// Статус номера, если он известен; иначе под именем показываем просто номер.
  final Presence? presence;
  final VoidCallback onCall;

  /// Нет у контактов из телефона и справочника: их здесь не изменить.
  final VoidCallback? onLongPress;

  /// «Изменить» и «Удалить» для программы чтения с экрана; null — действия нет.
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final p = SadoStyle.of(context).palette;
    final ic = SadoIcons.of(context);
    final (String? status, Color color) = switch (presence) {
      Presence.free => (s.statusFree, p.success),
      Presence.busy => (s.statusBusy, p.danger),
      Presence.offline => (s.statusOffline, p.muted),
      null => (contact.isGroup ? s.group : null, p.muted),
    };

    // Пустые действия (у чужих контактов) в список не попадают.
    final actions = <CustomSemanticsAction, VoidCallback>{
      CustomSemanticsAction(label: s.editContact): ?onEdit,
      CustomSemanticsAction(label: s.delete): ?onDelete,
    };
    return Semantics(
      container: true,
      onTapHint: s.call,
      customSemanticsActions: actions.isEmpty ? null : actions,
      child: InkWell(
        onTap: onCall,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 9, 6, 9),
          child: Row(
            children: [
              Avatar(name: contact.name, icon: contact.isGroup ? ic.group : null),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      contact.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 16, color: p.text),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      status == null ? formatNumber(contact.number) : '$status · ${formatNumber(contact.number)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: color),
                    ),
                  ],
                ),
              ),
              ExcludeSemantics(
                child: IconButton(
                  onPressed: onCall,
                  icon: Icon(ic.call, color: p.go),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

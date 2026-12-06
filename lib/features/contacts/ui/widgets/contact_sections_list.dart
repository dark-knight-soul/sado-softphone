import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/strings.dart';
import '../../../../core/models/contact.dart';
import '../../../../core/theme/sado_style.dart';
import '../../../../core/widgets/list_group.dart';
import '../../../../core/widgets/section_label.dart';
import '../../state/contact_list_items.dart';
import '../../state/contact_status_controller.dart';
import 'contact_row.dart';

/// Список контактов по разделам: свои, коллеги из справочника АТС по отделам, группы, контакты телефона.
/// Если показывать нечего — надпись посередине: «контактов пока нет» или «ничего не нашлось».
///
/// Строится по мере прокрутки: на экране и рядом с ним — пара десятков строк, сколько бы контактов ни было.
class ContactSectionsList extends StatelessWidget {
  const ContactSectionsList({
    super.key,
    required this.items,
    required this.nothingAtAll,
    required this.topPadding,
    required this.onCall,
    required this.onMenu,
    required this.onEdit,
    required this.onDelete,
  });

  /// Строки списка по порядку: заголовки разделов и контакты (см. `contactListItemsProvider`).
  final List<ContactListItem> items;

  /// Контактов нет вовсе (а не «поиск ничего не нашёл») — от этого зависит надпись вместо пустого списка.
  final bool nothingAtAll;

  /// Отступ над списком.
  final double topPadding;
  final ValueChanged<Contact> onCall;

  /// Долгое нажатие на свой контакт: изменить или удалить.
  final ValueChanged<Contact> onMenu;

  /// Те же «изменить» и «удалить» своего контакта, но без меню — действиями программы чтения с экрана.
  final ValueChanged<Contact> onEdit;
  final ValueChanged<Contact> onDelete;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return _Empty(nothingAtAll: nothingAtAll);
    return ListView.builder(
      padding: EdgeInsets.only(top: topPadding, bottom: 16),
      itemCount: items.length,
      itemBuilder: (context, index) => switch (items[index]) {
        final ContactHeaderItem header => _Header(header),
        final ContactRowItem row => ListGroupRow(
          first: row.first,
          last: row.last,
          child: switch (row.source) {
            // Свои контакты: с меню «изменить / удалить». У образца для знакомства статус записан в самом
            // контакте — он виден, пока АТС не сообщила свой.
            ContactSource.own => _StatusRow(
              contact: row.contact,
              fallback: row.contact.presence,
              onCall: onCall,
              onMenu: onMenu,
              onEdit: onEdit,
              onDelete: onDelete,
            ),
            // Коллеги из справочника АТС: их нельзя изменить или удалить, поэтому без меню.
            ContactSource.colleague => _StatusRow(contact: row.contact, onCall: onCall),
            // Адресная книга телефона: только чтение, статусов у этих номеров нет.
            ContactSource.phone => ContactRow(contact: row.contact, onCall: () => onCall(row.contact)),
          },
        ),
      },
    );
  }
}

/// Заголовок раздела: слова берутся из перевода, у отдела из справочника — его название.
class _Header extends StatelessWidget {
  const _Header(this.header);

  final ContactHeaderItem header;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final department = header.department;
    return SectionLabel(
      switch (header.kind) {
        ContactHeaderKind.myContacts => s.myContacts,
        ContactHeaderKind.employees => s.employees,
        ContactHeaderKind.groups => s.departments,
        ContactHeaderKind.fromPhone => s.fromPhone,
        ContactHeaderKind.department => department!,
      },
      // По этому ключу раздел отдела находят тесты (раньше ключ стоял на карточке отдела целиком).
      key: department == null ? null : Key('contacts.department.$department'),
    );
  }
}

/// Строка контакта со статусом от АТС (свободен, говорит, не в сети). Статус своего номера строка читает
/// сама: когда он меняется, перерисовывается только она, а не весь список.
class _StatusRow extends ConsumerWidget {
  const _StatusRow({
    required this.contact,
    required this.onCall,
    this.onMenu,
    this.onEdit,
    this.onDelete,
    this.fallback,
  });

  final Contact contact;

  /// Что показать, пока АТС статус не сообщила.
  final Presence? fallback;
  final ValueChanged<Contact> onCall;

  /// null — контакт не свой: у строки нет меню и действий «изменить / удалить».
  final ValueChanged<Contact>? onMenu;
  final ValueChanged<Contact>? onEdit;
  final ValueChanged<Contact>? onDelete;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final presence = ref.watch(contactStatusProvider.select((statuses) => statuses[contact.number]));
    final (menu, edit, delete) = (onMenu, onEdit, onDelete);
    return ContactRow(
      contact: contact,
      presence: presence ?? fallback,
      onCall: () => onCall(contact),
      onLongPress: menu == null ? null : () => menu(contact),
      onEdit: edit == null ? null : () => edit(contact),
      onDelete: delete == null ? null : () => delete(contact),
    );
  }
}

/// Надпись вместо списка: пусто, потому что ничего не нашлось, или потому что контактов ещё нет вовсе.
class _Empty extends StatelessWidget {
  const _Empty({required this.nothingAtAll});

  final bool nothingAtAll;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Text(
          nothingAtAll ? s.noContacts : s.nothingFound,
          key: Key(nothingAtAll ? 'contacts.empty' : 'contacts.notFound'),
          textAlign: TextAlign.center,
          style: TextStyle(color: SadoStyle.of(context).palette.muted, fontSize: 15),
        ),
      ),
    );
  }
}

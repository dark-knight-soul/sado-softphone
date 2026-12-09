import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/strings.dart';
import '../../../core/models/contact.dart';
import '../../../core/settings/settings_controller.dart';
import '../../../core/theme/sado_icons.dart';
import '../../../core/theme/sado_style.dart';
import '../../../session/session_controller.dart';
import '../state/contact_list_items.dart';
import '../state/contact_sections.dart';
import '../state/contact_status_controller.dart';
import '../state/contacts_controller.dart';
import '../state/contacts_query_controller.dart';
import '../state/phone_contact_list_controller.dart';
import '../state/phone_contacts_denied_controller.dart';
import 'contact_form.dart';
import 'phone_contacts_access.dart';
import 'widgets/contact_sections_list.dart';
import 'widgets/contacts_header.dart';

/// Контакты: своя записная книжка с поиском по имени и номеру.
class ContactsScreen extends ConsumerStatefulWidget {
  const ContactsScreen({super.key, required this.onCall});

  /// Позвонить контакту. Сам звонок начинает тот, кто показывает экран (главный экран приложения):
  /// контакты о звонках ничего не знают.
  final void Function(String number, {String? name}) onCall;

  @override
  ConsumerState<ContactsScreen> createState() => _ContactsScreenState();
}

class _ContactsScreenState extends ConsumerState<ContactsScreen> {
  /// Поле поиска. Сама строка поиска одна на всё приложение — `contactsQueryProvider`: в стиле «Материал»
  /// её набирают в верхней строке главного экрана, в остальных — в поле этого экрана.
  late final TextEditingController _search = TextEditingController(text: ref.read(contactsQueryProvider));

  @override
  void initState() {
    super.initState();
    // Строку поиска могли поменять не отсюда (верхняя строка «Материала») — держим своё поле в согласии с ней.
    ref.listenManual(contactsQueryProvider, (_, next) {
      if (_search.text != next) _search.text = next;
    });
    // Справочник сотрудников здесь не запрашиваем: экран строится вместе с главным экраном, ещё до того как
    // человек открыл вкладку. Обновить справочник просит главный экран, когда вкладку действительно открыли.
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// Долгое нажатие на контакт: изменить или удалить.
  Future<void> _menu(Contact contact) async {
    final s = S.of(context);
    final p = SadoStyle.of(context).palette;
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              key: const Key('contact.edit'),
              title: Text(s.editContact),
              onTap: () => Navigator.of(context).pop('edit'),
            ),
            ListTile(
              key: const Key('contact.delete'),
              title: Text(s.delete, style: TextStyle(color: p.danger)),
              onTap: () => Navigator.of(context).pop('delete'),
            ),
            // Запас снизу, чтобы последняя строка не прижималась к полоске жестов.
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (action == 'edit') await _edit(contact);
    if (action == 'delete') _delete(contact);
  }

  Future<void> _edit(Contact contact) => showContactForm(context, ref, existing: contact);

  /// Удаляет свой контакт без вопроса «вы уверены?», но с возможностью передумать: «Контакт удалён · Вернуть».
  void _delete(Contact contact) {
    final s = S.of(context);
    final index = ref.read(contactsProvider.notifier).remove(contact);
    if (index < 0) return;
    // Обычно сообщение уходит само через несколько секунд. С программой чтения с экрана оно остаётся, пока его
    // не закроют (крестик) или не нажмут «Вернуть»: до кнопки ещё нужно дойти.
    final reader = MediaQuery.accessibleNavigationOf(context);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(s.contactDeleted),
          persist: reader,
          showCloseIcon: reader,
          action: SnackBarAction(
            key: const Key('contact.undo'),
            label: s.undo,
            // Экрана уже нет (например, вышли из учётной записи) — возвращать контакт некуда.
            onPressed: () {
              if (mounted) ref.read(contactsProvider.notifier).restore(contact, index);
            },
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    // В стиле «Материал» поиск и заголовок стоят в общей верхней строке главного экрана (см. HomeShell).
    final unifiedHome = SadoStyle.of(context).unifiedHome;
    // Списки уже отобраны строкой поиска и разложены по разделам (`contactSectionsProvider`), а разделы —
    // в один список строк (`contactListItemsProvider`).
    final items = ref.watch(contactListItemsProvider);
    final nothingAtAll = ref.watch(contactSectionsProvider.select((v) => v.nothingAtAll));
    final canOfferPhone = phoneContactsAvailable(ref.watch(sessionProvider));
    final phoneOn = ref.watch(settingsProvider.select((v) => v.phoneContacts));
    // Показ включён, но доступ к контактам в телефоне отозвали — они пропали бы молча. Снова предлагаем кнопку.
    final phoneDenied = ref.watch(phoneContactsDeniedProvider);
    // Статусы от АТС (свободен, говорит, не в сети) каждая строка читает сама. Здесь на них только
    // подписываемся, не перестраивая экран: так движок начинает следить за номерами сразу, как раньше,
    // а не когда на экране окажется первая строка со статусом.
    ref.listen(contactStatusProvider, (_, _) {});

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ContactsHeader(
          unifiedHome: unifiedHome,
          search: _search,
          onSearch: (v) => ref.read(contactsQueryProvider.notifier).set(v),
          onAdd: () => showContactForm(context, ref),
        ),
        // Адресная книга телефона ещё не подключена (или к ней больше нет доступа) — предлагаем её показать.
        if (canOfferPhone && (!phoneOn || phoneDenied))
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.only(left: 12),
              child: TextButton.icon(
                key: const Key('contacts.phone'),
                // Не дали разрешение — внизу экрана сообщение, где его дать.
                onPressed: () => askPhoneContacts(context, ref),
                icon: Icon(SadoIcons.of(context).phoneBook, size: 20),
                label: Text(s.showPhoneContacts, style: const TextStyle(fontSize: 15)),
              ),
            ),
          ),
        Expanded(
          child: ContactSectionsList(
            items: items,
            nothingAtAll: nothingAtAll,
            topPadding: unifiedHome ? 0 : 12,
            onCall: (c) => widget.onCall(c.number, name: c.name),
            onMenu: _menu,
            onEdit: _edit,
            onDelete: _delete,
          ),
        ),
      ],
    );
  }
}

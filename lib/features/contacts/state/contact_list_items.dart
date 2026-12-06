import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/contact.dart';
import 'contact_sections.dart';

/// Одна строка списка контактов на экране: заголовок раздела или контакт.
///
/// Список «плоский» — заголовок, контакт, контакт, заголовок… — чтобы экран строил только те строки, что
/// видны (`ListView.builder`): контактов из телефона бывает несколько тысяч.
@immutable
sealed class ContactListItem {
  const ContactListItem();
}

/// Какой заголовок раздела показать. Сами слова подставляет экран: они зависят от языка.
enum ContactHeaderKind {
  /// «Свои контакты» — когда ниже идёт справочник сотрудников с АТС.
  myContacts,

  /// «Сотрудники» — свои контакты над своими же группами, а также коллеги без отдела.
  employees,

  /// «Отделы» — свои контакты-группы.
  groups,

  /// «Из телефона» — адресная книга телефона.
  fromPhone,

  /// Отдел из справочника АТС: заголовок — его название ([ContactHeaderItem.department]).
  department,
}

/// Заголовок раздела.
class ContactHeaderItem extends ContactListItem {
  const ContactHeaderItem(this.kind, {this.department});

  final ContactHeaderKind kind;

  /// Название отдела — только у [ContactHeaderKind.department].
  final String? department;
}

/// Откуда контакт. От этого зависит, что с ним можно делать и откуда брать статус.
enum ContactSource {
  /// Свой контакт: его можно изменить или удалить.
  own,

  /// Коллега из справочника АТС: только позвонить.
  colleague,

  /// Из адресной книги телефона: только позвонить, статуса нет.
  phone,
}

/// Контакт в списке. [first] и [last] — первая и последняя ли это строка своего раздела: по ним экран
/// рисует разделители и скруглённые углы карточки раздела.
class ContactRowItem extends ContactListItem {
  const ContactRowItem(this.contact, this.source, {required this.first, required this.last});

  final Contact contact;
  final ContactSource source;
  final bool first;
  final bool last;
}

/// Раскладывает разделы в один список строк в том порядке, в каком они идут на экране: свои контакты,
/// коллеги из справочника АТС по отделам, свои группы, контакты телефона.
List<ContactListItem> contactListItemsOf(ContactSections v) {
  final items = <ContactListItem>[];
  void rows(List<Contact> contacts, ContactSource source) {
    for (var i = 0; i < contacts.length; i++) {
      items.add(ContactRowItem(contacts[i], source, first: i == 0, last: i == contacts.length - 1));
    }
  }

  if (v.people.isNotEmpty) {
    // Заголовок нужен, только когда ниже идут другие разделы.
    if (v.departments.isNotEmpty) {
      items.add(const ContactHeaderItem(ContactHeaderKind.myContacts));
    } else if (v.groups.isNotEmpty) {
      items.add(const ContactHeaderItem(ContactHeaderKind.employees));
    }
    rows(v.people, ContactSource.own);
  }
  for (final MapEntry(key: department, value: colleagues) in v.departments.entries) {
    items.add(
      department.isEmpty
          ? const ContactHeaderItem(ContactHeaderKind.employees, department: '')
          : ContactHeaderItem(ContactHeaderKind.department, department: department),
    );
    rows(colleagues, ContactSource.colleague);
  }
  if (v.groups.isNotEmpty) {
    items.add(const ContactHeaderItem(ContactHeaderKind.groups));
    rows(v.groups, ContactSource.own);
  }
  if (v.phone.isNotEmpty) {
    items.add(const ContactHeaderItem(ContactHeaderKind.fromPhone));
    rows(v.phone, ContactSource.phone);
  }
  return items;
}

/// Строки экрана контактов. Пересчитываются вместе с разделами (`contactSectionsProvider`): когда меняется
/// строка поиска, свои контакты, справочник АТС или контакты телефона. От статусов коллег не зависят —
/// статус каждая строка читает сама, поэтому смена статуса одного номера не трогает остальной список.
final contactListItemsProvider = Provider<List<ContactListItem>>(
  (ref) => contactListItemsOf(ref.watch(contactSectionsProvider)),
);

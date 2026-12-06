import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/contact.dart';
import '../../../core/utils/phone_number.dart';
import 'contacts_controller.dart';
import 'contacts_query_controller.dart';
import 'directory_controller.dart';
import 'directory_data.dart';

/// То, что показывает экран контактов: все списки, уже отобранные строкой поиска и разложенные по разделам.
@immutable
class ContactSections {
  const ContactSections({
    required this.people,
    required this.groups,
    required this.departments,
    required this.phone,
    required this.nothingAtAll,
  });

  /// Свои контакты — люди.
  final List<Contact> people;

  /// Свои контакты — группы (отделы, записанные как один номер).
  final List<Contact> groups;

  /// Коллеги из справочника АТС по отделам, в порядке сервера. Ключ — название отдела (пустое — без отдела).
  /// Тех, кто уже есть в своих контактах, здесь нет.
  final Map<String, List<Contact>> departments;

  /// Контакты из адресной книги телефона.
  final List<Contact> phone;

  /// Контактов нет вовсе — ни своих, ни в справочнике, ни из телефона. Нужен, чтобы отличить
  /// «ничего не нашлось» от «контактов пока нет».
  final bool nothingAtAll;

  /// Показывать нечего: либо контактов нет ([nothingAtAll]), либо поиск ничего не нашёл.
  bool get isEmpty => people.isEmpty && groups.isEmpty && phone.isEmpty && departments.isEmpty;
}

/// Строка поиска, разобранная один раз на все контакты.
class _Query {
  _Query(String raw) : text = raw.trim().toLowerCase(), digits = looksLikeNumber(raw.trim()) ? digitsOf(raw) : '';

  /// Для поиска по имени: без пробелов по краям и в нижнем регистре.
  final String text;

  /// Для поиска по номеру: только цифры запроса. Пусто — запрос не похож на номер (в нём буквы или нет
  /// ни одной цифры), по номеру не ищем.
  final String digits;

  /// Подходит ли контакт: имя содержит запрос (без учёта регистра) или цифры номера содержат цифры запроса.
  /// Номера из адресной книги приходят как записаны («+998 90 123-45-67») — сравниваем только цифры.
  bool matches(Contact c) =>
      text.isEmpty || c.name.toLowerCase().contains(text) || (digits.isNotEmpty && digitsOf(c.number).contains(digits));
}

/// Разделы экрана контактов с учётом строки поиска (`contactsQueryProvider`). Пересчитывается, когда меняется
/// строка поиска, свои контакты, справочник АТС или контакты телефона.
final contactSectionsProvider = Provider<ContactSections>((ref) {
  final query = _Query(ref.watch(contactsQueryProvider));
  final all = ref.watch(contactsProvider);
  // Справочник АТС по отделам, в порядке сервера. Тех, кто уже есть в своих контактах, не повторяем. Номера
  // сравниваем так же, как для контактов телефона (`visiblePhoneContactsProvider`): без пробелов и дефисов.
  final own = {for (final c in all) normalizeNumber(c.number)};
  final directory = ref.watch(directoryProvider)?.entries ?? const <DirectoryEntry>[];
  final departments = <String, List<Contact>>{};
  for (final e in directory) {
    if (own.contains(normalizeNumber(e.number))) continue;
    final c = Contact(name: e.name, number: e.number);
    if (query.matches(c)) (departments[e.department] ??= []).add(c);
  }
  final phoneAll = ref.watch(visiblePhoneContactsProvider);
  return ContactSections(
    people: all.where((c) => !c.isGroup && query.matches(c)).toList(),
    groups: all.where((c) => c.isGroup && query.matches(c)).toList(),
    departments: departments,
    phone: phoneAll.where(query.matches).toList(),
    nothingAtAll: all.isEmpty && phoneAll.isEmpty && directory.isEmpty,
  );
});

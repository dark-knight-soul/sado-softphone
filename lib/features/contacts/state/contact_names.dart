import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/contact.dart';
import '../../../core/utils/phone_number.dart';
import 'contacts_controller.dart';
import 'directory_controller.dart';
import 'directory_data.dart';
import 'phone_contact_list_controller.dart';

/// Имена по номерам из трёх источников сразу. Это снимок на один момент: когда любой из источников
/// меняется, [contactNamesProvider] отдаёт новый.
@immutable
class ContactNames {
  ContactNames({required List<Contact> own, required List<DirectoryEntry> colleagues, required List<Contact> phone}) {
    // Если номер записан дважды, берём первое имя, как раньше при переборе списка, — поэтому putIfAbsent.
    // Свои контакты, как и контакты телефона, — по номеру без пробелов, скобок и дефисов: человек мог записать
    // «+998 90 123-45-67», а звонок приходит с «+998901234567».
    for (final c in own) {
      final digits = normalizeNumber(c.number);
      if (digits.isNotEmpty) _own.putIfAbsent(digits, () => c.name);
    }
    for (final e in colleagues) {
      _colleagues.putIfAbsent(e.number, () => e.name);
    }
    for (final c in phone) {
      _phone.putIfAbsent(normalizeNumber(c.number), () => c.name);
    }
  }

  final _own = <String, String>{};
  final _colleagues = <String, String>{};
  final _phone = <String, String>{};

  /// Имя по номеру или null, если номер никому не известен. Порядок поиска:
  ///
  ///  1. свои контакты — так человека назвал сам пользователь;
  ///  2. справочник АТС — имя коллеги, даже если его нет в своих контактах;
  ///  3. контакты телефона.
  ///
  /// Свои контакты и контакты телефона пишут по-разному («+998 90 123-45-67»), поэтому их сравниваем
  /// по цифрам, звёздочке и решётке (плюс в начале значим: «+998…» и «998…» — разные номера, а «*55» и «55» —
  /// тоже разные, см. `normalizeNumber`).
  /// Справочник АТС отдаёт номера в одном виде — его сравниваем буква в букву.
  String? nameOf(String number) {
    if (number.isEmpty) return null;
    final digits = normalizeNumber(number);
    final own = digits.isEmpty ? null : _own[digits];
    if (own != null) return own;
    final colleague = _colleagues[number];
    if (colleague != null) return colleague;
    return digits.isEmpty ? null : _phone[digits];
  }
}

/// Определитель имён: по номеру говорит, как зовут человека. Следит за своими контактами, справочником АТС
/// и контактами телефона — когда любой из них догрузился или изменился, экраны, которые смотрят на этот
/// провайдер (история, звонок), перерисовываются с новыми именами.
final contactNamesProvider = Provider<ContactNames>(
  (ref) => ContactNames(
    own: ref.watch(contactsProvider),
    colleagues: ref.watch(directoryProvider.select((d) => d?.entries)) ?? const [],
    phone: ref.watch(phoneContactListProvider),
  ),
);

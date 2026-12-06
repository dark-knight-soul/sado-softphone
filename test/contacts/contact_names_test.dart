// Имена по номерам (ContactNames): свои контакты, справочник АТС и контакты телефона — кто главнее
// и как сравниваются номера, записанные по-разному.
import 'package:flutter_test/flutter_test.dart';
import 'package:sado/core/models/contact.dart';
import 'package:sado/features/contacts/state/contact_names.dart';
import 'package:sado/features/contacts/state/directory_data.dart';

void main() {
  test('свой контакт, записанный с пробелами и дефисами, находится по номеру звонка', () {
    final names = ContactNames(
      own: const [Contact(name: 'Зафар', number: '+998 90 123-45-67')],
      colleagues: const [],
      phone: const [],
    );
    expect(names.nameOf('+998901234567'), 'Зафар');
    expect(names.nameOf('+998 (90) 123 45 67'), 'Зафар');
    // Плюс в начале значим — так же, как у контактов телефона (см. phone_contacts_test.dart).
    expect(names.nameOf('998901234567'), isNull);
  });

  test('и наоборот: свой контакт записан слитно, а номер звонка — с пробелами', () {
    final names = ContactNames(
      own: const [Contact(name: 'Склад', number: '1010')],
      colleagues: const [],
      phone: const [],
    );
    expect(names.nameOf('10 10'), 'Склад');
    expect(names.nameOf('1010'), 'Склад');
  });

  test('порядок: свой контакт главнее справочника, справочник — главнее телефона', () {
    final names = ContactNames(
      own: const [Contact(name: 'Вера (своя)', number: '10-20')],
      colleagues: const [
        DirectoryEntry(number: '1020', name: 'Вера Пак'),
        DirectoryEntry(number: '1030', name: 'Касса'),
      ],
      phone: const [
        Contact(name: 'Касса из телефона', number: '1030'),
        Contact(name: 'Только в телефоне', number: '1040'),
      ],
    );
    expect(names.nameOf('1020'), 'Вера (своя)');
    expect(names.nameOf('1030'), 'Касса');
    expect(names.nameOf('1040'), 'Только в телефоне');
    expect(names.nameOf('1050'), isNull);
    expect(names.nameOf(''), isNull);
  });

  test('свой «*55» (код АТС) и коллега «55» — разные номера: имя коллеги своё, код его не перекрывает', () {
    final names = ContactNames(
      own: const [Contact(name: 'Код записи', number: '*55')],
      colleagues: const [DirectoryEntry(number: '55', name: 'Охрана')],
      phone: const [Contact(name: 'Решётка', number: '55#')],
    );
    expect(names.nameOf('55'), 'Охрана');
    expect(names.nameOf('*55'), 'Код записи');
    expect(names.nameOf('* 55'), 'Код записи');
    expect(names.nameOf('55#'), 'Решётка');
  });

  test('номер записан дважды — берётся первое имя', () {
    final names = ContactNames(
      own: const [
        Contact(name: 'Первый', number: '+998 90 123 45 67'),
        Contact(name: 'Второй', number: '+998901234567'),
      ],
      colleagues: const [],
      phone: const [],
    );
    expect(names.nameOf('+998901234567'), 'Первый');
  });
}

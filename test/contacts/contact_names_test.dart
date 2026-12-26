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
    expect(names.nameOf('+998 (90) 123 45 67', dialed: true), 'Зафар');
    // Плюс в начале значим — так же, как у контактов телефона (см. phone_contacts_test.dart).
    expect(names.nameOf('998901234567'), isNull);
  });

  test('и наоборот: свой контакт записан слитно, а номер звонка — с пробелами', () {
    final names = ContactNames(
      own: const [Contact(name: 'Склад', number: '1010')],
      colleagues: const [],
      phone: const [],
    );
    expect(names.nameOf('10 10', dialed: true), 'Склад');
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
    expect(names.nameOf('* 55', dialed: true), 'Код записи');
    expect(names.nameOf('55#'), 'Решётка');
  });

  test('звонящий с лишними знаками в номере не получает имя сотрудника с похожими цифрами', () {
    const copied = '\u202A71\u2011200/3040\u202C';
    final names = ContactNames(
      own: const [
        Contact(name: 'Директор', number: '1003'),
        Contact(name: 'Продажи', number: 'sales-2'),
      ],
      colleagues: const [],
      phone: const [
        Contact(name: 'Мама', number: '+998 90 123-45-67'),
        Contact(name: 'Из письма', number: copied),
      ],
    );
    for (final fake in [
      ...['x1003', '1003x', '1_003', '1003@evil', 'Директор 1003', '+998901234567a'],
      ...['1-003', '1.003', '(1003)', '1003-', '10+03', '1 003', '+99890-1234567'],
    ]) {
      expect(names.nameOf(fake), isNull, reason: fake);
    }
    expect(names.nameOf('2'), isNull, reason: '«sales-2» — это не номер 2');
    expect(names.nameOf('sales-2'), 'Продажи');
    // Сами звоним контакту, чей номер скопирован со скрытыми знаками: номер тот же — имя то же.
    expect(names.nameOf(copied, dialed: true), 'Из письма');
    expect(names.nameOf('1003'), 'Директор');
    expect(names.nameOf('+998901234567'), 'Мама');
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

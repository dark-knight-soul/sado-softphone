import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sado/core/models/contact.dart';
import 'package:sado/core/settings/settings_controller.dart';
import 'package:sado/core/utils/phone_number.dart';
import 'package:sado/features/calls/state/call_controller.dart';
import 'package:sado/features/contacts/state/contact_names.dart';
import 'package:sado/features/contacts/state/phone_contact_list_controller.dart';
import 'package:sado/platform/phone_book.dart';
import 'package:sado/platform/phone_book_provider.dart';

import '../support/actions.dart';
import '../support/pump_app.dart';

/// Адресная книга телефона из памяти: разрешение и список задаются тестом.
class FakePhoneBook extends PhoneBook {
  FakePhoneBook(this.items, {this.allowed = false, this.grantOnRequest = true});

  final List<Contact> items;
  bool allowed;

  /// Что ответит человек на вопрос о разрешении.
  bool grantOnRequest;
  int requests = 0;

  @override
  Future<bool> granted() async => allowed;

  @override
  Future<bool> request() async {
    requests++;
    allowed = grantOnRequest;
    return allowed;
  }

  @override
  Future<List<Contact>> list() async => items;
}

const _phoneBook = [
  Contact(name: 'Зафар Телефонов', number: '+998 90 123-45-67'),
  Contact(name: 'Алина Книгина', number: '+998 71 200-00-01'),
  Contact(name: 'Алина Книгина', number: '+998 71 200-00-02'),
];

/// Как `pumpApp`, но с подменой адресной книги телефона; сразу открывает вкладку контактов.
Future<void> pumpWithPhone(
  WidgetTester tester,
  FakePhoneBook phone, {
  Map<String, Object> saved = realAccount,
  Size size = const Size(390, 844),
}) async {
  await pumpApp(
    tester,
    saved: saved,
    savedPassword: saved == demoAccount ? null : 'secret',
    size: size,
    overrides: [phoneBookProvider.overrideWithValue(phone)],
  );
  await tester.tap(find.byKey(tabKey(AppTab.contacts)));
  await tester.pumpAndSettle();
}

Future<void> _enable(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('contacts.phone')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('по умолчанию выключено: кнопка есть, контактов телефона нет', (tester) async {
    final phone = FakePhoneBook(_phoneBook, allowed: true);
    await pumpWithPhone(tester, phone);
    expect(find.byKey(const Key('contacts.phone')), findsOneWidget);
    expect(find.text('Показать контакты телефона'), findsOneWidget);
    expect(find.text('Из телефона'), findsNothing);
    expect(find.text('Зафар Телефонов'), findsNothing);
  });

  testWidgets('разрешили: раздел «Из телефона», поиск фильтрует, у контакта с двумя номерами две строки', (
    tester,
  ) async {
    final phone = FakePhoneBook(_phoneBook);
    await pumpWithPhone(tester, phone);
    await _enable(tester);

    expect(phone.requests, 1);
    expect(find.byKey(const Key('contacts.phone')), findsNothing);
    expect(find.text('Из телефона'), findsOneWidget);
    expect(find.text('Зафар Телефонов'), findsOneWidget);
    expect(find.text('Алина Книгина'), findsNWidgets(2));
    // Сортировка по имени: «Алина» выше «Зафара».
    expect(
      tester.getTopLeft(find.text('Зафар Телефонов')).dy,
      greaterThan(tester.getTopLeft(find.text('Алина Книгина').first).dy),
    );

    await tester.enterText(find.byKey(const Key('contacts.search')), 'зафар');
    await tester.pumpAndSettle();
    expect(find.text('Зафар Телефонов'), findsOneWidget);
    expect(find.text('Алина Книгина'), findsNothing);
  });

  testWidgets('поиск по цифрам находит номер, записанный в телефоне с пробелами и дефисами', (tester) async {
    await pumpWithPhone(tester, FakePhoneBook(_phoneBook));
    await _enable(tester);
    Future<void> search(String query) async {
      await tester.enterText(find.byKey(const Key('contacts.search')), query);
      await tester.pumpAndSettle();
    }

    // В книге — «+998 90 123-45-67»: цифры подряд, с плюсом и в другой записи — всё находит его.
    for (final query in ['901234567', '+99890', '90 123 45', '123-45-67', '(90) 1234']) {
      await search(query);
      expect(find.text('Зафар Телефонов'), findsOneWidget, reason: query);
      expect(find.text('Алина Книгина'), findsNothing, reason: query);
    }
    // Общая часть номеров — оба номера Алины.
    await search('71 200 00');
    expect(find.text('Алина Книгина'), findsNWidgets(2));
    expect(find.text('Зафар Телефонов'), findsNothing);
  });

  testWidgets('запрос с буквами по номеру не ищет: цифра в нём не находит контакты «по номеру» случайно', (
    tester,
  ) async {
    await pumpWithPhone(tester, FakePhoneBook(_phoneBook));
    await _enable(tester);
    // «Алина 9»: имени такого нет, а цифра 9 есть во всех номерах — найтись не должно ничего.
    for (final query in ['алина 9', 'a1', 'Зафар 4', 'x']) {
      await tester.enterText(find.byKey(const Key('contacts.search')), query);
      await tester.pumpAndSettle();
      expect(find.text('Зафар Телефонов'), findsNothing, reason: query);
      expect(find.text('Алина Книгина'), findsNothing, reason: query);
      expect(find.text('Никого не нашлось'), findsOneWidget, reason: query);
    }
    // По имени поиск работает как раньше.
    await tester.enterText(find.byKey(const Key('contacts.search')), 'алина');
    await tester.pumpAndSettle();
    expect(find.text('Алина Книгина'), findsNWidgets(2));
  });

  test('цифры номера и «похоже ли на номер»', () {
    expect(digitsOf('+998 (90) 123-45-67'), '998901234567');
    expect(digitsOf('Азиз'), '');
    expect(looksLikeNumber('+998 90 123-45-67'), isTrue);
    expect(looksLikeNumber('*3 1002#'), isTrue);
    expect(looksLikeNumber('Азиз 1'), isFalse);
    expect(looksLikeNumber('+ - ( )'), isFalse, reason: 'без единой цифры');
    expect(looksLikeNumber(''), isFalse);
  });

  testWidgets('нажатие на контакт телефона звонит; долгое нажатие меню не открывает', (tester) async {
    await pumpWithPhone(tester, FakePhoneBook(_phoneBook));
    await _enable(tester);

    // Долгое удержание меню не открывает (звонок при этом начинается, как при обычном нажатии).
    await tester.longPress(find.text('Зафар Телефонов'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const Key('contact.edit')), findsNothing);
    final container = containerOf(tester);
    final call = container.read(callProvider);
    expect(call?.number, '+998 90 123-45-67');
    expect(call?.name, 'Зафар Телефонов');
    container.read(callProvider.notifier).hangUp();
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('отказали: всё остаётся выключенным, а внизу экрана — почему и где дать доступ', (tester) async {
    final phone = FakePhoneBook(_phoneBook, grantOnRequest: false);
    await pumpWithPhone(tester, phone);
    await _enable(tester);

    expect(phone.requests, 1);
    expect(find.byKey(const Key('contacts.phone')), findsOneWidget);
    expect(find.text('Из телефона'), findsNothing);
    final container = containerOf(tester);
    expect(container.read(settingsProvider).phoneContacts, isFalse);
    // Без сообщения нажатие выглядело бы так, будто кнопка не работает.
    expect(find.text('Нет доступа к контактам. Разрешите его в настройках телефона'), findsOneWidget);
  });

  testWidgets('разрешили: сообщения об отказе нет', (tester) async {
    await pumpWithPhone(tester, FakePhoneBook(_phoneBook));
    await _enable(tester);
    expect(find.text('Из телефона'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('переключатель в настройках: отказали — он остаётся выключенным, внизу — сообщение', (tester) async {
    final phone = FakePhoneBook(_phoneBook, grantOnRequest: false);
    await pumpWithPhone(tester, phone);
    await tester.tap(find.byKey(tabKey(AppTab.more)));
    await tester.pumpAndSettle();
    final on = find.descendant(of: find.byKey(const Key('settings.phoneContacts')), matching: find.text('Включено'));
    await revealSetting(tester, on);
    await tester.tap(on);
    await tester.pumpAndSettle();

    expect(phone.requests, 1);
    expect(containerOf(tester).read(settingsProvider).phoneContacts, isFalse);
    expect(find.text('Нет доступа к контактам. Разрешите его в настройках телефона'), findsOneWidget);
  });

  testWidgets('доступ отозвали в телефоне: показ остаётся включённым, а кнопка «Показать контакты телефона» — снова', (
    tester,
  ) async {
    // Тесты идут в одном процессе: возвращаем приложению обычное состояние, что бы ни случилось.
    addTearDown(() => tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed));
    final phone = FakePhoneBook(_phoneBook);
    await pumpWithPhone(tester, phone);
    await _enable(tester);
    expect(find.text('Зафар Телефонов'), findsOneWidget);
    expect(find.byKey(const Key('contacts.phone')), findsNothing);

    // В настройках телефона доступ отозвали, человек вернулся в приложение.
    phone
      ..allowed = false
      ..grantOnRequest = false;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    final container = containerOf(tester);
    expect(find.text('Зафар Телефонов'), findsNothing);
    expect(find.byKey(const Key('contacts.phone')), findsOneWidget, reason: 'контакты не пропадают молча');
    expect(container.read(settingsProvider).phoneContacts, isTrue, reason: 'настройку не выключаем');

    // Нажали, но телефон снова не дал доступа — сообщение внизу, настройка по-прежнему включена.
    await _enable(tester);
    expect(phone.requests, 2);
    expect(find.text('Нет доступа к контактам. Разрешите его в настройках телефона'), findsOneWidget);
    expect(container.read(settingsProvider).phoneContacts, isTrue);

    // Разрешили — контакты вернулись, кнопка ушла.
    phone.grantOnRequest = true;
    await _enable(tester);
    expect(find.text('Зафар Телефонов'), findsOneWidget);
    expect(find.byKey(const Key('contacts.phone')), findsNothing);
  });

  testWidgets('тот же номер среди своих контактов: контакт телефона скрыт', (tester) async {
    final own = jsonEncode([
      {'name': 'Зафар Свой', 'number': '+998901234567'},
    ]);
    await pumpWithPhone(tester, FakePhoneBook(_phoneBook), saved: {...realAccount, 'contacts': own});
    await _enable(tester);

    expect(find.text('Зафар Свой'), findsOneWidget);
    expect(find.text('Зафар Телефонов'), findsNothing);
    expect(find.text('Алина Книгина'), findsNWidgets(2));
  });

  testWidgets('nameOf находит контакт телефона, номера сравниваются по цифрам', (tester) async {
    await pumpWithPhone(tester, FakePhoneBook(_phoneBook));
    await _enable(tester);
    final container = containerOf(tester);
    final nameOf = container.read(contactNamesProvider).nameOf;

    expect(nameOf('+998901234567'), 'Зафар Телефонов');
    expect(nameOf('+998 90 123-45-67', dialed: true), 'Зафар Телефонов');
    // Без плюса это другой номер.
    expect(nameOf('998901234567'), isNull);
    expect(nameOf('1234'), isNull);
    expect(normalizeNumber('+998 (90) 123-45-67'), '+998901234567');
    expect(normalizeNumber('8 800 555'), '8800555');
    // Звёздочка и решётка — часть номера (служебные коды АТС): «*55» и «55» — разные номера.
    expect(normalizeNumber('*55'), '*55');
    expect(normalizeNumber(' *3 10-02# '), '*31002#');
    expect(normalizeNumber('+998 #1'), '+998#1');
  });

  testWidgets('контакт телефона «*55» не отдаёт имя номеру «55»', (tester) async {
    await pumpWithPhone(tester, FakePhoneBook([const Contact(name: 'Код записи', number: '*55')]));
    await _enable(tester);
    final nameOf = containerOf(tester).read(contactNamesProvider).nameOf;
    expect(nameOf('*55'), 'Код записи');
    expect(nameOf('55'), isNull);
  });

  testWidgets('демонстрационная учётная запись: кнопки нет', (tester) async {
    await pumpWithPhone(tester, FakePhoneBook(_phoneBook, allowed: true), saved: demoAccount);
    expect(find.byKey(const Key('contacts.phone')), findsNothing);
    expect(find.text('Из телефона'), findsNothing);
  });

  testWidgets('выключатель в настройках прячет контакты телефона', (tester) async {
    await pumpWithPhone(tester, FakePhoneBook(_phoneBook));
    await _enable(tester);
    expect(find.text('Из телефона'), findsOneWidget);

    await tester.tap(find.byKey(tabKey(AppTab.more)));
    await tester.pumpAndSettle();
    final off = find.descendant(of: find.byKey(const Key('settings.phoneContacts')), matching: find.text('Выключено'));
    await revealSetting(tester, off);
    await tester.tap(off);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(tabKey(AppTab.contacts)));
    await tester.pumpAndSettle();
    expect(find.text('Из телефона'), findsNothing);
    expect(find.byKey(const Key('contacts.phone')), findsOneWidget);
  });

  testWidgets('раздел «Из телефона» помещается на экране 320×568', (tester) async {
    await pumpWithPhone(tester, FakePhoneBook(_phoneBook), size: const Size(320, 568));
    expect(tester.takeException(), isNull);
    await _enable(tester);
    expect(find.text('Из телефона'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('возврат в приложение: книга не изменилась — список прежний, ничего не пересчитывается', (tester) async {
    // Тесты идут в одном процессе: возвращаем приложению обычное состояние, что бы ни случилось.
    addTearDown(() => tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed));
    final phone = FakePhoneBook([..._phoneBook]);
    await pumpWithPhone(tester, phone);
    await _enable(tester);
    final container = containerOf(tester);
    final before = container.read(phoneContactListProvider);
    expect(before, hasLength(3));
    var changes = 0;
    final watch = container.listen(phoneContactListProvider, (_, _) => changes++);
    addTearDown(watch.close);

    Future<void> comeBack() async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
    }

    await comeBack();
    expect(changes, 0, reason: 'тот же список заново не объявляется');
    expect(identical(container.read(phoneContactListProvider), before), isTrue);

    // А если в книге что-то поменялось — новый список приходит.
    phone.items.add(const Contact(name: 'Борис Новый', number: '+998 90 000-00-09'));
    await comeBack();
    expect(changes, 1);
    expect(container.read(phoneContactListProvider), hasLength(4));
    expect(find.text('Борис Новый'), findsOneWidget);
  });
}

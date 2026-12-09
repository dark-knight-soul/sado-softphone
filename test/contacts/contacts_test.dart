// Контакты глазами человека: поиск, свои контакты и их имена в истории и на звонке.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sado/features/contacts/state/contacts_controller.dart';
import 'package:sado/session/session_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/actions.dart';
import '../support/pump_app.dart';

void main() {
  testWidgets('контакты (демонстрация): поиск по имени', (tester) async {
    await pumpApp(tester, saved: demoAccount);

    await tester.tap(find.byKey(tabKey(AppTab.contacts)));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('contacts.search')), 'бух');
    await tester.pumpAndSettle();
    expect(find.text('Бухгалтерия'), findsOneWidget);
    expect(find.text('Азиз Каримов'), findsNothing);
    await tester.enterText(find.byKey(const Key('contacts.search')), 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('Никого не нашлось'), findsOneWidget);
  });

  testWidgets('контакты: добавить, найти имя в истории и на звонке, изменить, удалить', (tester) async {
    await pumpApp(tester, saved: realAccount, savedPassword: 'secret');

    // Сначала звоним на незнакомый номер — в истории он без имени.
    await callAndAnswer(tester, '1002');
    await tester.tap(find.byKey(const Key('call.hangup')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(tabKey(AppTab.contacts)));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('contacts.empty')), findsOneWidget);

    await tester.tap(find.byKey(const Key('contacts.add')));
    await tester.pumpAndSettle();
    // Пустую форму сохранить нельзя.
    await tester.tap(find.byKey(const Key('contact.save')));
    await tester.pumpAndSettle();
    expect(find.text('Заполните поле'), findsNWidgets(2));
    await tester.enterText(find.byKey(const Key('contact.name')), 'Азиз Каримов');
    await tester.enterText(find.byKey(const Key('contact.number')), '1002');
    await tester.tap(find.byKey(const Key('contact.save')));
    await tester.pumpAndSettle();
    expect(find.text('Азиз Каримов'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('contacts'), contains('"number":"1002"'));

    // В истории тот же номер теперь с именем.
    await tester.tap(find.byKey(tabKey(AppTab.history)));
    await tester.pumpAndSettle();
    expect(find.text('Азиз Каримов'), findsOneWidget);

    // И на экране звонка — тоже.
    await tester.tap(find.byKey(tabKey(AppTab.dial)));
    await tester.pumpAndSettle();
    await callAndAnswer(tester, '1002');
    expect(tester.widget<Text>(find.byKey(const Key('call.title'))).data, 'Азиз Каримов');
    await tester.tap(find.byKey(const Key('call.hangup')));
    await tester.pumpAndSettle();

    // Изменяем и удаляем через долгое нажатие.
    await tester.tap(find.byKey(tabKey(AppTab.contacts)));
    await tester.pumpAndSettle();
    await tester.longPress(find.text('Азиз Каримов'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('contact.edit')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('contact.name')), 'Азиз');
    await tester.tap(find.byKey(const Key('contact.save')));
    await tester.pumpAndSettle();
    expect(find.text('Азиз'), findsOneWidget);
    expect(find.text('Азиз Каримов'), findsNothing);

    await tester.longPress(find.text('Азиз'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('contact.delete')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('contacts.empty')), findsOneWidget);
    expect(prefs.getString('contacts'), '[]');
  });

  testWidgets('удалить контакт и «Вернуть»: он снова на прежнем месте — в списке и в памяти телефона', (tester) async {
    final saved = jsonEncode([
      {'name': 'Борис', 'number': '1001'},
      {'name': 'Вера', 'number': '1003'},
      {'name': 'Вера', 'number': '1004'},
      {'name': 'Галина', 'number': '1005'},
    ]);
    await pumpApp(tester, saved: {...realAccount, 'contacts': saved}, savedPassword: 'secret');
    await tester.tap(find.byKey(tabKey(AppTab.contacts)));
    await tester.pumpAndSettle();
    final prefs = await SharedPreferences.getInstance();
    List<String> shown() => [for (final c in containerOf(tester).read(contactsProvider)) c.number];
    List<String> stored() => [
      for (final c in jsonDecode(prefs.getString('contacts')!) as List) (c as Map<String, dynamic>)['number'] as String,
    ];
    expect(shown(), ['1001', '1003', '1004', '1005']);

    // Удаляем первую «Веру»: простое добавление заново поставило бы её после второй.
    Future<void> delete(String number) async {
      await tester.longPress(find.textContaining(number));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('contact.delete')));
      await tester.pumpAndSettle();
    }

    await delete('1003');
    expect(shown(), ['1001', '1004', '1005']);
    expect(stored(), ['1001', '1004', '1005']);
    expect(find.text('Контакт удалён'), findsOneWidget);

    await tester.tap(find.byKey(const Key('contact.undo')));
    await tester.pumpAndSettle();
    expect(shown(), ['1001', '1003', '1004', '1005']);
    expect(stored(), ['1001', '1003', '1004', '1005']);
    expect(
      tester.getTopLeft(find.textContaining('1003')).dy,
      lessThan(tester.getTopLeft(find.textContaining('1004')).dy),
    );

    // Не нажали «Вернуть» — сообщение уходит само, контакт остаётся удалённым.
    await delete('1005');
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('Контакт удалён'), findsNothing);
    expect(stored(), ['1001', '1003', '1004']);
  });

  testWidgets('вышли из учётной записи — «Контакт удалён · Вернуть» не остаётся на экране входа', (tester) async {
    final saved = jsonEncode([
      {'name': 'Борис', 'number': '1001'},
    ]);
    await pumpApp(tester, saved: {...realAccount, 'contacts': saved}, savedPassword: 'secret');
    await tester.tap(find.byKey(tabKey(AppTab.contacts)));
    await tester.pumpAndSettle();
    await tester.longPress(find.text('Борис'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('contact.delete')));
    await tester.pumpAndSettle();
    expect(find.text('Контакт удалён'), findsOneWidget);

    await containerOf(tester).read(sessionProvider.notifier).signOut();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('contact.undo')), findsNothing);
    expect(find.text('Контакт удалён'), findsNothing);
  });

  testWidgets('приложение само вышло из учётной записи — открытое окно контакта не остаётся поверх экрана входа', (
    tester,
  ) async {
    await pumpApp(tester, saved: realAccount, savedPassword: 'secret');
    await tester.tap(find.byKey(tabKey(AppTab.contacts)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('contacts.add')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('contact.name')), findsOneWidget);

    // Выход не с экрана, а со стороны (так уходит, например, отозванная учётная запись).
    await containerOf(tester).read(sessionProvider.notifier).signOut();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('contact.name')), findsNothing);
    expect(find.byKey(const Key('login.submit')), findsOneWidget);
  });

  testWidgets('окно контакта: «Сохранить» не попадает под полоску навигации телефона и под клавиатуру', (tester) async {
    const size = Size(390, 844);
    await pumpApp(tester, saved: demoAccount, size: size);
    // Телефон с тремя кнопками внизу: нижние 48 точек заняты системой.
    tester.view.padding = const FakeViewPadding(top: 24, bottom: 48);
    tester.view.viewPadding = const FakeViewPadding(top: 24, bottom: 48);
    addTearDown(tester.view.reset);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(tabKey(AppTab.contacts)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('contacts.add')));
    await tester.pumpAndSettle();
    final save = find.byKey(const Key('contact.save'));
    expect(tester.getRect(save).bottom, lessThanOrEqualTo(size.height - 48 - 20));

    // Открылась клавиатура: она закрывает и полоску навигации, отступ считается уже от неё.
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    tester.view.padding = const FakeViewPadding(top: 24);
    await tester.pumpAndSettle();
    expect(tester.getRect(save).bottom, moreOrLessEquals(size.height - 300 - 20));
    expect(tester.takeException(), isNull);
  });

  testWidgets('окно контакта на 320×568 с клавиатурой, подсказками об ошибках и крупным шрифтом: '
      'ничего не обрезано, до «Сохранить» можно докрутить', (tester) async {
    const size = Size(320, 568);
    await pumpApp(tester, saved: demoAccount, size: size);
    tester.view.padding = const FakeViewPadding(top: 24, bottom: 48);
    tester.view.viewPadding = const FakeViewPadding(top: 24, bottom: 48);
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(tabKey(AppTab.contacts)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('contacts.add')));
    await tester.pumpAndSettle();

    // Клавиатура телефона: закрывает почти половину экрана вместе с полоской навигации.
    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    tester.view.padding = const FakeViewPadding(top: 24);
    await tester.pumpAndSettle();
    // «Сохранить» с пустыми полями — под обоими полями появляются подсказки, окно становится выше.
    final save = find.byKey(const Key('contact.save'));
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('Заполните поле'), findsNWidgets(2));
    expect(tester.takeException(), isNull, reason: 'окно помещается: без прокрутки низ вылезал бы за край');

    // Заполнили — до кнопки докручиваем, и она нажимается (контакт сохраняется).
    await tester.enterText(find.byKey(const Key('contact.name')), 'Склад');
    await tester.enterText(find.byKey(const Key('contact.number')), '1010');
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    expect(tester.getRect(save).bottom, lessThanOrEqualTo(size.height - 260));
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('contact.save')), findsNothing);
    // Список на маленьком экране короткий, «Склад» может стоять ниже видимого — проверяем сам список контактов.
    expect(containerOf(tester).read(contactsProvider).map((c) => c.name), contains('Склад'));
  });
}

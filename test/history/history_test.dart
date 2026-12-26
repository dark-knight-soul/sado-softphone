// История глазами человека: звонок попадает в историю и сохраняется, фильтр пропущенных, длинный список.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sado/core/widgets/list_group.dart';
import 'package:sado/features/calls/state/call_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/actions.dart';
import '../support/pump_app.dart';

/// Две тысячи звонков: сегодня, вчера и раньше.
String _history() {
  final now = DateTime.now();
  return jsonEncode([
    for (var i = 0; i < 2000; i++)
      {
        'number': '${10000 + i}',
        'kind': i.isEven ? 'outgoing' : 'missed',
        'seconds': 30,
        'at': now.subtract(Duration(hours: i)).millisecondsSinceEpoch,
      },
  ]);
}

void main() {
  testWidgets('настоящая учётная запись: звонок попадает в историю и сохраняется, контакты честно пусты', (
    tester,
  ) async {
    await pumpApp(tester, saved: realAccount, savedPassword: 'secret');

    await tester.tap(find.byKey(tabKey(AppTab.history)));
    await tester.pumpAndSettle();
    expect(find.text('Здесь появятся ваши звонки'), findsOneWidget);

    await tester.tap(find.byKey(tabKey(AppTab.dial)));
    await tester.pumpAndSettle();
    await callAndAnswer(tester, '1002');
    await tester.tap(find.byKey(const Key('call.hangup')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(tabKey(AppTab.history)));
    await tester.pumpAndSettle();
    expect(find.text('Здесь появятся ваши звонки'), findsNothing);
    expect(find.text('1002'), findsOneWidget);
    expect(find.textContaining('сек'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('history'), contains('"number":"1002"'));
    expect(prefs.getString('history'), contains('"kind":"outgoing"'));

    await tester.tap(find.byKey(tabKey(AppTab.contacts)));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('contacts.empty')), findsOneWidget);
    expect(find.text('Азиз Каримов'), findsNothing);

    // У настоящей учётной записи раздела «Демонстрация» нет.
    await tester.tap(find.byKey(tabKey(AppTab.more)));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('settings.demoIncoming')), findsNothing);
  });

  testWidgets('перезвон на служебный код, который прислал звонящий: код встаёт в поле набора, звонок не начинается', (
    tester,
  ) async {
    Map<String, Object> entry(String number, String kind) => {
      'number': number,
      'kind': kind,
      'seconds': 0,
      'at': DateTime.now().millisecondsSinceEpoch,
    };
    final history = jsonEncode([entry('*72900000001', 'missed'), entry('*97', 'outgoing')]);
    await pumpApp(tester, saved: {...realAccount, 'history': history}, savedPassword: 'secret');
    await tester.tap(find.byKey(tabKey(AppTab.history)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('*72900000001'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('call.hangup')), findsNothing);
    expect(find.byKey(const Key('dialer.call')).hitTestable(), findsOneWidget, reason: 'открылся набор номера');
    expect(find.textContaining('72900000001').hitTestable(), findsOneWidget);

    // Код, который человек набирал сам, повторяется сразу.
    await tester.tap(find.byKey(tabKey(AppTab.history)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('*97'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('call.hangup')), findsOneWidget);
    await tester.tap(find.byKey(const Key('call.hangup')));
    await tester.pumpAndSettle();
  });

  testWidgets('номер под именем — в читаемом виде, как в контактах: в истории и на экране звонка', (tester) async {
    final history = jsonEncode([
      {
        'name': 'Поставщик',
        'number': '901234567',
        'kind': 'outgoing',
        'seconds': 30,
        'at': DateTime.now().millisecondsSinceEpoch,
      },
    ]);
    await pumpApp(tester, saved: {...realAccount, 'history': history}, savedPassword: 'secret');
    await tester.tap(find.byKey(tabKey(AppTab.history)));
    await tester.pumpAndSettle();
    expect(find.textContaining('90 123 45 67 · '), findsOneWidget);

    // Звонок из истории: под именем тот же номер в читаемом виде, а набирается он как есть.
    await tester.tap(find.text('Поставщик'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('90 123 45 67'), findsOneWidget);
    expect(containerOf(tester).read(callProvider)?.number, '901234567');
    containerOf(tester).read(callProvider.notifier).hangUp();
    await tester.pumpAndSettle();
  });

  testWidgets('история (демонстрация): фильтр пропущенных', (tester) async {
    await pumpApp(tester, saved: demoAccount);

    await tester.tap(find.byKey(tabKey(AppTab.history)));
    await tester.pumpAndSettle();
    expect(find.text('Склад'), findsOneWidget);
    await tester.tap(find.text('Пропущенные'));
    await tester.pumpAndSettle();
    expect(find.text('Склад'), findsNothing);
    expect(find.text('Дилноза Юсупова'), findsOneWidget);
  });

  testWidgets('2000 звонков в истории: строятся только видимые строки', (tester) async {
    await pumpApp(tester, saved: {...realAccount, 'history': _history()}, savedPassword: 'secret');
    await tester.tap(find.byKey(tabKey(AppTab.history)));
    await tester.pumpAndSettle();
    final built = find.byType(ListGroupRow, skipOffstage: false).evaluate().length;
    expect(built, greaterThan(5));
    expect(built, lessThan(40));
    expect(tester.takeException(), isNull);
  });
}

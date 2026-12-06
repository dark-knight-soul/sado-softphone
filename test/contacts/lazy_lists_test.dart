// Длинный список контактов строит только то, что видно на экране, а смена статуса одного номера
// перерисовывает одну строку, а не весь список. Такая же проверка истории — в test/history/history_test.dart.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sado/core/models/contact.dart';
import 'package:sado/core/widgets/list_group.dart';
import 'package:sado/features/contacts/state/contact_list_items.dart';
import 'package:sado/features/contacts/state/contact_sections.dart';
import 'package:sado/features/contacts/ui/widgets/contact_row.dart';
import 'package:sado/features/contacts/ui/widgets/contact_sections_list.dart';
import 'package:sado/sip/demo_engine.dart';

import '../support/actions.dart';
import '../support/pump_app.dart';

const _count = 3000;

/// Три тысячи своих контактов: имена идут по порядку, номера — 10000, 10001…
String _contacts() => jsonEncode([
  for (var i = 0; i < _count; i++) {'name': 'Контакт ${i.toString().padLeft(4, '0')}', 'number': '${10000 + i}'},
]);

Future<void> _open(WidgetTester tester, AppTab tab) async {
  await tester.tap(find.byKey(tabKey(tab)));
  await tester.pumpAndSettle();
}

/// Сколько раз перестроились виджеты каждого вида, пока выполнялось [action].
Future<Map<Type, int>> _rebuildsDuring(WidgetTester tester, Future<void> Function() action) async {
  final counts = <Type, int>{};
  debugOnRebuildDirtyWidget = (element, builtOnce) {
    counts.update(element.widget.runtimeType, (n) => n + 1, ifAbsent: () => 1);
  };
  try {
    await action();
  } finally {
    debugOnRebuildDirtyWidget = null;
  }
  return counts;
}

void main() {
  testWidgets('3000 контактов: строятся только видимые строки — и в начале списка, и после прокрутки', (tester) async {
    await pumpApp(tester, saved: {...realAccount, 'contacts': _contacts()}, savedPassword: 'secret');
    await _open(tester, AppTab.contacts);

    expect(containerOf(tester).read(contactListItemsProvider), hasLength(_count));
    final built = find.byType(ContactRow, skipOffstage: false).evaluate().length;
    expect(built, greaterThan(5));
    expect(built, lessThan(40), reason: 'на экране и рядом с ним — пара десятков строк, а не все три тысячи');
    expect(find.text('Контакт 0000'), findsOneWidget);
    expect(find.text('Контакт 2999'), findsNothing);

    // Пролистали далеко вниз: строк построено по-прежнему немного — прежние убраны, новые добавлены.
    final list = tester.state<ScrollableState>(
      find.descendant(of: find.byType(ContactSectionsList), matching: find.byType(Scrollable)),
    );
    list.position.jumpTo(20000);
    await tester.pump();
    expect(find.text('Контакт 0000'), findsNothing);
    expect(find.byType(ContactRow, skipOffstage: false).evaluate().length, inInclusiveRange(6, 39));
    expect(tester.takeException(), isNull);
  });

  testWidgets('сменился статус одного номера — перерисовалась одна строка, а не список', (tester) async {
    final engine = DemoEngine();
    await pumpApp(
      tester,
      saved: {...realAccount, 'contacts': _contacts()},
      savedPassword: 'secret',
      engine: (_) => engine,
    );
    await _open(tester, AppTab.contacts);
    expect(find.text('10001'), findsOneWidget, reason: 'статуса нет — под именем просто номер');

    final rebuilt = await _rebuildsDuring(tester, () async {
      engine.presenceState.value = {'10001': Presence.busy};
      await tester.pump();
    });
    expect(find.textContaining('· 10001'), findsOneWidget, reason: 'статус появился в строке');
    expect(rebuilt[ContactRow], 1, reason: 'перестроилась только строка этого номера');
    expect(rebuilt[ContactSectionsList], isNull, reason: 'сам список не перестраивался');
    expect(rebuilt[ListGroupRow], isNull);

    // Статус номера, которого на экране нет, не перестраивает ничего.
    final offscreen = await _rebuildsDuring(tester, () async {
      engine.presenceState.value = {'10001': Presence.busy, '12500': Presence.free};
      await tester.pump();
    });
    expect(offscreen[ContactRow], isNull);
    expect(offscreen[ContactSectionsList], isNull);
  });

  test('список контактов одной лентой: заголовки разделов и отметки «первая / последняя строка»', () {
    Contact c(String name, String number) => Contact(name: name, number: number);
    final items = contactListItemsOf(
      ContactSections(
        people: [c('А', '1'), c('Б', '2'), c('В', '3')],
        groups: [const Contact(name: 'Склад', number: '10', isGroup: true)],
        departments: {
          'Продажи': [c('Г', '4'), c('Д', '5')],
          '': [c('Е', '6')],
        },
        phone: [c('Ж', '+998900000000')],
        nothingAtAll: false,
      ),
    );
    String show(ContactListItem item) => switch (item) {
      ContactHeaderItem(:final kind, :final department) => '[${kind.name}${department == null ? '' : ':$department'}]',
      ContactRowItem(:final contact, :final source, :final first, :final last) =>
        '${contact.name}/${source.name}${first ? '^' : ''}${last ? r'$' : ''}',
    };
    expect(items.map(show).toList(), [
      '[myContacts]',
      'А/own^',
      'Б/own',
      r'В/own$',
      '[department:Продажи]',
      'Г/colleague^',
      r'Д/colleague$',
      '[employees:]',
      r'Е/colleague^$',
      '[groups]',
      r'Склад/own^$',
      '[fromPhone]',
      r'Ж/phone^$',
    ]);
  });
}

// Общие «кирпичики» экранов: круглая кнопка-значок, исчезающая кнопка у номера и единая строка поиска контактов.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sado/core/widgets/fading_icon_button.dart';
import 'package:sado/core/widgets/round_icon_button.dart';
import 'package:sado/features/contacts/state/contacts_query_controller.dart';
import 'package:sado/session/session_controller.dart';

import '../support/actions.dart';
import '../support/pump_app.dart';
import '../support/widget_host.dart';

void main() {
  testWidgets('круглая кнопка: размер, нажатие, название для озвучки', (tester) async {
    var taps = 0;
    await pumpWidgetIn(
      tester,
      RoundIconButton(
        key: const Key('probe'),
        icon: Icons.call,
        size: 54,
        iconSize: 26,
        color: const Color(0xFF00AA55),
        iconColor: const Color(0xFFFFFFFF),
        semanticLabel: 'Позвонить',
        onTap: () => taps++,
      ),
    );
    expect(tester.getSize(find.byKey(const Key('probe'))), const Size(54, 54));
    expect(find.bySemanticsLabel('Позвонить'), findsOneWidget);
    await tester.tap(find.byKey(const Key('probe')));
    expect(taps, 1);
    final material = tester.widget<Material>(
      find.descendant(of: find.byKey(const Key('probe')), matching: find.byType(Material)),
    );
    expect(material.shape, const CircleBorder());
    expect(material.color, const Color(0xFF00AA55));
  });

  testWidgets('круглая кнопка: своя ширина и форма — «пилюля»; без onTap не нажимается', (tester) async {
    await pumpWidgetIn(
      tester,
      const RoundIconButton(
        key: Key('probe'),
        icon: Icons.call_end,
        size: 64,
        width: 170,
        iconSize: 30,
        shape: StadiumBorder(),
        color: Color(0xFFDD3333),
        iconColor: Color(0xFFFFFFFF),
        onTap: null,
      ),
    );
    expect(tester.getSize(find.byKey(const Key('probe'))), const Size(170, 64));
    final ink = tester.widget<InkWell>(
      find.descendant(of: find.byKey(const Key('probe')), matching: find.byType(InkWell)),
    );
    expect(ink.onTap, isNull);
  });

  testWidgets('исчезающая кнопка: спрятанную не видно и не нажать, место за ней остаётся', (tester) async {
    var taps = 0;
    var longs = 0;
    Widget button({required bool hidden}) => FadingIconButton(
      key: const Key('probe'),
      icon: Icons.backspace_outlined,
      iconSize: 28,
      color: const Color(0xFF888888),
      width: 56,
      height: 48,
      hidden: hidden,
      onTap: () => taps++,
      onLongPress: () => longs++,
    );

    await pumpWidgetIn(tester, button(hidden: false));
    expect(tester.getSize(find.byKey(const Key('probe'))), const Size(56, 48));
    await tester.tap(find.byKey(const Key('probe')));
    await tester.longPress(find.byKey(const Key('probe')));
    expect((taps, longs), (1, 1));

    await pumpWidgetIn(tester, button(hidden: true));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byKey(const Key('probe'))), const Size(56, 48), reason: 'место остаётся');
    final opacity = tester.widget<AnimatedOpacity>(
      find.descendant(of: find.byKey(const Key('probe')), matching: find.byType(AnimatedOpacity)).first,
    );
    expect(opacity.opacity, 0);
    await tester.tap(find.byKey(const Key('probe')), warnIfMissed: false);
    expect((taps, longs), (1, 1), reason: 'спрятанная кнопка не нажимается');
  });

  testWidgets('строка поиска контактов одна: поле экрана и провайдер всегда согласны', (tester) async {
    await pumpApp(tester, saved: demoAccount);
    await tester.tap(find.byKey(tabKey(AppTab.contacts)));
    await tester.pumpAndSettle();
    final query = containerOf(tester);

    await tester.enterText(find.byKey(const Key('contacts.search')), 'бух');
    await tester.pumpAndSettle();
    expect(query.read(contactsQueryProvider), 'бух');
    expect(find.text('Бухгалтерия'), findsOneWidget);
    expect(find.text('Азиз Каримов'), findsNothing);

    // Строку поменяли не из поля (так делает верхняя строка в стиле «Материал») — поле и список это видят.
    query.read(contactsQueryProvider.notifier).set('азиз');
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byKey(const Key('contacts.search'))).controller!.text, 'азиз');
    expect(find.text('Азиз Каримов'), findsOneWidget);
    expect(find.text('Бухгалтерия'), findsNothing);
  });

  testWidgets('вышли из учётной записи — строка поиска контактов пуста', (tester) async {
    await pumpApp(tester, saved: demoAccount);
    final container = containerOf(tester);
    container.read(contactsQueryProvider.notifier).set('бух');
    expect(container.read(contactsQueryProvider), 'бух');

    await tester.runAsync(() => container.read(sessionProvider.notifier).signOut());
    await tester.pumpAndSettle();
    expect(container.read(contactsQueryProvider), '', reason: 'следующему человеку не достаётся чужой запрос');
  });
}

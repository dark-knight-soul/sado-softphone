// Переключатель «включено / выключено» из настроек и пояснение под ним.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sado/features/settings/ui/widgets/setting_note.dart';
import 'package:sado/features/settings/ui/widgets/setting_switch.dart';

import '../support/widget_host.dart';

void main() {
  testWidgets('по умолчанию слева «Выключено», справа «Включено»; нажатие сообщает новое значение', (tester) async {
    final changes = <bool>[];
    await pumpWidgetIn(tester, SettingSwitch(key: const Key('settings.sample'), value: false, onChanged: changes.add));

    expect(find.byKey(const Key('settings.sample')), findsOneWidget);
    expect(tester.getCenter(find.text('Выключено')).dx, lessThan(tester.getCenter(find.text('Включено')).dx));

    await tester.tap(find.text('Включено'));
    expect(changes, [true]);
    await tester.tap(find.text('Выключено'));
    expect(changes, [true, false]);
  });

  testWidgets('onFirst ставит «включено» слева', (tester) async {
    final changes = <bool>[];
    await pumpWidgetIn(tester, SettingSwitch(value: true, onFirst: true, onChanged: changes.add));

    expect(tester.getCenter(find.text('Включено')).dx, lessThan(tester.getCenter(find.text('Выключено')).dx));
    await tester.tap(find.text('Выключено'));
    expect(changes, [false]);
  });

  testWidgets('свои подписи заменяют общие', (tester) async {
    final changes = <bool>[];
    await pumpWidgetIn(
      tester,
      SettingSwitch(value: false, onLabel: 'Через систему', offLabel: 'Как раньше', onChanged: changes.add),
    );

    expect(find.text('Включено'), findsNothing);
    expect(find.text('Выключено'), findsNothing);
    await tester.tap(find.text('Через систему'));
    expect(changes, [true]);
  });

  testWidgets('переключатель занимает всю ширину с полями по 16', (tester) async {
    await pumpWidgetIn(tester, SettingSwitch(value: false, onChanged: (_) {}));
    final screen = tester.getSize(find.byType(Scaffold));
    final off = tester.getRect(find.text('Выключено'));
    final on = tester.getRect(find.text('Включено'));
    // Подписи стоят в серединах своих половин.
    expect(off.center.dx, lessThan(screen.width / 2));
    expect(on.center.dx, greaterThan(screen.width / 2));
    expect(off.center.dx + on.center.dx, moreOrLessEquals(screen.width));
  });

  testWidgets('пояснение: текст и поля по умолчанию и свои', (tester) async {
    await pumpWidgetIn(tester, const SettingNote('Звонки приходят, пока приложение свёрнуто.'));
    expect(find.text('Звонки приходят, пока приложение свёрнуто.'), findsOneWidget);
    Padding padding() =>
        tester.widget<Padding>(find.descendant(of: find.byType(SettingNote), matching: find.byType(Padding)).first);
    expect(padding().padding, const EdgeInsets.fromLTRB(20, 10, 20, 0));

    await pumpWidgetIn(tester, const SettingNote('Коротко.', padding: EdgeInsets.fromLTRB(4, 0, 4, 0)));
    expect(padding().padding, const EdgeInsets.fromLTRB(4, 0, 4, 0));
  });
}

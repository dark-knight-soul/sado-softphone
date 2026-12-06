// Сетка клавиш 4×3 — одна на экран набора, донабор и окно перевода.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sado/core/theme/sado_style.dart';
import 'package:sado/core/theme/style_ids.dart';
import 'package:sado/core/utils/phone_number.dart';
import 'package:sado/core/widgets/dial_key.dart';
import 'package:sado/core/widgets/dial_key_grid.dart';
import 'package:sado/features/calls/ui/transfer_sheet.dart';

import '../support/pump_app.dart';
import '../support/widget_host.dart';

void main() {
  testWidgets('двенадцать клавиш по порядку, каждая присылает свой знак', (tester) async {
    final pressed = <String>[];
    await pumpWidgetIn(tester, DialKeyGrid(keySize: 60, rowGap: 8, onKey: pressed.add));

    expect(find.byType(DialKey), findsNWidgets(12));
    for (final k in DialKeyGrid.keys) {
      await tester.tap(find.byKey(Key('key.$k')));
    }
    expect(pressed, ['1', '2', '3', '4', '5', '6', '7', '8', '9', '*', '0', '#']);

    // Раскладка — как на телефоне: «1» левее «2», «1» выше «4», «0» между «*» и «#».
    Offset at(String k) => tester.getCenter(find.byKey(Key('key.$k')));
    expect(at('1').dx, lessThan(at('2').dx));
    expect(at('2').dx, lessThan(at('3').dx));
    expect(at('1').dy, lessThan(at('4').dy));
    expect(at('7').dy, lessThan(at('*').dy));
    expect(at('*').dx, lessThan(at('0').dx));
    expect(at('0').dx, lessThan(at('#').dx));
    expect(at('0').dy, at('#').dy);
  });

  testWidgets('начало ключа клавиш задаёт тот, кто показывает сетку', (tester) async {
    final pressed = <String>[];
    await pumpWidgetIn(tester, DialKeyGrid(keySize: 60, rowGap: 8, keyPrefix: 'dtmf.', onKey: pressed.add));

    expect(find.byKey(const Key('key.5')), findsNothing);
    await tester.tap(find.byKey(const Key('dtmf.5')));
    expect(pressed, ['5']);
  });

  testWidgets('долгое нажатие на «0» ставит «+» — только там, где это включено', (tester) async {
    final pressed = <String>[];
    await pumpWidgetIn(tester, DialKeyGrid(keySize: 60, rowGap: 8, longZeroIsPlus: true, onKey: pressed.add));
    await tester.longPress(find.byKey(const Key('key.0')));
    expect(pressed, ['+']);
    // У остальных клавиш долгого нажатия нет: подержали и отпустили — обычная цифра.
    await tester.longPress(find.byKey(const Key('key.5')));
    expect(pressed, ['+', '5']);

    // Донабор во время разговора: «+» там не бывает.
    pressed.clear();
    await pumpWidgetIn(tester, DialKeyGrid(keySize: 60, rowGap: 8, onKey: pressed.add));
    await tester.longPress(find.byKey(const Key('key.0')));
    expect(pressed, ['0']);
  });

  testWidgets('буквы под цифрами — только в стилях с буквами, русские — по просьбе', (tester) async {
    await pumpWidgetIn(tester, DialKeyGrid(keySize: 60, rowGap: 8, cyrillic: true, onKey: (_) {}));
    expect(find.text('ABC'), findsNothing, reason: 'в «Изумруде» клавиши без букв');
    expect(find.text('АБВГ'), findsNothing);

    await pumpWidgetIn(tester, DialKeyGrid(keySize: 60, rowGap: 8, onKey: (_) {}), style: SadoStyleId.cupertino);
    expect(find.text('ABC'), findsOneWidget);
    expect(find.text('АБВГ'), findsNothing);

    await pumpWidgetIn(
      tester,
      DialKeyGrid(keySize: 60, rowGap: 8, cyrillic: true, onKey: (_) {}),
      style: SadoStyleId.material,
    );
    expect(find.text('ABC'), findsOneWidget);
    expect(find.text('АБВГ'), findsOneWidget);
  });

  testWidgets('просвет под рядом и размер клавиш берутся из параметров', (tester) async {
    await pumpWidgetIn(tester, DialKeyGrid(keySize: 50, rowGap: 10, onKey: (_) {}));
    final style = SadoStyle.of(tester.element(find.byType(DialKeyGrid)));
    final keyHeight = DialKey.heightFor(style, 50);
    expect(tester.getSize(find.byKey(const Key('key.1'))), Size(DialKey.widthFor(style, 50), keyHeight));
    // Четыре ряда, под каждым — просвет.
    expect(tester.getSize(find.byType(DialKeyGrid)).height, moreOrLessEquals(4 * (keyHeight + 10)));
    final step =
        tester.getTopLeft(find.byKey(const Key('key.4'))).dy - tester.getTopLeft(find.byKey(const Key('key.1'))).dy;
    expect(step, moreOrLessEquals(keyHeight + 10));
  });

  testWidgets('окно перевода: номер не длиннее предела, долгое «0» ставит «+»', (tester) async {
    await pumpWidgetIn(tester, const TransferSheet(title: 'Перевести звонок', hint: 'Номер', action: 'Перевести'));
    String shown() => tester.widget<Text>(find.byKey(const Key('transfer.number'))).data!;

    await tester.longPress(find.byKey(const Key('transfer.key.0')));
    await tester.pump();
    expect(shown(), '+');
    for (var i = 0; i < maxNumberLength + 5; i++) {
      await tester.tap(find.byKey(const Key('transfer.key.7')));
    }
    await tester.pump();
    expect(shown(), '+${'7' * (maxNumberLength - 1)}');
    expect(shown().length, maxNumberLength);
  });

  testWidgets('экран набора: номер не длиннее того же предела', (tester) async {
    await pumpApp(tester, saved: demoAccount);
    for (var i = 0; i < maxNumberLength + 5; i++) {
      await tester.tap(find.byKey(const Key('key.7')));
    }
    await tester.pump();
    final shown = tester.widget<Text>(find.byKey(const Key('dialer.number'))).data!;
    expect(shown.replaceAll(RegExp(r'\D'), ''), '7' * maxNumberLength);
  });
}

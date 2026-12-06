// Раскладка «кнопки с подписями или одни значки» (LabelsOrIconsRow): кнопки не уменьшаются никогда — либо
// встают в ряд с подписями, либо переносятся во второй ряд, либо теряют подписи все разом.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sado/core/widgets/labels_or_icons_row.dart';

/// Кнопка-заглушка: «значок» 48×48 и «подпись» 60×20. С подписью кнопка шириной 108.
Widget _button(int i) => Row(
  key: Key('b$i'),
  mainAxisSize: MainAxisSize.min,
  children: [
    const SizedBox(width: 48, height: 48),
    Flexible(
      child: CollapsibleLabel(
        child: ColoredBox(
          key: Key('l$i'),
          color: const Color(0xFF000000),
          child: const SizedBox(width: 60, height: 20),
        ),
      ),
    ),
  ],
);

/// Ряд из [count] кнопок в полосе шириной [width].
Future<RenderLabelsOrIconsRow> _pump(WidgetTester tester, double width, {bool wrap = false, int count = 3}) async {
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: width,
          child: Align(
            alignment: Alignment.topRight,
            child: LabelsOrIconsRow(wrap: wrap, children: [for (var i = 0; i < count; i++) _button(i)]),
          ),
        ),
      ),
    ),
  );
  final row = tester.renderObject<RenderLabelsOrIconsRow>(find.byType(LabelsOrIconsRow));
  // Предварительный расчёт размера (им пользуются родители вроде Wrap и IntrinsicWidth) совпадает с настоящим.
  expect(row.getDryLayout(BoxConstraints(maxWidth: width, maxHeight: 600)), row.size);
  return row;
}

Rect _rect(WidgetTester tester, String key) => tester.getRect(find.byKey(Key(key)));

/// Сколько места досталось подписи кнопки [i] (0 — подпись убрана).
double _labelWidth(WidgetTester tester, int i) => tester.getSize(find.byType(CollapsibleLabel).at(i)).width;

void main() {
  testWidgets('места хватает — один ряд с подписями, прижат вправо', (tester) async {
    final row = await _pump(tester, 400);
    expect(row.arrangement, LabelsArrangement.oneRow);
    expect(row.size, const Size(324, 48));
    for (var i = 0; i < 3; i++) {
      expect(_rect(tester, 'b$i').size, const Size(108, 48), reason: 'кнопка $i не уменьшена');
      expect(_labelWidth(tester, i), 60, reason: 'подпись $i на месте');
      expect(find.byKey(Key('l$i')).hitTestable(), findsOneWidget);
    }
    expect(_rect(tester, 'b0').left, 400 - 324.0);
    expect(_rect(tester, 'b2').right, 400);
  });

  testWidgets('не хватает, перенос разрешён — второй ряд под первым, подписи на месте', (tester) async {
    final row = await _pump(tester, 250, wrap: true);
    expect(row.arrangement, LabelsArrangement.rows);
    expect(row.size, const Size(216, 96));
    expect(_rect(tester, 'b0').top, _rect(tester, 'b1').top);
    expect(_rect(tester, 'b2').top, _rect(tester, 'b0').bottom, reason: 'третья кнопка — во втором ряду');
    expect(_rect(tester, 'b2').right, _rect(tester, 'b1').right, reason: 'второй ряд тоже прижат вправо');
    for (var i = 0; i < 3; i++) {
      expect(_rect(tester, 'b$i').size, const Size(108, 48));
    }
  });

  testWidgets('не хватает, перенос запрещён — одни значки у всех кнопок разом, кнопки 48×48', (tester) async {
    final row = await _pump(tester, 250);
    expect(row.arrangement, LabelsArrangement.iconsOnly);
    expect(row.size, const Size(144, 48));
    for (var i = 0; i < 3; i++) {
      expect(_rect(tester, 'b$i').size, const Size(48, 48));
      // Подпись не обрезана, а убрана: места ей нет, её не видно и в неё нельзя попасть пальцем.
      expect(_labelWidth(tester, i), 0);
      expect(find.byKey(Key('l$i')).hitTestable(), findsNothing);
    }
  });

  testWidgets('даже одна кнопка с подписью не влезает — одни значки, хоть перенос и разрешён', (tester) async {
    final row = await _pump(tester, 100, wrap: true);
    expect(row.arrangement, LabelsArrangement.iconsOnly);
    expect(row.size.height, 48, reason: 'один ряд');
  });

  testWidgets('стало шире — подписи возвращаются; встроенные ширины: значки и все подписи', (tester) async {
    expect((await _pump(tester, 250)).arrangement, LabelsArrangement.iconsOnly);
    final row = await _pump(tester, 400);
    expect(row.arrangement, LabelsArrangement.oneRow);
    expect(_labelWidth(tester, 0), 60);
    expect(find.byKey(const Key('l0')).hitTestable(), findsOneWidget);
    expect(row.getMinIntrinsicWidth(double.infinity), 144);
    expect(row.getMaxIntrinsicWidth(double.infinity), 324);
    expect(row.getMinIntrinsicHeight(250), 48);
  });
}

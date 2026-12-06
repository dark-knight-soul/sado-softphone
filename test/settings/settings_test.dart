// Экран настроек: стиль, язык, значки и способ ответа меняются и запоминаются.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sado/core/theme/sado_icons.dart';
import 'package:sado/core/theme/style_ids.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/actions.dart';
import '../support/pump_app.dart';

void main() {
  testWidgets('настройки: стиль и язык меняются и запоминаются', (tester) async {
    await pumpApp(tester, saved: demoAccount);
    expect(styleOf(tester).id, SadoStyleId.emerald);

    await tester.tap(find.byKey(tabKey(AppTab.more)));
    await tester.pumpAndSettle();

    for (final id in SadoStyleId.values) {
      final card = find.byKey(Key('style.${id.name}'));
      await tester.scrollUntilVisible(card, 80, scrollable: scrollableOf('settings.styles'));
      await tester.tap(card);
      await tester.pumpAndSettle();
      expect(styleOf(tester).id, id, reason: 'стиль ${id.name} должен включиться');
      expect(tester.takeException(), isNull, reason: 'стиль ${id.name} рисуется без ошибок');
    }
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('style'), SadoStyleId.values.last.name);

    // Язык выбирается из списка: нажимаем строку, затем вариант.
    await pick(tester, 'settings.language', 'English');
    expect(find.text('Language'), findsOneWidget);
    await pick(tester, 'settings.language', 'Oʻzbek');
    expect(find.text('Til'), findsOneWidget);
    expect(prefs.getString('lang'), 'uz');
  });

  testWidgets('настройки: набор значков и способ ответа меняются и запоминаются', (tester) async {
    await pumpApp(tester, saved: demoAccount);
    SadoIcons icons() => SadoIcons.of(tester.element(find.byType(Scaffold).first));
    expect(icons().id, IconSetId.outlined);

    await tester.tap(find.byKey(tabKey(AppTab.more)));
    await tester.pumpAndSettle();
    final prefs = await SharedPreferences.getInstance();

    await revealSetting(tester, find.text('Плотные'));
    await tester.tap(find.text('Плотные'));
    await tester.pumpAndSettle();
    expect(icons().id, IconSetId.filled);
    expect(prefs.getString('iconSet'), 'filled');

    await tester.tap(find.text('Мягкие'));
    await tester.pumpAndSettle();
    expect(icons().id, IconSetId.rounded);

    await pick(tester, 'settings.answer', 'Ползунок вправо');
    expect(prefs.getString('answerMode'), 'slider');
    await pick(tester, 'settings.answer', 'Свайп в стороны');
    expect(prefs.getString('answerMode'), 'pill');
    await pick(tester, 'settings.answer', 'Свайп вверх-вниз');
    expect(prefs.getString('answerMode'), 'swipe');
  });
}

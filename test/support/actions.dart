import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sado/app/app.dart';
import 'package:sado/core/theme/sado_style.dart';
import 'package:sado/features/calls/state/call_controller.dart';
import 'package:sado/sip/demo_engine.dart';

export 'package:sado/core/theme/sado_style.dart' show AppTab;

// Действия человека на экране, общие для многих тестов.

/// Ключ кнопки, которая открывает вкладку [tab] (в нижнем меню или, в «Материале», в шапке главной).
Key tabKey(AppTab tab) => Key('tab.${tab.index}');

/// Сколько ждать, пока имитация «ответит» на исходящий вызов: она отвечает через две секунды
/// (`DemoEngine.answerAfter`), здесь — с запасом. Одно число на все тесты: поменяется задержка имитации —
/// править только тут.
const untilDemoAnswers = Duration(seconds: 3);

/// Ждёт, пока имитация «ответит» на исходящий вызов, и даёт экрану показать разговор.
Future<void> waitForDemoAnswer(WidgetTester tester) async {
  await tester.pump(untilDemoAnswers);
  await tester.pump();
}

SadoStyle styleOf(WidgetTester tester) => SadoStyle.of(tester.element(find.byType(Scaffold).first));

/// Прокручиваемая область списка с данным ключом (на экране их несколько).
Finder scrollableOf(String key) => find.descendant(of: find.byKey(Key(key)), matching: find.byType(Scrollable)).first;

/// Набирает номер и ждёт, пока имитация «ответит».
Future<void> callAndAnswer(WidgetTester tester, String digits) async {
  for (final d in digits.split('')) {
    await tester.tap(find.byKey(Key('key.$d')));
  }
  await tester.tap(find.byKey(const Key('dialer.call')));
  await waitForDemoAnswer(tester);
}

/// Два разговора: звонок на 1002 (имитация отвечает), во время разговора звонит «Склад» (1005), на него
/// отвечают — первый уходит на удержание, под шапкой разговора строка «На удержании» с кнопками.
/// Приложение уже запущено с имитацией [engine] на любой вкладке.
Future<void> startTwoCalls(WidgetTester tester, DemoEngine engine) async {
  await tester.tap(find.byKey(tabKey(AppTab.dial)));
  await tester.pumpAndSettle();
  await callAndAnswer(tester, '1002');
  engine.simulateIncoming(number: '1005', name: 'Склад');
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.tap(find.byKey(const Key('call.waiting.accept')));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

/// Докручивает список настроек до [target] и ставит его ближе к верху экрана, а не под нижнее меню.
///
/// Одного `scrollUntilVisible` мало: он находит строку, едва та построилась (иногда ещё за краем), и последнюю
/// прокрутку не дорисовывает — нажатие по старым координатам ушло бы в нижнее меню.
Future<void> revealSetting(WidgetTester tester, Finder target) async {
  await tester.scrollUntilVisible(target, 120, scrollable: scrollableOf('settings.list'));
  await Scrollable.ensureVisible(tester.element(target), alignment: 0.3);
  await tester.pumpAndSettle();
}

/// Выбирает вариант в настройке со списком: докручивает до строки, нажимает её и нужный вариант.
Future<void> pick(WidgetTester tester, String rowKey, String option) async {
  final row = find.byKey(Key(rowKey));
  await revealSetting(tester, row);
  await tester.tap(row);
  await tester.pumpAndSettle();
  await tester.tap(find.text(option).last);
  await tester.pumpAndSettle();
}

/// Показывает входящий звонок (как кнопка «Показать входящий звонок» в демонстрации).
/// Пока экран входящего на виду, нельзя ждать «полной остановки» анимаций: ручка свайпа качается постоянно.
Future<void> ringIn(WidgetTester tester) async {
  final container = ProviderScope.containerOf(tester.element(find.byType(SadoApp)));
  container.read(callProvider.notifier).simulateIncoming(number: '1002', name: 'Азиз Каримов');
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

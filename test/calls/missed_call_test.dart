import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sado/app/home_nav_bar.dart';
import 'package:sado/core/models/contact.dart';
import 'package:sado/features/calls/state/missed_calls_controller.dart';
import 'package:sado/features/history/state/history_request_controller.dart';
import 'package:sado/session/session_controller.dart';
import 'package:sado/sip/demo_engine.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/actions.dart';
import '../support/fakes.dart';
import '../support/pump_app.dart';

/// Звонивший не дождался ответа и положил трубку (на стороне АТС вызов просто пропадает).
Future<void> callerGivesUp(WidgetTester tester, DemoEngine engine) async {
  engine.hangUp();
  await tester.pumpAndSettle();
}

List<String> missedLog(RecordingKeeper keeper) => keeper.log.where((e) => e.startsWith('missed:')).toList();

void main() {
  testWidgets('пропущенный звонок: одно уведомление с именем звонившего', (tester) async {
    final engine = DemoEngine();
    final keeper = (await pumpApp(tester, saved: realAccount, savedPassword: 'secret', engine: (_) => engine)).keeper;
    await ringIn(tester);
    expect(missedLog(keeper), isEmpty);
    await callerGivesUp(tester, engine);
    expect(missedLog(keeper), ['missed: Пропущенный звонок | 1002 · Азиз Каримов']);
  });

  testWidgets('два пропущенных: в заголовке число 2', (tester) async {
    final engine = DemoEngine();
    final keeper = (await pumpApp(tester, saved: realAccount, savedPassword: 'secret', engine: (_) => engine)).keeper;
    for (var i = 0; i < 2; i++) {
      await ringIn(tester);
      await callerGivesUp(tester, engine);
    }
    expect(missedLog(keeper).last, 'missed: Пропущенные звонки: 2 | 1002 · Азиз Каримов, 1002 · Азиз Каримов');
  });

  /// Отметка о пропущенных на вкладке истории.
  final mark = find.byKey(Key('tab.${AppTab.history.index}.mark'));
  final historyTab = find.byKey(Key('tab.${AppTab.history.index}'));
  final dialTab = find.byKey(Key('tab.${AppTab.dial.index}'));

  testWidgets('окно открылось на клавиатуре: уведомление и отметка остаются, пока не открыта история', (tester) async {
    final engine = DemoEngine();
    final keeper = (await pumpApp(tester, saved: realAccount, savedPassword: 'secret', engine: (_) => engine)).keeper;
    expect(mark, findsNothing);
    await ringIn(tester);
    await callerGivesUp(tester, engine);
    // Телефон разблокировали: окно на экране, но открыта клавиатура.
    keeper.onMissedSeen.emit(null);
    await tester.pumpAndSettle();
    expect(keeper.log, isNot(contains('clearMissed')));
    expect(mark, findsOneWidget);
    // Счёт продолжается: первого звонка человек ещё не видел.
    await ringIn(tester);
    await callerGivesUp(tester, engine);
    expect(missedLog(keeper).last, 'missed: Пропущенные звонки: 2 | 1002 · Азиз Каримов, 1002 · Азиз Каримов');

    await tester.tap(historyTab);
    await tester.pumpAndSettle();
    expect(keeper.log, contains('clearMissed'));
    expect(mark, findsNothing);
    await tester.tap(dialTab);
    await tester.pumpAndSettle();
    await ringIn(tester);
    await callerGivesUp(tester, engine);
    expect(missedLog(keeper).last, 'missed: Пропущенный звонок | 1002 · Азиз Каримов', reason: 'счёт начался заново');
    expect(mark, findsOneWidget);
  });

  testWidgets('история уже открыта, но окно не видно: пропущенный прочитан, когда окно увидели', (tester) async {
    final engine = DemoEngine();
    final keeper = (await pumpApp(tester, saved: realAccount, savedPassword: 'secret', engine: (_) => engine)).keeper;
    await tester.tap(historyTab);
    await tester.pumpAndSettle();
    keeper.log.clear();
    await ringIn(tester);
    await callerGivesUp(tester, engine);
    expect(mark, findsOneWidget);
    expect(keeper.log, isNot(contains('clearMissed')));

    keeper.onMissedSeen.emit(null);
    await tester.pumpAndSettle();
    expect(keeper.log, contains('clearMissed'));
    expect(mark, findsNothing);
  });

  testWidgets('нажали на уведомление о пропущенном: открылась история, отметки больше нет', (tester) async {
    final engine = DemoEngine();
    final keeper = (await pumpApp(tester, saved: realAccount, savedPassword: 'secret', engine: (_) => engine)).keeper;
    await ringIn(tester);
    await callerGivesUp(tester, engine);
    expect(mark, findsOneWidget);
    keeper.onHistoryRequest.emit(null);
    await tester.pumpAndSettle();
    expect(tester.getSemantics(historyTab), isSemantics(isSelected: true));
    expect(mark, findsNothing);
    expect(keeper.log, contains('clearMissed'));

    // Просьба выполнена один раз: с истории можно уйти, и на следующее нажатие она откроется снова.
    await tester.tap(dialTab);
    await tester.pumpAndSettle();
    expect(tester.getSemantics(dialTab), isSemantics(isSelected: true));
    keeper.onHistoryRequest.emit(null);
    await tester.pumpAndSettle();
    expect(tester.getSemantics(historyTab), isSemantics(isSelected: true));
  });

  testWidgets('нажали на уведомление, когда открыто нижнее окно: оно закрылось, история видна', (tester) async {
    final keeper = (await pumpApp(tester, saved: realAccount, savedPassword: 'secret')).keeper;
    unawaited(
      showModalBottomSheet<void>(context: tester.element(historyTab), builder: (_) => const Text('нижнее окно')),
    );
    await tester.pumpAndSettle();
    expect(find.text('нижнее окно'), findsOneWidget);
    keeper.onHistoryRequest.emit(null);
    await tester.pumpAndSettle();
    expect(find.text('нижнее окно'), findsNothing);
    expect(tester.getSemantics(historyTab), isSemantics(isSelected: true));
  });

  testWidgets('нажатие на уведомление запустило приложение: сразу открыта история', (tester) async {
    await pumpApp(
      tester,
      saved: realAccount,
      savedPassword: 'secret',
      keeper: RecordingKeeper()..pendingHistory = true,
    );
    expect(tester.getSemantics(historyTab), isSemantics(isSelected: true));
  });

  testWidgets('нажатие на уведомление без входа в учётную запись: остаётся экран входа', (tester) async {
    final keeper = (await pumpApp(tester)).keeper;
    keeper.onHistoryRequest.emit(null);
    await tester.pumpAndSettle();
    expect(historyTab, findsNothing);
    expect(containerOf(tester).read(historyRequestProvider), isFalse);
  });

  testWidgets('вышли из учётной записи: уведомление о её пропущенных убрано', (tester) async {
    final engine = DemoEngine();
    final keeper = (await pumpApp(tester, saved: realAccount, savedPassword: 'secret', engine: (_) => engine)).keeper;
    expect(keeper.log, isNot(contains('clearMissed')), reason: 'уведомление с прошлого запуска человек ещё не видел');
    await ringIn(tester);
    await callerGivesUp(tester, engine);
    await containerOf(tester).read(sessionProvider.notifier).signOut();
    await tester.pumpAndSettle();
    expect(keeper.log, contains('clearMissed'));
    expect(containerOf(tester).read(missedCallsProvider), isEmpty);
  });

  testWidgets('приложение запустилось заново: отметка и счёт сохранились', (tester) async {
    final engine = DemoEngine();
    await pumpApp(tester, saved: realAccount, savedPassword: 'secret', engine: (_) => engine);
    await ringIn(tester);
    await callerGivesUp(tester, engine);
    final prefs = await SharedPreferences.getInstance();
    final saved = {for (final key in prefs.getKeys()) key: prefs.get(key)!};

    final next = DemoEngine();
    final keeper = (await pumpApp(tester, saved: saved, savedPassword: 'secret', engine: (_) => next)).keeper;
    expect(mark, findsOneWidget);
    await ringIn(tester);
    await callerGivesUp(tester, next);
    expect(missedLog(keeper).last, 'missed: Пропущенные звонки: 2 | 1002 · Азиз Каримов, 1002 · Азиз Каримов');

    await tester.tap(historyTab);
    await tester.pumpAndSettle();
    expect((await SharedPreferences.getInstance()).getKeys(), isNot(contains('missed')), reason: 'прочитано — стёрто');
  });

  testWidgets('историю закрывает экран звонка: прошлый пропущенный ещё не прочитан', (tester) async {
    final engine = DemoEngine();
    final keeper = (await pumpApp(tester, saved: realAccount, savedPassword: 'secret', engine: (_) => engine)).keeper;
    await tester.tap(historyTab);
    await tester.pumpAndSettle();
    await ringIn(tester);
    await callerGivesUp(tester, engine);
    keeper.log.clear();
    // Следующий звонок открыл окно, но на виду экран входящего.
    await ringIn(tester);
    keeper.onMissedSeen.emit(null);
    await tester.pumpAndSettle();
    expect(keeper.log, isNot(contains('clearMissed')));
    expect(containerOf(tester).read(missedCallsProvider), hasLength(1));

    // Звонок закончился, окно на экране — телефон сообщает об этом ещё раз (SadoEngine.kt, lockScreen).
    await callerGivesUp(tester, engine);
    keeper.onMissedSeen.emit(null);
    await tester.pumpAndSettle();
    expect(keeper.log, contains('clearMissed'));
    expect(mark, findsNothing);
  });

  testWidgets('стиль «Материал»: значок с отметкой остаётся посередине', (tester) async {
    final engine = DemoEngine();
    await pumpApp(tester, saved: {...realAccount, 'style': 'material'}, savedPassword: 'secret', engine: (_) => engine);
    final icon = find.descendant(of: historyTab, matching: find.byType(Icon));
    final before = tester.getCenter(icon);
    await ringIn(tester);
    await callerGivesUp(tester, engine);
    expect(mark, findsOneWidget);
    expect(tester.getCenter(icon), before);
    expect(tester.getSize(mark).width, lessThan(30), reason: 'точка у самого значка, а не на краю «пилюли»');
  });

  for (final style in ['sunset', 'material']) {
    testWidgets('вокруг точки ободок цвета меню, иначе в «$style» она слилась бы со значком', (tester) async {
      final engine = DemoEngine();
      await pumpApp(tester, saved: {...realAccount, 'style': style}, savedPassword: 'secret', engine: (_) => engine);
      await ringIn(tester);
      await callerGivesUp(tester, engine);
      final dot = tester.widget<Container>(find.descendant(of: mark, matching: find.byType(Container)));
      final border = (dot.decoration! as BoxDecoration).border! as Border;
      final menu = tester.widget<Material>(
        find.descendant(of: find.byType(HomeNavBar), matching: find.byType(Material)).first,
      );
      expect(border.top.color, menu.color);
      expect(border.top.width, greaterThanOrEqualTo(1.5));
    });
  }

  testWidgets('отметку слышно: вкладка истории озвучивает число пропущенных', (tester) async {
    final engine = DemoEngine();
    await pumpApp(tester, saved: realAccount, savedPassword: 'secret', engine: (_) => engine);
    await ringIn(tester);
    await callerGivesUp(tester, engine);
    expect(tester.getSemantics(historyTab), isSemantics(value: 'Пропущенный звонок', isButton: true));
  });

  testWidgets('звонок отклонён самим человеком: в истории он пропущенный, но уведомления нет', (tester) async {
    final engine = DemoEngine();
    final keeper = (await pumpApp(tester, saved: realAccount, savedPassword: 'secret', engine: (_) => engine)).keeper;
    await ringIn(tester);
    await tester.tap(find.byKey(const Key('call.decline')));
    await tester.pumpAndSettle();
    expect(missedLog(keeper), isEmpty);
    expect(mark, findsNothing);

    // Следующий звонок, на который просто не ответили, уведомляет как обычно — отметка «отклонил сам» не залипает.
    await ringIn(tester);
    await callerGivesUp(tester, engine);
    expect(missedLog(keeper), ['missed: Пропущенный звонок | 1002 · Азиз Каримов']);
  });

  testWidgets('демонстрационная учётная запись: уведомления и отметки нет', (tester) async {
    final engine = DemoEngine();
    final keeper = (await pumpApp(tester, saved: demoAccount, engine: (_) => engine)).keeper;
    await ringIn(tester);
    await callerGivesUp(tester, engine);
    expect(missedLog(keeper), isEmpty);
    expect(mark, findsNothing);
  });

  testWidgets('«Не беспокоить»: отклонённый автоматически тоже даёт уведомление', (tester) async {
    final keeper = (await pumpApp(tester, saved: {...realAccount, 'dnd': true}, savedPassword: 'secret')).keeper;
    await ringIn(tester);
    expect(missedLog(keeper), ['missed: Пропущенный звонок | 1002 · Азиз Каримов']);
  });

  testWidgets('звонят без конца: помним последние сто', (tester) async {
    await pumpApp(tester, saved: realAccount, savedPassword: 'secret');
    final missed = containerOf(tester).read(missedCallsProvider.notifier);
    for (var i = 1; i <= 130; i++) {
      missed.add('$i');
    }
    final kept = containerOf(tester).read(missedCallsProvider);
    expect(kept, hasLength(100));
    expect(kept.first, '31');
    expect(kept.last, '130');
  });

  testWidgets('имя из контактов — без номера: его человек знает', (tester) async {
    final engine = DemoEngine();
    final contacts = jsonEncode([const Contact(name: 'Азиз', number: '1002').toJson()]);
    final app = await pumpApp(
      tester,
      saved: {...realAccount, 'contacts': contacts},
      savedPassword: 'secret',
      engine: (_) => engine,
    );
    await ringIn(tester);
    await callerGivesUp(tester, engine);
    expect(missedLog(app.keeper), ['missed: Пропущенный звонок | Азиз']);
  });
}

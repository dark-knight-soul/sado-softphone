// Режим «Не беспокоить»: новый входящий отклоняется, человеку не показывается, в истории — пропущенный.
// Правило одно на оба звонка и решается один раз, когда звонок появился (calls/state/shown_calls_controller.dart).
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sado/core/models/history_entry.dart';
import 'package:sado/core/settings/settings_controller.dart';
import 'package:sado/features/calls/state/call_controller.dart';
import 'package:sado/features/calls/state/live_calls_controller.dart';
import 'package:sado/features/calls/state/other_call_controller.dart';
import 'package:sado/features/history/state/history_controller.dart';
import 'package:sado/sip/demo_engine.dart';

import '../support/actions.dart';
import '../support/fakes.dart';
import '../support/pump_app.dart';

/// Имитация, которая считает, сколько входящих отклонили «занято».
class _RejectSpy extends DemoEngine {
  int rejected = 0;

  @override
  void reject() {
    rejected++;
    super.reject();
  }
}

/// Имитация, у которой отказ «идёт до АТС»: после команды отклонить звонок ещё числится в движке, как
/// у настоящего SIP, пока АТС не подтвердит. Убирает его тест — когда «подтверждение пришло».
class _SlowRejectEngine extends DemoEngine {
  int rejected = 0;

  /// Как отклоняли второй звонок: true — «занято».
  final rejectedOther = <bool>[];

  @override
  void reject() => rejected++;

  @override
  void rejectOther({bool busy = false}) => rejectedOther.add(busy);
}

List<String> _missed(RecordingKeeper keeper) => keeper.log.where((e) => e.startsWith('missed:')).toList();

void main() {
  testWidgets('«Не беспокоить»: входящий не показывается, звонящему — отказ, в истории пропущенный', (tester) async {
    final engines = <_RejectSpy>[];
    final app = await pumpApp(
      tester,
      saved: {...realAccount, 'dnd': true},
      savedPassword: 'secret',
      engine: (_) => (engines..add(_RejectSpy())).last,
    );
    expect(find.text('1003 · не беспокоить'), findsOneWidget);
    expect(app.keeper.log.last, 'standby: 1003 · не беспокоить');

    await ringIn(tester);
    expect(find.text('Входящий звонок'), findsNothing);
    expect(engines.single.rejected, 1);
    expect(app.keeper.log.any((e) => e.startsWith('ring:')), isFalse);

    await tester.tap(find.byKey(tabKey(AppTab.history)));
    await tester.pumpAndSettle();
    expect(find.textContaining('пропущен'), findsOneWidget);

    // Выключаем — входящие снова показываются.
    await tester.tap(find.byKey(tabKey(AppTab.more)));
    await tester.pumpAndSettle();
    final off = find.descendant(of: find.byKey(const Key('settings.dnd')), matching: find.text('Выключено'));
    await revealSetting(tester, off);
    await tester.tap(off);
    await tester.pumpAndSettle();
    await ringIn(tester);
    expect(find.text('Входящий звонок'), findsOneWidget);
    await tester.tap(find.byKey(const Key('call.decline')));
    await tester.pumpAndSettle();
  });

  testWidgets('движок сообщает об отклонённом звонке ещё раз — отказ, строка в истории и уведомление одни', (
    tester,
  ) async {
    final engine = _SlowRejectEngine();
    final app = await pumpApp(
      tester,
      saved: {...realAccount, 'dnd': true},
      savedPassword: 'secret',
      engine: (_) => engine,
    );
    final container = containerOf(tester);

    engine.simulateIncoming(number: '1002');
    await tester.pump();
    expect(engine.rejected, 1);
    expect(container.read(callProvider), isNull);
    expect(container.read(liveCallsProvider).isEmpty, isTrue);
    expect(container.read(historyProvider).map((e) => e.kind), [CallKind.missed]);

    // Пока отказ идёт до АТС, движок называет тот же звонок снова — например, уже с именем.
    engine.callState.value = engine.call.value!.withName('Азиз Каримов');
    await tester.pump();
    expect(engine.rejected, 1, reason: 'решение о звонке принимается один раз');
    expect(container.read(callProvider), isNull);
    expect(app.keeper.log.any((e) => e.startsWith('ring:')), isFalse);

    // АТС подтвердила отказ: звонок пропал из движка.
    engine.callState.value = null;
    await tester.pump();
    expect(container.read(historyProvider), hasLength(1));
    expect(_missed(app.keeper), hasLength(1));
  });

  testWidgets('режим выключили, пока отказ ещё идёт: уже отклонённый звонок на экране не появляется', (tester) async {
    final engine = _SlowRejectEngine();
    await pumpApp(tester, saved: {...realAccount, 'dnd': true}, savedPassword: 'secret', engine: (_) => engine);
    final container = containerOf(tester);

    engine.simulateIncoming(number: '1002');
    await tester.pump();
    container.read(settingsProvider.notifier).setDnd(false);
    engine.callState.value = engine.call.value!.withName('Азиз Каримов');
    await tester.pump();
    expect(container.read(callProvider), isNull);
    expect(find.text('Входящий звонок'), findsNothing);
    expect(engine.rejected, 1);

    // Следующий звонок — уже при выключенном режиме — показывается как обычно.
    engine.callState.value = null;
    engine.simulateIncoming(number: '1005');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(container.read(callProvider)?.number, '1005');
    expect(engine.rejected, 1);
    container.read(callProvider.notifier).hangUp();
    await tester.pumpAndSettle();
  });

  testWidgets('второй звонок пришёл до включения режима: его не прячем и не отклоняем', (tester) async {
    final engine = _SlowRejectEngine();
    await pumpApp(tester, saved: realAccount, savedPassword: 'secret', engine: (_) => engine);
    final container = containerOf(tester);
    await callAndAnswer(tester, '1002');
    engine.simulateIncoming(number: '1005', name: 'Склад');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(container.read(otherCallProvider)?.number, '1005');

    // Человек включил «Не беспокоить», а движок назвал ожидающий звонок ещё раз.
    container.read(settingsProvider.notifier).setDnd(true);
    engine.otherState.value = engine.other.value!.withName('Склад №2');
    await tester.pump();
    expect(container.read(otherCallProvider)?.name, 'Склад №2', reason: 'звонок, который человек уже видел, остаётся');
    expect(engine.rejectedOther, isEmpty);

    engine.otherState.value = null;
    engine.hangUp();
    await tester.pumpAndSettle();
  });

  testWidgets('отклонённый второй звонок не показывается, даже когда движок ставит его на место текущего', (
    tester,
  ) async {
    final engine = _SlowRejectEngine();
    final app = await pumpApp(
      tester,
      saved: {...realAccount, 'dnd': true},
      savedPassword: 'secret',
      engine: (_) => engine,
    );
    final container = containerOf(tester);
    await callAndAnswer(tester, '1002');
    engine.simulateIncoming(number: '1005', name: 'Склад');
    await tester.pump();
    expect(engine.rejectedOther, [true]);
    expect(container.read(otherCallProvider), isNull);

    // Разговор закончился раньше, чем АТС подтвердила отказ: движок переносит ожидающий звонок в текущие.
    engine.hangUp();
    await tester.pump();
    expect(engine.call.value?.number, '1005');
    expect(container.read(callProvider), isNull);
    expect(container.read(liveCallsProvider).isEmpty, isTrue);
    expect(app.keeper.log.any((e) => e.startsWith('ring:')), isFalse);

    engine.callState.value = null;
    await tester.pumpAndSettle();
    // В истории два звонка: пропущенный (записан сразу, как был отклонён) и сам разговор.
    expect(container.read(historyProvider).map((e) => e.kind).toSet(), {CallKind.missed, CallKind.outgoing});
    expect(container.read(historyProvider), hasLength(2));
    expect(_missed(app.keeper), ['missed: Пропущенный звонок | 1005 · Склад']);
  });
}

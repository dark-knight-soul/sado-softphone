// Входящий звонок: экран, способы ответа (кнопки, свайп, ползунок, пилюля) и «Без звука».
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sado/core/l10n/strings.dart';
import 'package:sado/core/settings/settings_controller.dart';
import 'package:sado/features/calls/state/call_controller.dart';
import 'package:sado/features/calls/ui/widgets/answer_gesture.dart';
import 'package:sado/features/calls/ui/widgets/pill_answer.dart';
import 'package:sado/features/calls/ui/widgets/swipe_answer.dart';
import 'package:sado/sip/demo_engine.dart';
import 'package:sado/sip/models/call_info.dart';

import '../support/actions.dart';
import '../support/pump_app.dart';

/// Тянет ручку на [out], а потом резко бросает её обратно на [back] и отпускает.
Future<void> _dragAndFlingBack(WidgetTester tester, Finder handle, {required Offset out, required Offset back}) async {
  final gesture = await tester.startGesture(tester.getCenter(handle));
  var time = Duration.zero;
  // Не спеша уводим ручку в сторону…
  for (var i = 0; i < 10; i++) {
    time += const Duration(milliseconds: 20);
    await gesture.moveBy(out / 10, timeStamp: time);
  }
  // …держим (скорость считается по последним движениям — прежние в расчёт попасть не должны)…
  time += const Duration(milliseconds: 300);
  // …и резко бросаем обратно.
  for (var i = 0; i < 5; i++) {
    time += const Duration(milliseconds: 8);
    await gesture.moveBy(back / 5, timeStamp: time);
  }
  await gesture.up(timeStamp: time);
  await tester.pump(const Duration(milliseconds: 300));
}

/// Движок, который на «Ответить» сразу не отвечает — как при медленной сети: звонок остаётся входящим,
/// а движок только считает, сколько раз его просили.
class _SlowAnswer extends DemoEngine {
  int accepts = 0;

  @override
  void accept() => accepts++;
}

/// Отвечает на входящий жестом способа [mode].
Future<void> _answerBy(WidgetTester tester, AnswerMode mode) async {
  switch (mode) {
    case AnswerMode.pill:
      await tester.drag(find.byKey(const Key('answer.pill')), const Offset(140, 0));
    case AnswerMode.swipe:
      await tester.drag(find.byKey(const Key('answer.swipe')), const Offset(0, -110));
    case AnswerMode.slider:
      await tester.drag(find.byKey(const Key('answer.slider')), const Offset(330, 0));
    case AnswerMode.buttons || AnswerMode.auto:
      await tester.tap(find.byKey(const Key('call.accept')));
  }
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  for (final mode in const [AnswerMode.pill, AnswerMode.swipe, AnswerMode.slider]) {
    testWidgets('защёлка ответа (${mode.name}): повтор не уходит; звонок всё ещё входящий — через '
        '${answerLatchHold.inSeconds} с жест снова работает; «Отклонить» доступно сразу', (tester) async {
      final semantics = tester.ensureSemantics();
      final engine = _SlowAnswer();
      await pumpApp(tester, saved: {...demoAccount, 'answerMode': mode.name}, engine: (_) => engine);
      await ringIn(tester);

      await _answerBy(tester, mode);
      expect(engine.accepts, 1);
      expect(containerOf(tester).read(callProvider)!.phase, CallPhase.incoming, reason: 'АТС ещё не ответила');

      await _answerBy(tester, mode);
      expect(engine.accepts, 1, reason: 'пока защёлка держит, второй ответ не уходит');

      // Прошло время, а звонок так и не соединился: защёлка снимается, ручка возвращается на место.
      await tester.pump(answerLatchHold);
      await tester.pump(const Duration(milliseconds: 300));
      await _answerBy(tester, mode);
      expect(engine.accepts, 2, reason: 'можно ответить снова');

      // «Отклонить» защёлка ответа не держит: у ползунка это отдельная кнопка, у жестов — действие озвучки.
      final s = S.of(tester.element(find.byType(Scaffold).first));
      if (mode == AnswerMode.slider) {
        await tester.tap(find.byKey(const Key('call.decline')));
      } else {
        tester.semantics.customAction(
          find.semantics.byAction(SemanticsAction.customAction),
          CustomSemanticsAction(label: s.decline),
        );
      }
      await tester.pumpAndSettle();
      expect(containerOf(tester).read(callProvider), isNull, reason: 'звонок отклонён');
      semantics.dispose();
    });
  }

  testWidgets('защёлка снимается только у того же входящего: звонок соединился — таймер ничего не трогает', (
    tester,
  ) async {
    await pumpApp(tester, saved: {...demoAccount, 'answerMode': 'pill'});
    await ringIn(tester);
    await _answerBy(tester, AnswerMode.pill);
    expect(containerOf(tester).read(callProvider)!.phase, CallPhase.active);
    // Экран входящего ушёл, его таймер закрыт: ни ошибок, ни повисших таймеров.
    await tester.pump(answerLatchHold);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(const Key('call.hangup')));
    await tester.pumpAndSettle();
  });

  group('засчитан ли жест ответа (swipeCommitted)', () {
    const fast = flingVelocity + 100;

    test('пройдена нужная доля пути — засчитан, в любую сторону и без взмаха', () {
      expect(swipeCommitted(0.6, velocity: 0, threshold: 0.6), isTrue);
      expect(swipeCommitted(-0.7, velocity: 0, threshold: 0.6), isTrue);
      expect(swipeCommitted(0.5, velocity: 0, threshold: 0.6), isFalse);
    });

    test('быстрый взмах в сторону движения засчитан и на неполном пути, но не с места', () {
      expect(swipeCommitted(0.3, velocity: fast, threshold: 0.6), isTrue);
      expect(swipeCommitted(-0.3, velocity: -fast, threshold: 0.6), isTrue);
      expect(swipeCommitted(0.3, velocity: flingVelocity - 100, threshold: 0.6), isFalse, reason: 'медленно');
      expect(swipeCommitted(0.1, velocity: fast, threshold: 0.6), isFalse, reason: 'ручка почти на месте');
    });

    test('взмах обратно, против смещения, — это отмена, а не ответ и не сброс', () {
      expect(swipeCommitted(0.3, velocity: -fast, threshold: 0.6), isFalse, reason: 'тянули «ответить», бросили назад');
      expect(
        swipeCommitted(-0.3, velocity: fast, threshold: 0.6),
        isFalse,
        reason: 'тянули «отклонить», бросили назад',
      );
    });
  });

  testWidgets('звонок закрывает окна, открытые поверх: экран входящего не остаётся под ними', (tester) async {
    await pumpApp(tester, saved: demoAccount);
    await tester.tap(find.byKey(tabKey(AppTab.contacts)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('contacts.add')));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);

    await ringIn(tester);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.byKey(const Key('call.accept')), findsOneWidget);
    // Кнопка «Принять» действительно доступна для нажатия, а не закрыта чем-то сверху.
    await tester.tap(find.byKey(const Key('call.accept')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('call.hangup')), findsOneWidget);
  });

  testWidgets('входящий звонок (демонстрация): принять — начинается разговор', (tester) async {
    await pumpApp(tester, saved: demoAccount);

    await tester.tap(find.byKey(tabKey(AppTab.more)));
    await tester.pumpAndSettle();
    await revealSetting(tester, find.byKey(const Key('settings.demoIncoming')));
    await tester.tap(find.byKey(const Key('settings.demoIncoming')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Входящий звонок'), findsOneWidget);
    expect(find.text('Азиз Каримов'), findsWidgets);

    await tester.tap(find.byKey(const Key('call.accept')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('call.hangup')), findsOneWidget);

    await tester.tap(find.byKey(const Key('call.hangup')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('call.hangup')), findsNothing);
  });

  testWidgets('кнопки «Принять» и «Отклонить» стоят внизу экрана, а не посередине', (tester) async {
    const size = Size(394, 853);
    await pumpApp(tester, saved: {...demoAccount, 'answerMode': 'buttons'}, size: size);
    await ringIn(tester);
    expect(tester.getCenter(find.byKey(const Key('call.accept'))).dy, greaterThan(size.height * 0.7));
    expect(tester.getCenter(find.byKey(const Key('call.decline'))).dy, greaterThan(size.height * 0.7));
  });

  testWidgets('ответ свайпом: вверх — разговор, вниз — отклонить, короткое движение не считается', (tester) async {
    await pumpApp(tester, saved: {...demoAccount, 'answerMode': 'swipe'});

    await ringIn(tester);
    expect(find.text('Вверх — ответить'), findsOneWidget);
    expect(find.text('Вниз — отклонить'), findsOneWidget);
    expect(find.byKey(const Key('call.accept')), findsNothing);

    // Короткое движение — случайное касание: звонок остаётся входящим.
    await tester.drag(find.byKey(const Key('answer.swipe')), const Offset(0, -25));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Входящий звонок'), findsOneWidget);

    await tester.drag(find.byKey(const Key('answer.swipe')), const Offset(0, -110));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('call.hangup')), findsOneWidget);
    await tester.tap(find.byKey(const Key('call.hangup')));
    await tester.pumpAndSettle();

    await ringIn(tester);
    await tester.drag(find.byKey(const Key('answer.swipe')), const Offset(0, 110));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('Входящий звонок'), findsNothing);
    expect(find.byKey(const Key('call.hangup')), findsNothing);
  });

  testWidgets('ответ ползунком: довели до конца — разговор, не довели — нет; «Отклонить» отклоняет', (tester) async {
    await pumpApp(tester, saved: {...demoAccount, 'answerMode': 'slider'});

    await ringIn(tester);
    expect(find.text('Проведите, чтобы ответить'), findsOneWidget);

    await tester.drag(find.byKey(const Key('answer.slider')), const Offset(90, 0));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Входящий звонок'), findsOneWidget);

    await tester.drag(find.byKey(const Key('answer.slider')), const Offset(330, 0));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('call.hangup')), findsOneWidget);
    await tester.tap(find.byKey(const Key('call.hangup')));
    await tester.pumpAndSettle();

    await ringIn(tester);
    await tester.tap(find.byKey(const Key('call.decline')));
    await tester.pumpAndSettle();
    expect(find.text('Входящий звонок'), findsNothing);
  });

  testWidgets('входящий: «Без звука» глушит мелодию, звонок остаётся; свайп в стороны отвечает и отклоняет', (
    tester,
  ) async {
    final keeper = (await pumpApp(
      tester,
      saved: {...realAccount, 'answerMode': 'pill'},
      savedPassword: 'secret',
    )).keeper;

    await ringIn(tester);
    expect(keeper.log.any((e) => e.endsWith('без звука')), isFalse);
    await tester.tap(find.byKey(const Key('call.silence')));
    await tester.pump();
    expect(keeper.log.where((e) => e.startsWith('ring:')).last, endsWith('без звука'));
    expect(find.text('Входящий звонок'), findsOneWidget);

    // Короткое движение не считается.
    await tester.drag(find.byKey(const Key('answer.pill')), const Offset(30, 0));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Входящий звонок'), findsOneWidget);

    await tester.drag(find.byKey(const Key('answer.pill')), const Offset(140, 0));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('call.hangup')), findsOneWidget);
    await tester.tap(find.byKey(const Key('call.hangup')));
    await tester.pumpAndSettle();

    await ringIn(tester);
    // У нового звонка мелодия снова включена.
    expect(keeper.log.where((e) => e.startsWith('ring:')).last.endsWith('без звука'), isFalse);
    await tester.drag(find.byKey(const Key('answer.pill')), const Offset(-140, 0));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('Входящий звонок'), findsNothing);
    expect(find.byKey(const Key('call.hangup')), findsNothing);
  });

  testWidgets('способ ответа «как в стиле»: «Купертино» — ползунок, «Материал» — пилюля, остальные — кнопки', (
    tester,
  ) async {
    await pumpApp(tester, saved: {...demoAccount, 'style': 'cupertino'});
    await ringIn(tester);
    expect(find.byKey(const Key('answer.slider')), findsOneWidget);
    // В «Купертино» «Отклонить» и «Без звука» — маленькие круглые кнопки над ползунком.
    expect(find.byKey(const Key('call.decline')), findsOneWidget);
    expect(find.byKey(const Key('call.silence')), findsOneWidget);
    await tester.tap(find.byKey(const Key('call.decline')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('answer.slider')), findsNothing);

    await pumpApp(tester, saved: {...demoAccount, 'style': 'material'});
    await ringIn(tester);
    expect(find.byType(PillSwipeAnswer), findsOneWidget);

    await pumpApp(tester, saved: {...demoAccount, 'style': 'emerald'});
    await ringIn(tester);
    expect(find.byKey(const Key('call.accept')), findsOneWidget);
  });

  testWidgets('«пилюля»: потянули и резко бросили обратно — звонок остался входящим', (tester) async {
    await pumpApp(tester, saved: {...demoAccount, 'answerMode': 'pill'});
    final pill = find.byKey(const Key('answer.pill'));

    // Потянули «ответить» дальше порога, передумали и бросили ручку назад: отпущена на трети пути.
    await ringIn(tester);
    await _dragAndFlingBack(tester, pill, out: const Offset(130, 0), back: const Offset(-70, 0));
    expect(find.text('Входящий звонок'), findsOneWidget, reason: 'бросок назад не должен отвечать');
    expect(containerOf(tester).read(callProvider)!.phase, CallPhase.incoming);

    // Зеркально: потянули «отклонить» и бросили назад — звонок не сброшен.
    await _dragAndFlingBack(tester, pill, out: const Offset(-130, 0), back: const Offset(70, 0));
    expect(find.text('Входящий звонок'), findsOneWidget, reason: 'бросок назад не должен отклонять');
    expect(containerOf(tester).read(callProvider)!.phase, CallPhase.incoming);

    // Ручка вернулась на место и по-прежнему работает: обычный взмах в сторону «ответить» отвечает.
    await tester.fling(pill, const Offset(60, 0), 2000);
    await tester.pump(const Duration(milliseconds: 300));
    expect(containerOf(tester).read(callProvider)!.phase, CallPhase.active);
  });

  testWidgets('свайп вверх-вниз: потянули и резко бросили обратно — звонок остался входящим', (tester) async {
    await pumpApp(tester, saved: {...demoAccount, 'answerMode': 'swipe'});
    final handle = find.byKey(const Key('answer.swipe'));

    await ringIn(tester);
    // Ход ручки на этом экране — 96 точек: от него отсчитаны движения ниже.
    expect(tester.widget<VerticalSwipeAnswer>(find.byType(VerticalSwipeAnswer)).travel, 96);
    await _dragAndFlingBack(tester, handle, out: const Offset(0, -90), back: const Offset(0, 50));
    expect(find.text('Входящий звонок'), findsOneWidget, reason: 'бросок вниз после движения вверх не должен отвечать');
    expect(containerOf(tester).read(callProvider)!.phase, CallPhase.incoming);

    await _dragAndFlingBack(tester, handle, out: const Offset(0, 90), back: const Offset(0, -50));
    expect(
      find.text('Входящий звонок'),
      findsOneWidget,
      reason: 'бросок вверх после движения вниз не должен отклонять',
    );
    expect(containerOf(tester).read(callProvider)!.phase, CallPhase.incoming);

    // Обычный взмах вверх по-прежнему отвечает.
    await tester.fling(handle, const Offset(0, -60), 2000);
    await tester.pump(const Duration(milliseconds: 300));
    expect(containerOf(tester).read(callProvider)!.phase, CallPhase.active);
  });
}

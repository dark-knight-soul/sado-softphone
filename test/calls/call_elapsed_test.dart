// Таймер разговора: отсчёт от начала разговора; если начало ещё не известно — от появления таймера на экране.
// Строка под именем (CallStatusLine): слово фазы, а в разговоре — тот же таймер.
// Время в testWidgets ненастоящее: и таймеры, и clock.now() идут только когда тест «проматывает» его через pump.
import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sado/features/calls/ui/widgets/call_elapsed.dart';

import '../support/widget_host.dart';

const _style = TextStyle(fontSize: 16);

void main() {
  testWidgets('отсчёт идёт от начала разговора', (tester) async {
    await pumpWidgetIn(
      tester,
      CallElapsed(
        since: clock.now().subtract(const Duration(minutes: 1, seconds: 5, milliseconds: 300)),
        style: _style,
      ),
    );
    expect(find.text('01:05'), findsOneWidget);
  });

  testWidgets('начало в будущем (часы телефона перевели) — на экране 00:00, а не отрицательное время', (tester) async {
    await pumpWidgetIn(tester, CallElapsed(since: clock.now().add(const Duration(minutes: 3)), style: _style));
    expect(find.text('00:00'), findsOneWidget);
  });

  testWidgets('начало не известно: отсчёт с появления на экране и не начинается заново при перерисовке', (
    tester,
  ) async {
    late StateSetter rebuild;
    await pumpWidgetIn(
      tester,
      StatefulBuilder(
        builder: (context, setState) {
          rebuild = setState;
          // Каждая перерисовка даёт таймеру новый виджет — как делает экран разговора.
          return CallElapsed(since: null, style: _style.copyWith(color: Colors.black));
        },
      ),
    );
    expect(find.text('00:00'), findsOneWidget);
    final state = tester.state(find.byType(CallElapsed));

    // Проматываем секунду и перерисовываем экран несколько раз.
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('00:01'), findsOneWidget);
    for (var i = 0; i < 3; i++) {
      rebuild(() {});
      await tester.pump();
    }
    expect(tester.state(find.byType(CallElapsed)), same(state), reason: 'таймер тот же, а не новый');
    expect(find.text('00:01'), findsOneWidget, reason: 'время идёт от появления на экране, а не от перерисовки');
  });

  testWidgets('строка под именем: слово фазы, в разговоре — время; отсчёт с ответа, а не с начала вызова', (
    tester,
  ) async {
    late StateSetter rebuild;
    var (word, ticking) = ('Вызов…', false);
    await pumpWidgetIn(
      tester,
      StatefulBuilder(
        builder: (context, setState) {
          rebuild = setState;
          return CallStatusLine(word: word, ticking: ticking, style: _style);
        },
      ),
    );
    expect(find.text('Вызов…'), findsOneWidget);
    // Вызов шёл пять секунд; время начала разговора не известно — отсчёт идёт с ответа.
    await tester.pump(const Duration(seconds: 5));
    rebuild(() => (word, ticking) = ('Идёт разговор', true));
    await tester.pump();
    expect(find.text('00:00'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('00:01'), findsOneWidget);
    // Удержание: снова слово вместо времени.
    rebuild(() => (word, ticking) = ('На удержании', false));
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('На удержании'), findsOneWidget);
  });
}

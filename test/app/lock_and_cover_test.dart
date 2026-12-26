// Что нельзя сделать с чужими руками: дотянуться до главного экрана под звонком и нажать сквозь чужое окно.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sado/app/home_shell.dart';
import 'package:sado/sip/demo_engine.dart';

import '../support/actions.dart';
import '../support/fakes.dart';
import '../support/pump_app.dart';

void main() {
  testWidgets('во время звонка внешняя клавиатура (Tab) не достаёт до главного экрана под ним', (tester) async {
    final engine = DemoEngine();
    await pumpApp(tester, saved: realAccount, savedPassword: 'secret', engine: (_) => engine);
    bool inHome() {
      final at = FocusManager.instance.primaryFocus?.context;
      return at != null && at.findAncestorWidgetOfExactType<HomeShell>() != null;
    }

    Future<int> visits() async {
      var count = 0;
      for (var i = 0; i < 40; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        if (inHome()) count++;
      }
      return count;
    }

    expect(await visits(), greaterThan(0), reason: 'без звонка клавиатура работает как обычно');
    await ringIn(tester);
    expect(await visits(), 0);
    engine.hangUp();
    await tester.pumpAndSettle();
    expect(await visits(), greaterThan(0));
  });

  testWidgets('экран звонка проявляется, но главный экран сквозь него не просвечивает с первого же кадра', (
    tester,
  ) async {
    final engine = DemoEngine();
    await pumpApp(tester, saved: realAccount, savedPassword: 'secret', engine: (_) => engine);
    // Сплошной фон между главным экраном и экраном звонка.
    Finder curtain() => find.byWidgetPredicate(
      (w) =>
          w is Stack &&
          w.children.length == 3 &&
          w.children[1] is ColoredBox &&
          (w.children[1] as ColoredBox).color.a == 1,
    );
    expect(curtain(), findsNothing);
    engine.simulateIncoming(number: '1005');
    await tester.pump();
    expect(curtain(), findsOneWidget);
    engine.hangUp();
    await tester.pumpAndSettle();
    expect(curtain(), findsNothing);
  });

  testWidgets('открытая форма контакта пропадает с первым же кадром звонка, а не уезжает', (tester) async {
    final engine = DemoEngine();
    await pumpApp(tester, saved: demoAccount, engine: (_) => engine);
    await tester.tap(find.byKey(tabKey(AppTab.contacts)));
    await tester.pumpAndSettle();
    await tester.longPress(find.text('Азиз Каримов'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('contact.edit')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('contact.name')), findsOneWidget);

    engine.simulateIncoming(number: '1005', name: 'Склад');
    await tester.pump();
    expect(find.byKey(const Key('contact.name')), findsNothing);
    expect(find.text('Склад'), findsOneWidget);
    engine.hangUp();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('contact.name')), findsNothing);
  });

  group('касания сквозь чужое окно', () {
    testWidgets('не принимаем на экране входа и говорим об этом', (tester) async {
      final keeper = (await pumpApp(tester, saved: {'lang': 'ru'})).keeper;
      expect(keeper.guarded, isTrue);
      keeper.onCoveredTouch.emit(null);
      await tester.pump();
      expect(find.text('Поверх SADO открыто другое приложение. Закройте его и нажмите ещё раз'), findsOneWidget);
    });

    testWidgets('в приложении принимаем, пока в поле набора не встал номер из ссылки', (tester) async {
      final keeper = RecordingKeeper();
      await pumpApp(tester, saved: realAccount, savedPassword: 'secret', keeper: keeper);
      expect(keeper.guarded, isFalse);

      keeper.onDialRequest.emit('+99890');
      await tester.pumpAndSettle();
      expect(keeper.guarded, isTrue);
      // Человек поправил номер сам — он больше не «из ссылки».
      await tester.tap(find.byKey(const Key('key.1')));
      await tester.pump();
      expect(keeper.guarded, isFalse);

      keeper.onDialRequest.emit('1002');
      await tester.pumpAndSettle();
      expect(keeper.guarded, isTrue);
      // Касание не принято: номер из ссылки убираем, и касания снова работают.
      keeper.onCoveredTouch.emit(null);
      await tester.pumpAndSettle();
      expect(find.text('1002'), findsNothing);
      expect(keeper.guarded, isFalse);

      // Сообщение внизу экрана уходит само — до этого оно закрывает кнопку вызова.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      keeper.onDialRequest.emit('1002');
      await tester.pumpAndSettle();
      expect(keeper.guarded, isTrue);
      await tester.tap(find.byKey(const Key('dialer.call')));
      await tester.pump();
      expect(keeper.guarded, isFalse, reason: 'позвонили — поле пустое');
      await tester.tap(find.byKey(const Key('call.hangup')));
      await tester.pumpAndSettle();
    });
  });

  testWidgets('карточка второго звонка: у незнакомого рядом с именем стоит номер, у своего — только имя', (
    tester,
  ) async {
    final engine = DemoEngine();
    await pumpApp(tester, saved: realAccount, savedPassword: 'secret', engine: (_) => engine);
    await callAndAnswer(tester, '1002');
    engine.simulateIncoming(number: '1005', name: 'Директор');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('1005 · Директор'), findsOneWidget);
    engine.rejectOther();
    engine.hangUp();
    await tester.pumpAndSettle();
  });
}

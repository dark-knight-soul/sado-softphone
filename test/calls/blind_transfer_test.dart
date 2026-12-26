// Перевод звонка без консультации («слепой»).
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sado/sip/demo_engine.dart';

import '../support/actions.dart';
import '../support/pump_app.dart';

/// Имитация, которая запоминает, куда перевели звонок.
class _TransferSpy extends DemoEngine {
  String? transferredTo;

  @override
  void transfer(String target) {
    transferredTo = target;
    super.transfer(target);
  }
}

void main() {
  testWidgets('телефон заблокирован: перевод просит разблокировать, а без этого не открывается', (tester) async {
    final engine = _TransferSpy();
    final app = await pumpApp(tester, saved: realAccount, savedPassword: 'secret', engine: (_) => engine);
    await callAndAnswer(tester, '1002');
    app.keeper.unlocks = false;
    await tester.tap(find.byKey(const Key('call.transfer')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(app.keeper.log, contains('unlock'));
    expect(find.text('Сначала разблокируйте телефон'), findsWidgets);
    expect(find.byKey(const Key('transfer.number')), findsNothing);

    // Разблокировали — окно открылось. Пока набирали номер, телефон заблокировался снова: перевода нет.
    app.keeper.unlocks = true;
    await tester.tap(find.byKey(const Key('call.transfer')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    for (final d in '1005'.split('')) {
      await tester.tap(find.byKey(Key('transfer.key.$d')));
    }
    await tester.pump();
    app.keeper.unlocks = false;
    await tester.tap(find.byKey(const Key('transfer.submit')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(engine.transferredTo, isNull);
    engine.hangUp();
    await tester.pumpAndSettle();
  });

  testWidgets('телефон заблокирован: «Соединить» двух собеседников тоже просит разблокировать', (tester) async {
    final engine = DemoEngine();
    final app = await pumpApp(tester, saved: realAccount, savedPassword: 'secret', engine: (_) => engine);
    await startTwoCalls(tester, engine);
    app.keeper.unlocks = false;
    await tester.tap(find.byKey(const Key('call.connect')));
    await tester.pump(const Duration(milliseconds: 500));
    expect(app.keeper.log, contains('unlock'));
    expect(engine.call.value, isNotNull);
    expect(engine.other.value, isNotNull, reason: 'разговоры не соединены');

    app.keeper.unlocks = true;
    await tester.tap(find.byKey(const Key('call.connect')));
    await tester.pumpAndSettle();
    expect(engine.other.value, isNull);
    expect(engine.call.value, isNull);
  });

  testWidgets('перевод звонка: вводим номер — звонок переводится и завершается; до ответа кнопка неактивна', (
    tester,
  ) async {
    final engines = <_TransferSpy>[];
    await pumpApp(
      tester,
      saved: realAccount,
      savedPassword: 'secret',
      engine: (_) => (engines..add(_TransferSpy())).last,
    );

    for (final d in '1002'.split('')) {
      await tester.tap(find.byKey(Key('key.$d')));
    }
    await tester.tap(find.byKey(const Key('dialer.call')));
    await tester.pump(const Duration(milliseconds: 300));
    // Пока идёт вызов, переводить нечего.
    await tester.tap(find.byKey(const Key('call.transfer')), warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('transfer.number')), findsNothing);

    await waitForDemoAnswer(tester);
    await tester.tap(find.byKey(const Key('call.transfer')));
    // Два шага: первый запускает выезд окна, второй даёт ему доехать.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    // Номер набирается клавишами приложения: поля ввода (а значит и клавиатуры телефона) в окне нет.
    expect(find.byType(TextField), findsNothing);
    for (final d in '10055'.split('')) {
      await tester.tap(find.byKey(Key('transfer.key.$d')));
    }
    await tester.pump();
    await tester.tap(find.byKey(const Key('transfer.backspace')));
    await tester.pump();
    expect(tester.widget<Text>(find.byKey(const Key('transfer.number'))).data, '1005');
    await tester.tap(find.byKey(const Key('transfer.submit')));
    await tester.pumpAndSettle();

    expect(engines.single.transferredTo, '1005');
    expect(find.byKey(const Key('call.hangup')), findsNothing);
  });

  testWidgets('перевод на городской номер: в окне он в читаемом виде, а переводится как набран', (tester) async {
    final engines = <_TransferSpy>[];
    await pumpApp(
      tester,
      saved: realAccount,
      savedPassword: 'secret',
      engine: (_) => (engines..add(_TransferSpy())).last,
    );
    await callAndAnswer(tester, '1002');
    await tester.tap(find.byKey(const Key('call.transfer')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    for (final d in '901234567'.split('')) {
      await tester.tap(find.byKey(Key('transfer.key.$d')));
    }
    await tester.pump();
    expect(tester.widget<Text>(find.byKey(const Key('transfer.number'))).data, '90 123 45 67');
    await tester.tap(find.byKey(const Key('transfer.submit')));
    await tester.pumpAndSettle();
    expect(engines.single.transferredTo, '901234567');
  });
}

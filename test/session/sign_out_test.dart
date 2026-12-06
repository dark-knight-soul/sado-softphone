// Выход из учётной записи: второй выход поверх первого не начинается (выход просят и кнопка «Выйти»,
// и владелец движка, у которого пропал пароль), неудачный выход можно повторить, а пока выход идёт,
// личные данные на телефон не пишутся — иначе их увидел бы следующий, кто войдёт.
//
// Порядок выхода: личные данные → пароль → сама учётная запись. Выход, сорвавшийся на полпути, оставляет
// человека вошедшим и на телефоне: после перезапуска он в своей учётной записи, а не на экране входа
// с чужой историей на телефоне.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sado/features/history/state/history_controller.dart';
import 'package:sado/features/history/state/missed_only_controller.dart';
import 'package:sado/session/session_controller.dart';
import 'package:sado/sip/demo_engine.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/actions.dart';
import '../support/pump_app.dart';
import 'broken_prefs.dart';

/// Одна строка истории звонков в том виде, в каком она лежит на телефоне.
final _oneCall = jsonEncode([
  {'number': '1005', 'kind': 'incoming', 'seconds': 5, 'at': 1},
]);

/// «Перезапуск» приложения: новый контейнер провайдеров с тем, что лежит на телефоне сейчас, — теми же
/// настройками и паролем [password].
Future<PumpedApp> _restart(WidgetTester tester, {required String? password}) async {
  final prefs = await SharedPreferences.getInstance();
  final disk = {for (final key in prefs.getKeys()) key: prefs.get(key)!};
  return pumpApp(tester, saved: disk, savedPassword: password);
}

void main() {
  testWidgets('два выхода сразу: выход один, обоим просившим отдаётся он же', (tester) async {
    final app = await pumpApp(tester, saved: {...realAccount, 'history': _oneCall}, savedPassword: 'secret');
    final prefs = await SharedPreferences.getInstance();
    // Стирание пароля «задерживается» — выход идёт, пока тест его не отпустит.
    final gate = app.passwords.clearGate = Completer<void>();
    final session = containerOf(tester).read(sessionProvider.notifier);
    expect(session.signingOut, isFalse);

    final byButton = session.signOut();
    final byEngineOwner = session.signOut();
    expect(identical(byButton, byEngineOwner), isTrue, reason: 'второй просивший получает уже идущий выход');
    await tester.pump();
    expect(session.signingOut, isTrue);
    expect(app.passwords.clears, 1);
    expect(prefs.getString('history'), isNull, reason: 'личные данные стираются первыми');
    expect(prefs.getString('account.server'), 'sado.test', reason: 'учётная запись стирается с телефона последней');
    expect(containerOf(tester).read(sessionProvider), isNotNull, reason: 'и объявленной остаётся до конца');

    gate.complete();
    await tester.pumpAndSettle();
    await byButton;
    await byEngineOwner;
    expect(app.passwords.clears, 1, reason: 'выход был один');
    expect(session.signingOut, isFalse);
    expect(containerOf(tester).read(sessionProvider), isNull);
    expect(find.byKey(const Key('login.submit')), findsOneWidget);
    // Удачный выход ничего не оставляет на телефоне.
    expect(prefs.getString('account.server'), isNull);
    expect(prefs.getString('account.number'), isNull);
    expect(app.passwords.value, isNull);
  });

  testWidgets('выйти не удалось: запись остаётся, ошибку получает просивший, следующий выход пробует заново', (
    tester,
  ) async {
    final app = await pumpApp(tester, saved: realAccount, savedPassword: 'secret');
    final prefs = await SharedPreferences.getInstance();
    final gate = app.passwords.clearGate = Completer<void>();
    final session = containerOf(tester).read(sessionProvider.notifier);

    final first = session.signOut();
    await tester.pump();
    gate.completeError(StateError('телефон не дал стереть пароль'));
    await expectLater(first, throwsStateError);
    expect(session.signingOut, isFalse, reason: 'сорвавшийся выход не держит отметку');
    expect(containerOf(tester).read(sessionProvider), isNotNull);
    expect(prefs.getString('account.server'), 'sado.test', reason: 'и на телефоне учётная запись осталась');
    expect(prefs.getString('account.number'), '1003');

    app.passwords.clearGate = null;
    await session.signOut();
    await tester.pumpAndSettle();
    expect(app.passwords.clears, 2, reason: 'второй выход — новый, а не тот, что сорвался');
    expect(containerOf(tester).read(sessionProvider), isNull);
    expect(prefs.getString('account.server'), isNull);
  });

  testWidgets('не стёрлась история: человек остаётся вошедшим — и после перезапуска тоже', (tester) async {
    final app = await pumpApp(
      tester,
      saved: {...realAccount, 'history': _oneCall},
      savedPassword: 'secret',
      wrapPrefs: (prefs) => BrokenPrefs(prefs, brokenRemove: 'history'),
    );
    await expectLater(containerOf(tester).read(sessionProvider.notifier).signOut(), throwsStateError);
    await tester.pumpAndSettle();
    final prefs = await SharedPreferences.getInstance();
    expect(containerOf(tester).read(sessionProvider), isNotNull);
    expect(prefs.getString('account.server'), 'sado.test', reason: 'до учётной записи выход не дошёл');
    expect(prefs.getString('account.number'), '1003');
    expect(app.passwords.value, 'secret', reason: 'и до пароля тоже');
    expect(prefs.getString('history'), _oneCall);

    final again = await _restart(tester, password: app.passwords.value);
    expect(containerOf(tester).read(sessionProvider), isNotNull, reason: 'после перезапуска — та же учётная запись');
    expect(find.byKey(const Key('login.submit')), findsNothing);
    expect(again.passwords.value, 'secret');
    final after = await SharedPreferences.getInstance();
    expect(after.getString('history'), _oneCall, reason: 'история — его собственная, при нём');
  });

  testWidgets('не стёрлась только сама учётная запись: при следующем запуске выход доводится до конца', (tester) async {
    final app = await pumpApp(
      tester,
      saved: {...realAccount, 'history': _oneCall},
      savedPassword: 'secret',
      wrapPrefs: (prefs) => BrokenPrefs(prefs, brokenRemove: 'account.server'),
    );
    await expectLater(containerOf(tester).read(sessionProvider.notifier).signOut(), throwsStateError);
    await tester.pumpAndSettle();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('history'), isNull, reason: 'личные данные уже стёрты');
    expect(app.passwords.value, isNull, reason: 'пароль тоже');
    expect(prefs.getString('account.server'), 'sado.test');

    // При запуске пароля не оказывается — владелец движка просит выйти, и выход доходит до конца.
    await _restart(tester, password: app.passwords.value);
    expect(find.byKey(const Key('login.submit')), findsOneWidget);
    expect(containerOf(tester).read(sessionProvider), isNull);
    final after = await SharedPreferences.getInstance();
    expect(after.getString('account.server'), isNull);
    expect(after.getString('account.number'), isNull);
  });

  testWidgets('при запуске пароля нет: выход доводится до конца — экран входа, на телефоне ничего', (tester) async {
    await pumpApp(tester, saved: {...realAccount, 'history': _oneCall});
    expect(find.byKey(const Key('login.submit')), findsOneWidget);
    expect(containerOf(tester).read(sessionProvider), isNull);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('history'), isNull);
    expect(prefs.getString('account.server'), isNull);
    expect(prefs.getString('account.number'), isNull);
  });

  testWidgets('вышли и вошли другим номером: фильтр истории снова «Все» — чужой выбор не достаётся', (tester) async {
    await pumpApp(tester, saved: realAccount, savedPassword: 'secret');
    final container = containerOf(tester);
    container.read(missedOnlyProvider.notifier).set(true);

    final session = container.read(sessionProvider.notifier);
    await session.signOut();
    await tester.pumpAndSettle();
    await session.signIn(server: 'sado.test', number: '1004', password: 'secret2');
    await tester.pumpAndSettle();
    expect(container.read(missedOnlyProvider), isFalse);
  });

  testWidgets('звонок закончился, пока идёт выход: прежняя история не возвращается на телефон', (tester) async {
    final engine = DemoEngine();
    final app = await pumpApp(
      tester,
      saved: {...realAccount, 'history': _oneCall},
      savedPassword: 'secret',
      engine: (_) => engine,
    );
    final prefs = await SharedPreferences.getInstance();
    await tester.tap(find.byKey(tabKey(AppTab.dial)));
    await tester.pumpAndSettle();
    await callAndAnswer(tester, '1002');

    final gate = app.passwords.clearGate = Completer<void>();
    final leaving = containerOf(tester).read(sessionProvider.notifier).signOut();
    await tester.pump();
    expect(prefs.getString('history'), isNull, reason: 'история с телефона уже стёрта, выход ещё идёт');

    // Разговор кончился именно сейчас: журнал звонков пишет строку в историю.
    engine.hangUp();
    await tester.pump();
    expect(containerOf(tester).read(historyProvider).first.number, '1002', reason: 'в памяти строка есть');
    expect(prefs.getString('history'), isNull, reason: 'а на телефон история не вернулась');

    gate.complete();
    await tester.pumpAndSettle();
    await leaving;
    expect(find.byKey(const Key('login.submit')), findsOneWidget);
    expect(prefs.getString('history'), isNull);
  });
}

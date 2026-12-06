// Вход: если учётную запись не удалось сохранить, на телефоне не остаётся ни подключённого номера,
// ни пароля без учётной записи.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sado/core/diagnostics/diagnostics_log.dart';
import 'package:sado/session/session_controller.dart';
import 'package:sado/sip/models/link_status.dart';

import '../support/pump_app.dart';
import 'broken_prefs.dart';

void main() {
  setUp(diagnosticsLog.clear);
  tearDown(diagnosticsLog.clear);

  testWidgets('пароль записался, а номер — нет: вход не удался, пароль стёрт, никто не вошёл', (tester) async {
    final app = await pumpApp(
      tester,
      saved: const {'lang': 'ru'},
      wrapPrefs: (prefs) => BrokenPrefs(prefs, brokenWrite: 'account.number'),
    );
    final container = containerOf(tester);
    final result = await container
        .read(sessionProvider.notifier)
        .signIn(server: 'sado.test', number: '1003', password: 'secret');
    await tester.pumpAndSettle();

    expect(result, const LinkStatus(LinkState.failed, LinkError.other));
    expect(container.read(sessionProvider), isNull);
    expect(app.passwords.value, isNull, reason: 'пароль без учётной записи на телефоне не остался');
    expect(app.passwords.clears, 1);
    expect(diagnosticsLog.entries.map((e) => e.place), contains('SessionController.signIn'));
    expect(find.byKey(const Key('login.submit')), findsOneWidget, reason: 'экран входа на месте');
  });

  testWidgets('не стёрся и пароль: ошибку получает просивший, в журнале — обе', (tester) async {
    final app = await pumpApp(
      tester,
      saved: const {'lang': 'ru'},
      wrapPrefs: (prefs) => BrokenPrefs(prefs, brokenWrite: 'account.number'),
    );
    // Стирание пароля «идёт», пока тест не скажет, чем оно кончилось.
    final gate = app.passwords.clearGate = Completer<void>();
    final container = containerOf(tester);
    final signIn = container
        .read(sessionProvider.notifier)
        .signIn(server: 'sado.test', number: '1003', password: 'secret');
    await tester.pumpAndSettle();
    expect(app.passwords.clears, 1, reason: 'после сбоя записи пароль начали стирать');

    gate.completeError(StateError('телефон не дал стереть пароль'));
    await expectLater(signIn, throwsStateError);
    await tester.pumpAndSettle();
    expect(container.read(sessionProvider), isNull);
    expect(
      diagnosticsLog.entries.map((e) => e.text),
      containsAll(['не удалось сохранить учётную запись', 'не удалось стереть пароль']),
    );
  });
}

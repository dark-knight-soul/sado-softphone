import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sado/sip/dial_target.dart';

import '../support/actions.dart';
import '../support/fakes.dart';
import '../support/pump_app.dart';

/// Текст в поле набора (поле видно только на вкладке набора: остальные вкладки скрыты).
String? _dialed(WidgetTester tester) {
  final field = find.byKey(const Key('dialer.number'));
  return field.evaluate().isEmpty ? null : tester.widget<Text>(field).data;
}

void main() {
  testWidgets('номер из ссылки при запуске попадает в поле набора', (tester) async {
    await pumpApp(tester, saved: demoAccount, keeper: RecordingKeeper()..pendingDial = '1004');
    expect(_dialed(tester), '1004');
    // Звонок сам не начался.
    expect(find.byKey(const Key('call.hangup')), findsNothing);
  });

  testWidgets('ссылка при открытом приложении переключает на набор', (tester) async {
    final keeper = (await pumpApp(tester, saved: demoAccount)).keeper;
    await tester.tap(find.byKey(tabKey(AppTab.history)));
    await tester.pumpAndSettle();
    expect(_dialed(tester), isNull, reason: 'экран набора скрыт');

    keeper.onDialRequest.emit('1005');
    await tester.pumpAndSettle();
    expect(_dialed(tester), '1005');
    expect(find.byKey(const Key('call.hangup')), findsNothing);
  });

  testWidgets('мусор из ссылки очищается', (tester) async {
    final keeper = (await pumpApp(tester, saved: demoAccount)).keeper;
    const raw = '100@evil.example;x=1';
    keeper.onDialRequest.emit(raw);
    await tester.pumpAndSettle();
    final shown = _dialed(tester)!;
    expect(shown, dialTarget(raw));
    expect(shown, isNot(contains('@')));
    expect(shown, isNot(contains(';')));
    expect(shown, isNot(contains('=')));
    expect(find.byKey(const Key('call.hangup')), findsNothing);
  });

  testWidgets('без входа в учётную запись ссылка отбрасывается', (tester) async {
    final keeper = (await pumpApp(tester)).keeper;
    keeper.onDialRequest.emit('1005');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('dialer.number')), findsNothing);
    expect(find.byKey(const Key('call.hangup')), findsNothing);
  });
}

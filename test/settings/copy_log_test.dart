// Кнопка «Скопировать журнал» в разделе «О приложении» (about_section.dart): журнал сбоев уходит только
// в буфер обмена — кому его переслать, решает человек.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sado/core/diagnostics/diagnostics_log.dart';
import 'package:sado/core/diagnostics/diagnostics_log_provider.dart';
import 'package:sado/features/settings/state/app_version.dart';

import '../support/actions.dart';
import '../support/pump_app.dart';

const _copyLog = Key('settings.copyLog');

/// Подменяет буфер обмена: то, что в него положили, попадает в [copied]. [fail] — буфер не принимает текст.
void _mockClipboard(WidgetTester tester, List<String> copied, {bool fail = false}) {
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method != 'Clipboard.setData') return null;
    if (fail) throw PlatformException(code: 'denied');
    final arguments = call.arguments as Map<Object?, Object?>;
    copied.add(arguments['text']! as String);
    return null;
  });
  addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
}

/// Открывает настройки и докручивает до кнопки журнала.
Future<void> _openCopyLog(WidgetTester tester) async {
  final more = find.byKey(tabKey(AppTab.more));
  // В стиле «Материал» вкладки «Ещё» в меню нет: настройки открываются кнопкой в строке поиска «Главной».
  if (more.evaluate().isEmpty) {
    await tester.tap(find.byKey(tabKey(AppTab.history)));
    await tester.pumpAndSettle();
  }
  await tester.tap(more);
  await tester.pumpAndSettle();
  await tester.scrollUntilVisible(find.byKey(_copyLog), 120, scrollable: scrollableOf('settings.list'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('журнал — в буфер обмена, первой строкой версия; человеку — «Скопировано»', (tester) async {
    final log = DiagnosticsLog()..note('EngineOwner.connect', 'АТС не ответила');
    final copied = <String>[];
    _mockClipboard(tester, copied);
    await pumpApp(tester, saved: demoAccount, overrides: [diagnosticsLogProvider.overrideWithValue(log)]);
    await _openCopyLog(tester);
    expect(find.text('Скопировать журнал'), findsOneWidget);

    await tester.tap(find.byKey(_copyLog));
    await tester.pump();

    expect(copied, hasLength(1));
    final lines = copied.single.trim().split('\n');
    expect(lines.first, startsWith('SADO $appVersion ('));
    expect(lines, hasLength(2));
    expect(lines.last, contains('EngineOwner.connect'));
    expect(lines.last, contains('АТС не ответила'));
    expect(find.text('Скопировано'), findsOneWidget);
  });

  testWidgets('буфер обмена не принял — «Скопировано» не говорим, сбой записан в журнал', (tester) async {
    final log = DiagnosticsLog();
    _mockClipboard(tester, [], fail: true);
    await pumpApp(tester, saved: demoAccount, overrides: [diagnosticsLogProvider.overrideWithValue(log)]);
    await _openCopyLog(tester);

    await tester.tap(find.byKey(_copyLog));
    await tester.pump();

    expect(find.text('Скопировано'), findsNothing);
    expect(log.entries.single.place, 'AboutSection.copyLog');
    expect(log.entries.single.errorType, 'PlatformException');
  });

  testWidgets('для озвучки экрана это кнопка с названием, нажимается не меньше 48 точек в высоту', (tester) async {
    final semantics = tester.ensureSemantics();
    // Мелкий шрифт в настройках телефона: сама строка тогда ниже 48 точек.
    tester.platformDispatcher.textScaleFactorTestValue = 0.8;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpApp(tester, saved: demoAccount);
    await _openCopyLog(tester);

    final node = tester.getSemantics(find.byKey(_copyLog));
    expect(node, isSemantics(label: 'Скопировать журнал', isButton: true, hasTapAction: true));
    // Высоту до 48 точек добирают прозрачные поля MinTapTarget.
    expect(node.rect.height, greaterThanOrEqualTo(48));
    semantics.dispose();
  });
}

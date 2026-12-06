// Экран видеозвонка ведёт себя как остальные экраны звонка: системная «Назад» с него не уводит,
// а значки строки состояния телефона — светлые (картинка под ними тёмная).
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sado/sip/demo_engine.dart';
import 'package:sado/sip/models/call_info.dart';

import '../support/pump_app.dart';
import '../support/spy_engine.dart';

/// Считает, сколько раз приложение попросило телефон закрыть себя (так кончается «Назад», которую никто
/// не перехватил).
List<String> _watchAppExit(WidgetTester tester) {
  final exits = <String>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'SystemNavigator.pop') exits.add(call.method);
    return null;
  });
  addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
  return exits;
}

Future<SpyEngine> _startVideoCall(WidgetTester tester) async {
  final engine = SpyEngine();
  await pumpApp(tester, saved: demoAccount, engine: (_) => engine);
  engine.videoAllowed = true;
  engine.simulateIncoming(number: '1002', name: 'Азиз Каримов', video: true);
  engine.accept();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  expect(find.byKey(const Key('call.video')), findsOneWidget);
  return engine;
}

void main() {
  testWidgets('без звонка «Назад» на главном экране закрывает приложение (для сравнения)', (tester) async {
    final exits = _watchAppExit(tester);
    await pumpApp(tester, saved: demoAccount);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(exits, hasLength(1));
  });

  testWidgets('видеозвонок: «Назад» не закрывает приложение и не убирает экран звонка', (tester) async {
    final exits = _watchAppExit(tester);
    final engine = await _startVideoCall(tester);

    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(exits, isEmpty, reason: 'приложение не свернулось и не закрылось');
    expect(find.byKey(const Key('call.video')), findsOneWidget);
    expect(engine.call.value!.phase, CallPhase.active, reason: 'разговор продолжается');
  });

  testWidgets('видеозвонок: значки строки состояния светлые и в светлой теме', (tester) async {
    await _startVideoCall(tester);
    expect(Theme.of(tester.element(find.byKey(const Key('call.video')))).brightness, Brightness.light);
    // Ближайшая к экрану видеозвонка настройка значков — она и действует.
    final region = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
      find
          .ancestor(
            of: find.byKey(const Key('call.video')),
            matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
          )
          .first,
    );
    expect(region.value, SystemUiOverlayStyle.light);
  });

  testWidgets('обычный разговор: «Назад» тоже не уводит с экрана звонка', (tester) async {
    final exits = _watchAppExit(tester);
    final engine = DemoEngine();
    await pumpApp(tester, saved: demoAccount, engine: (_) => engine);
    engine.simulateIncoming(number: '1002');
    engine.accept();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(exits, isEmpty);
    expect(find.byKey(const Key('call.hangup')), findsOneWidget);
  });
}

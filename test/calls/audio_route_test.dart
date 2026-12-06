import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sado/core/theme/style_ids.dart';
import 'package:sado/features/calls/state/call_controller.dart';
import 'package:sado/sip/demo_engine.dart';
import 'package:sado/sip/models/audio_route.dart';
import 'package:sado/sip/models/call_info.dart';

import '../support/actions.dart';
import '../support/pump_app.dart';
import '../support/spy_engine.dart';

CallInfo? currentCall(WidgetTester tester) => containerOf(tester).read(callProvider);

void main() {
  testWidgets('с трубкой и динамиком кнопка просто переключает, листа нет', (tester) async {
    await pumpApp(tester, saved: demoAccount, engine: (_) => DemoEngine());
    await callAndAnswer(tester, '5');

    await tester.tap(find.byKey(const Key('call.speaker')));
    await tester.pump();
    expect(find.byKey(const Key('output.speaker')), findsNothing);
    expect(currentCall(tester)!.speaker, isTrue);

    await tester.tap(find.byKey(const Key('call.speaker')));
    await tester.pump();
    expect(currentCall(tester)!.speaker, isFalse);
    expect(currentCall(tester)!.route, AudioKind.earpiece);
  });

  testWidgets('с Bluetooth кнопка открывает лист; выбор Bluetooth и динамика', (tester) async {
    await pumpApp(
      tester,
      saved: demoAccount,
      engine: (_) => SpyEngine(extraRoutes: const [AudioRoute(AudioKind.bluetooth, 'Buds')]),
    );
    await callAndAnswer(tester, '5');

    await tester.tap(find.byKey(const Key('call.speaker')));
    await tester.pumpAndSettle();
    expect(find.text('Куда выводить звук'), findsOneWidget);
    expect(find.text('Телефон'), findsOneWidget);
    expect(find.text('Bluetooth · Buds'), findsOneWidget);
    // Сейчас выбрана трубка — галочка одна.
    expect(find.byIcon(Icons.check), findsOneWidget);

    await tester.tap(find.byKey(const Key('output.bluetooth')));
    await tester.pumpAndSettle();
    expect(find.text('Куда выводить звук'), findsNothing);
    expect(currentCall(tester)!.route, AudioKind.bluetooth);
    expect(currentCall(tester)!.speaker, isFalse);
    expect(find.byIcon(Icons.bluetooth_audio), findsOneWidget);

    await tester.tap(find.byKey(const Key('call.speaker')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('output.speaker')));
    await tester.pumpAndSettle();
    expect(currentCall(tester)!.speaker, isTrue);
    expect(currentCall(tester)!.route, AudioKind.speaker);
  });

  testWidgets('лист закрывается сам, когда звонок закончился', (tester) async {
    await pumpApp(
      tester,
      saved: demoAccount,
      engine: (_) => SpyEngine(extraRoutes: const [AudioRoute(AudioKind.wired)]),
    );
    await callAndAnswer(tester, '5');
    await tester.tap(find.byKey(const Key('call.speaker')));
    await tester.pumpAndSettle();
    expect(find.text('Наушники'), findsOneWidget);

    containerOf(tester).read(callProvider.notifier).hangUp();
    await tester.pumpAndSettle();
    expect(find.text('Наушники'), findsNothing);
  });

  for (final id in SadoStyleId.values) {
    testWidgets('лист звука помещается на 320×568 в стиле ${id.name}', (tester) async {
      await pumpApp(
        tester,
        saved: {...demoAccount, 'style': id.name},
        engine: (_) => SpyEngine(
          extraRoutes: const [
            AudioRoute(AudioKind.bluetooth, 'Очень длинное название гарнитуры Bluetooth'),
            AudioRoute(AudioKind.wired),
          ],
        ),
        size: const Size(320, 568),
      );
      await callAndAnswer(tester, '5');
      await tester.tap(find.byKey(const Key('call.speaker')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('output.bluetooth')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}

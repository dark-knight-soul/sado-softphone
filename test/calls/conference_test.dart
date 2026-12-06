// Конференция «Объединить»: кнопка на строке удержанного звонка, номер временной комнаты, сбой.
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sado/core/models/pbx_features.dart';
import 'package:sado/features/calls/state/pbx_features_controller.dart';
import 'package:sado/sip/models/call_info.dart';

import '../support/actions.dart';
import '../support/pump_app.dart';
import '../support/spy_engine.dart';

const _sado = PbxFeatures(conferencePrefix: '*3');

/// Запускает приложение и доводит до двух разговоров: первый на удержании, второй — текущий.
Future<SpyEngine> _twoCalls(WidgetTester tester, {PbxFeatures features = _sado}) async {
  final engine = SpyEngine();
  await pumpApp(tester, saved: demoAccount, engine: (_) => engine);
  containerOf(tester).read(pbxFeaturesProvider.notifier).set(features);
  await startTwoCalls(tester, engine);
  return engine;
}

void main() {
  test('номер комнаты: префикс и случайный код нужной длины', () {
    final rooms = {for (var i = 0; i < 50; i++) _sado.newConferenceRoom()};
    for (final room in rooms) {
      expect(room, matches(RegExp(r'^\*3\d{6}$')));
    }
    // Код действительно меняется от раза к разу.
    expect(rooms.length, greaterThan(40));
    expect(
      const PbxFeatures(conferencePrefix: '88', conferenceDigits: 4).newConferenceRoom(Random(1)),
      matches(RegExp(r'^88\d{4}$')),
    );
  });

  test('без префикса конференции нет', () {
    expect(PbxFeatures.none.canConference, isFalse);
    expect(const PbxFeatures(conferencePrefix: '').canConference, isFalse);
    expect(_sado.canConference, isTrue);
  });

  testWidgets('АТС не умеет конференцию — кнопки «Объединить» нет', (tester) async {
    await _twoCalls(tester, features: PbxFeatures.none);
    expect(find.byKey(const Key('call.other')), findsOneWidget);
    expect(find.byKey(const Key('call.connect')), findsOneWidget);
    expect(find.byKey(const Key('call.merge')), findsNothing);
  });

  testWidgets('«Объединить»: оба разговора уходят в комнату, на экране — один звонок «Конференция»', (tester) async {
    final engine = await _twoCalls(tester);
    expect(find.text('Объединить'), findsOneWidget);
    await tester.tap(find.byKey(const Key('call.merge')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(engine.conferenceRoom, matches(RegExp(r'^\*3\d{6}$')));
    expect(engine.other.value, isNull);
    expect(engine.call.value?.number, engine.conferenceRoom);
    expect(engine.call.value?.phase, CallPhase.active);
    // Строки удержанного звонка больше нет, а разговор подписан понятным словом, а не кодом.
    expect(find.byKey(const Key('call.other')), findsNothing);
    expect(tester.widget<Text>(find.byKey(const Key('call.title'))).data, 'Конференция');
    expect(find.byKey(const Key('call.hangup')), findsOneWidget);
  });

  testWidgets('пока второй вызов не соединён, «Объединить» неактивна', (tester) async {
    final engine = SpyEngine();
    await pumpApp(tester, saved: demoAccount, engine: (_) => engine);
    containerOf(tester).read(pbxFeaturesProvider.notifier).set(_sado);
    await tester.tap(find.byKey(tabKey(AppTab.dial)));
    await tester.pumpAndSettle();
    await callAndAnswer(tester, '1002');
    // «Сначала поговорить»: второй вызов ещё звонит.
    engine.consult('1005');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.widget<ButtonStyleButton>(find.byKey(const Key('call.merge'))).onPressed, isNull);

    await waitForDemoAnswer(tester);
    expect(tester.widget<ButtonStyleButton>(find.byKey(const Key('call.merge'))).onPressed, isNotNull);
  });

  testWidgets('АТС не объединила — оба звонка остаются, человек видит сообщение', (tester) async {
    final engine = await _twoCalls(tester);
    engine.failConnect = true;
    await tester.tap(find.byKey(const Key('call.merge')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(engine.conferenceRoom, isNull);
    expect(engine.call.value, isNotNull);
    expect(engine.other.value, isNotNull);
    expect(find.text('Не удалось соединить'), findsWidgets);
  });
  // Раскладка трёх кнопок строки удержания на маленьком и обычном экране — в held_strip_test.dart.
}

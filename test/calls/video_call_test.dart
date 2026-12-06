// Видеозвонок: когда видна кнопка, как выглядит экран, что делают кнопки камеры.
// Звонки ведёт имитация: вместо видео она показывает цветную заливку.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sado/core/l10n/strings.dart';
import 'package:sado/core/models/pbx_features.dart';
import 'package:sado/core/theme/sado_icons.dart';
import 'package:sado/core/theme/style_ids.dart';
import 'package:sado/features/contacts/state/directory_client.dart';
import 'package:sado/features/contacts/state/directory_data.dart';
import 'package:sado/sip/models/audio_route.dart';
import 'package:sado/sip/models/call_info.dart';

import '../support/actions.dart';
import '../support/fakes.dart';
import '../support/pump_app.dart';
import '../support/spy_engine.dart';

/// Ответ справочника АТС: видео разрешено нам ([mine]) и сотруднику 1002; сотруднику 1005 — нет.
DirectoryLoaded _directory({bool mine = true}) => DirectoryLoaded(
  jsonEncode({
    'self': '1003',
    'entries': [
      {'number': '1002', 'name': 'Анна Ким', 'department': 'Продажи', 'video': true},
      {'number': '1005', 'name': 'Склад', 'department': '', 'video': false},
    ],
    'features': {'conference': '*3', 'conference_digits': 6, 'record': null, 'video': mine ? 'vp8' : null},
  }),
  '"v1"',
);

/// Запускает приложение с обычной учётной записью (звонки ведёт имитация) и справочником АТС.
Future<SpyEngine> _open(
  WidgetTester tester, {
  bool mine = true,
  Map<String, Object> saved = const {},
  Size size = const Size(390, 844),
  SpyEngine? demo,
}) async {
  final engine = demo ?? SpyEngine();
  await pumpApp(
    tester,
    saved: {...realAccount, ...saved},
    savedPassword: 'secret',
    engine: (_) => engine,
    size: size,
    directory: FakeDirectory(reply: _directory(mine: mine)),
  );
  await tester.pump(const Duration(milliseconds: 100));
  await tester.tap(find.byKey(tabKey(AppTab.dial)));
  await tester.pumpAndSettle();
  return engine;
}

Future<void> _type(WidgetTester tester, String digits) async {
  for (final d in digits.split('')) {
    await tester.tap(find.byKey(Key('key.$d')));
  }
  await tester.pump(const Duration(milliseconds: 200));
}

/// Набирает номер, нажимает «видеозвонок» и ждёт ответа имитации.
Future<void> _videoCall(WidgetTester tester, String digits) async {
  await _type(tester, digits);
  await tester.tap(find.byKey(const Key('dialer.video')));
  await waitForDemoAnswer(tester);
}

Future<void> _tap(WidgetTester tester, String key) async {
  await tester.tap(find.byKey(Key(key)));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  test('признак видео в ответе АТС: только явное «да»', () {
    expect(featuresFrom({'video': 'vp8'}).video, isTrue, reason: 'АТС называет кодек');
    expect(featuresFrom({'video': true}).video, isTrue);
    expect(featuresFrom({'conference': '*3'}).video, isFalse);
    expect(featuresFrom({'video': ''}).video, isFalse);
    expect(featuresFrom({'video': null}).video, isFalse);
    expect(featuresFrom({'video': 1}).video, isFalse);
    expect(featuresFrom(null).video, isFalse);
    expect(const PbxFeatures(video: true), isNot(PbxFeatures.none));
  });

  testWidgets('АТС видео не разрешила — кнопки видеозвонка нет', (tester) async {
    await _open(tester, mine: false);
    await _type(tester, '1002');
    expect(find.byKey(const Key('dialer.video')), findsNothing);
  });

  testWidgets('собеседнику видео не разрешено или его нет в справочнике — кнопки нет', (tester) async {
    await _open(tester);
    await _type(tester, '1005');
    expect(find.byKey(const Key('dialer.video')), findsNothing, reason: 'у 1005 видео выключено');
    await tester.longPress(find.byKey(const Key('dialer.backspace')));
    await tester.pump(const Duration(milliseconds: 200));
    await _type(tester, '100');
    expect(find.byKey(const Key('dialer.video')), findsNothing, reason: 'номер набран не до конца');
    await _type(tester, '2');
    expect(find.byKey(const Key('dialer.video')), findsOneWidget, reason: 'у 1002 видео включено');
    await _type(tester, '9');
    expect(find.byKey(const Key('dialer.video')), findsNothing, reason: 'такого номера в справочнике нет');
  });

  test('справочник: отметка видео у сотрудника читается и сохраняется', () {
    final data = parseDirectory(_directory().body, self: '1003')!;
    expect(data.features.video, isTrue);
    expect({for (final e in data.entries) e.number: e.video}, {'1002': true, '1005': false});
    // Сохранённая копия (её читаем при следующем запуске) даёт то же самое.
    final again = parseDirectory(jsonEncode(data.toJson()), self: '1003')!;
    expect(again.features.video, isTrue);
    expect({for (final e in again.entries) e.number: e.video}, {'1002': true, '1005': false});
  });

  testWidgets('кнопка видеозвонка начинает вызов с видео; после ответа — экран видеозвонка', (tester) async {
    final engine = await _open(tester);
    await _type(tester, '1002');
    await tester.tap(find.byKey(const Key('dialer.video')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(engine.call.value!.video, isTrue);
    expect(engine.call.value!.phase, CallPhase.outgoing);
    expect(find.byKey(const Key('call.video')), findsNothing, reason: 'пока идёт вызов — обычный экран');
    expect(find.byKey(const Key('call.hangup')), findsOneWidget);

    await waitForDemoAnswer(tester);
    expect(find.byKey(const Key('call.video')), findsOneWidget);
    expect(find.byKey(const Key('video.remote')), findsOneWidget);
    expect(find.byKey(const Key('video.local')), findsOneWidget, reason: 'своя камера — окошком');
    expect(find.byKey(const Key('call.video.name')), findsOneWidget);
    expect(engine.call.value!.speaker, isTrue, reason: 'в видеозвонке звук идёт в динамик');
  });

  testWidgets('обычная кнопка вызова по-прежнему звонит без видео', (tester) async {
    final engine = await _open(tester);
    await callAndAnswer(tester, '1002');
    expect(engine.call.value!.video, isFalse);
    expect(find.byKey(const Key('call.video')), findsNothing);
  });

  testWidgets('камера: выключить — окошко пропадает и сменить камеру нельзя; включить — можно', (tester) async {
    final engine = await _open(tester);
    await _videoCall(tester, '1002');
    expect(engine.call.value!.camera, isTrue);

    await _tap(tester, 'call.camera');
    expect(engine.call.value!.camera, isFalse);
    expect(find.byKey(const Key('call.video.self')), findsNothing);
    await tester.tap(find.byKey(const Key('call.cameraSwitch')), warnIfMissed: false);
    await tester.pump();
    expect(engine.cameraSwitches, 0);

    await _tap(tester, 'call.camera');
    expect(engine.call.value!.camera, isTrue);
    expect(find.byKey(const Key('call.video.self')), findsOneWidget);
    await _tap(tester, 'call.cameraSwitch');
    expect(engine.cameraSwitches, 1);
  });

  testWidgets('микрофон, динамик и «Завершить» на экране видеозвонка работают', (tester) async {
    final engine = await _open(tester);
    await _videoCall(tester, '1002');
    // Без гарнитуры «Динамик» выглядит как раньше: значок динамика, и нажатие просто переключает.
    final ic = SadoIcons.of(tester.element(find.byKey(const Key('call.speaker'))));
    expect(find.descendant(of: find.byKey(const Key('call.speaker')), matching: find.byIcon(ic.speaker)), findsOne);
    await _tap(tester, 'call.mute');
    expect(engine.call.value!.muted, isTrue);
    await _tap(tester, 'call.speaker');
    expect(engine.call.value!.speaker, isFalse);
    await _tap(tester, 'call.hangup');
    await tester.pumpAndSettle();
    expect(engine.call.value, isNull);
    expect(find.byKey(const Key('call.video')), findsNothing);
  });

  testWidgets('с гарнитурой «Динамик» в видео — как на обычном экране: спрашивает, куда выводить звук', (tester) async {
    final semantics = tester.ensureSemantics();
    final engine = await _open(tester, demo: SpyEngine(extraRoutes: const [AudioRoute(AudioKind.bluetooth, 'Buds')]));
    await _videoCall(tester, '1002');
    final speaker = find.byKey(const Key('call.speaker'));
    final ic = SadoIcons.of(tester.element(speaker));
    final s = S.of(tester.element(speaker));

    await _tap(tester, 'call.speaker');
    expect(find.byKey(const Key('output.bluetooth')), findsOneWidget, reason: 'открылся выбор устройства');
    expect(engine.call.value!.speaker, isTrue, reason: 'нажатие не переключило динамик молча');

    await _tap(tester, 'output.bluetooth');
    expect(engine.call.value!.route, AudioKind.bluetooth);
    expect(find.byKey(const Key('call.video')), findsOneWidget);
    // Значок — устройство, кнопка подсвечена, озвучка называет устройство, а не «Динамик, включено».
    expect(find.descendant(of: speaker, matching: find.byIcon(ic.bluetooth)), findsOne);
    expect(
      find.semantics.byLabel(s.outputBluetooth).evaluate().single,
      isSemantics(isButton: true, hasToggledState: true, isToggled: true),
    );
    expect(find.semantics.byLabel(s.speaker), findsNothing);
    semantics.dispose();
  });

  testWidgets('входящий видеозвонок: подпись «Видеозвонок», ответ включает камеру и динамик', (tester) async {
    final engine = await _open(tester);
    expect(engine.videoAllowed, isTrue, reason: 'АТС разрешила видео — движок об этом знает');
    engine.simulateIncoming(number: '1002', name: 'Анна Ким', video: true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(engine.call.value!.video, isTrue);
    expect(find.text('Видеозвонок'), findsOneWidget);
    expect(find.text('Входящий звонок'), findsNothing);
    expect(find.byKey(const Key('call.video')), findsNothing, reason: 'до ответа камера не включается');
    expect(engine.call.value!.camera, isFalse);

    engine.accept();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('call.video')), findsOneWidget);
    expect(engine.call.value!.camera, isTrue);
    expect(engine.call.value!.speaker, isTrue);
  });

  testWidgets('АТС видео не разрешила — входящий с видео принимается как обычный звонок', (tester) async {
    final engine = await _open(tester, mine: false);
    expect(engine.videoAllowed, isFalse);
    engine.simulateIncoming(number: '1002', name: 'Анна Ким', video: true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(engine.call.value!.video, isFalse);
    expect(find.text('Входящий звонок'), findsOneWidget);
    engine.accept();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('call.video')), findsNothing);
    expect(engine.call.value!.camera, isFalse, reason: 'камеру без разрешения не включаем');
  });

  testWidgets('второй входящий во время разговора — всегда без видео', (tester) async {
    final engine = await _open(tester);
    await callAndAnswer(tester, '1005');
    engine.simulateIncoming(number: '1002', name: 'Анна Ким', video: true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(engine.other.value!.video, isFalse);
  });

  testWidgets('второй звонок и удержание возвращают обычный экран разговора', (tester) async {
    final engine = await _open(tester);
    await _videoCall(tester, '1002');
    engine.simulateIncoming(number: '1005', name: 'Склад');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('call.video')), findsNothing);
    expect(find.byKey(const Key('call.waiting.accept')), findsOneWidget, reason: 'второй звонок должен быть виден');

    engine.rejectOther();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('call.video')), findsOneWidget);

    engine.setHeld(true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      find.byKey(const Key('call.video')),
      findsNothing,
      reason: 'на удержании видео стоит — нужна кнопка «Удержать»',
    );
    expect(find.byKey(const Key('call.hold')), findsOneWidget);
  });

  testWidgets(
    'с кнопкой видеозвонка набор и экран видеозвонка помещаются на маленьком телефоне на каждом языке и в каждом стиле',
    (tester) async {
      for (final lang in S.languageNames.keys) {
        for (final id in [SadoStyleId.emerald, SadoStyleId.cupertino, SadoStyleId.material]) {
          final where = 'язык $lang, стиль ${id.name}';
          final engine = await _open(tester, saved: {'lang': lang, 'style': id.name}, size: const Size(320, 568));
          tester.view.padding = const FakeViewPadding(top: 24, bottom: 48);
          tester.view.viewPadding = const FakeViewPadding(top: 24, bottom: 48);
          await tester.pumpAndSettle();
          await _type(tester, '1002');
          expect(tester.takeException(), isNull, reason: '$where: набор с кнопкой видеозвонка');
          expect(find.byKey(const Key('dialer.video')), findsOneWidget, reason: where);
          expect(find.byKey(const Key('dialer.call')), findsOneWidget, reason: where);

          await tester.tap(find.byKey(const Key('dialer.video')));
          await waitForDemoAnswer(tester);
          expect(tester.takeException(), isNull, reason: '$where: экран видеозвонка');
          final hangup = tester.getRect(find.byKey(const Key('call.hangup')));
          expect(hangup.bottom, lessThanOrEqualTo(568 - 48), reason: '$where: «Завершить» над полосой навигации');
          expect(hangup.right, lessThanOrEqualTo(320), reason: '$where: кнопки не уходят за край');
          engine.hangUp();
          await tester.pumpAndSettle();
        }
      }
    },
  );
}

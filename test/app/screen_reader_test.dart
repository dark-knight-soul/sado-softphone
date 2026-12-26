// Озвучка экрана (TalkBack, VoiceOver): у кнопок есть названия, у переключателей и вариантов — состояние,
// а на звонок можно ответить и отклонить его без жеста.
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sado/core/l10n/strings.dart';
import 'package:sado/core/models/pbx_features.dart';
import 'package:sado/core/settings/settings_controller.dart';
import 'package:sado/core/theme/style_ids.dart';
import 'package:sado/core/theme/styles.dart';
import 'package:sado/core/widgets/screen_title.dart';
import 'package:sado/core/widgets/section_label.dart';
import 'package:sado/core/widgets/segmented.dart';
import 'package:sado/core/widgets/sheet_title.dart';
import 'package:sado/features/calls/state/call_controller.dart';
import 'package:sado/features/calls/state/pbx_features_controller.dart';
import 'package:sado/features/settings/ui/widgets/app_icon_row.dart';
import 'package:sado/features/settings/ui/widgets/setting_switch.dart';
import 'package:sado/platform/noop_call_keeper.dart';
import 'package:sado/platform/phone_providers.dart';
import 'package:sado/sip/demo_engine.dart';
import 'package:sado/sip/models/audio_route.dart';
import 'package:sado/sip/models/call_info.dart';

import '../support/actions.dart';
import '../support/pump_app.dart';
import '../support/spy_engine.dart';
import '../support/widget_host.dart';

/// «Телефон», который умеет менять значок приложения, — иначе ряда значков в настройках нет.
class _IconPhone extends NoopCallKeeper {
  @override
  Future<String?> appIcon() async => 'emerald';
}

/// Что услышит человек про виджет с ключом [key]. Годится, когда ключ стоит на самом нажимаемом месте
/// (вкладка, значок): поиск идёт от него вверх, до ближайшего описания для озвучки.
SemanticsNode _node(WidgetTester tester, String key) => tester.getSemantics(find.byKey(Key(key)));

/// То же для клавиши набора: ключ стоит на её рамке, а описание для озвучки — внутри, у самого нажимаемого места.
SemanticsNode _keyNode(WidgetTester tester, String key) =>
    tester.getSemantics(find.descendant(of: find.byKey(Key(key)), matching: find.byType(InkWell)));

/// Что услышит человек про единственный на экране элемент с названием [label].
SemanticsNode _named(String label) => find.semantics.byLabel(label).evaluate().single;

/// Названия «экранов» для озвучки, которые сейчас видны: узлы, чья подпись — название экрана (namesRoute).
/// Это название озвучка читает, когда экран появился.
List<String> _screenNames() => [
  for (final node
      in find.semantics.byPredicate((node) => node.getSemanticsData().flagsCollection.namesRoute).evaluate())
    node.label,
];

/// Надписи на языке приложения в тесте (русском).
S _strings(WidgetTester tester) => S.of(tester.element(find.byType(Scaffold).first));

/// Запускает демонстрацию в стиле [style] со способом ответа [answer].
Future<SpyEngine> _start(
  WidgetTester tester, {
  SadoStyleId style = SadoStyleId.emerald,
  AnswerMode answer = AnswerMode.auto,
}) async {
  final engine = SpyEngine();
  await pumpApp(tester, saved: demoAccount, engine: (_) => engine);
  containerOf(tester).read(settingsProvider.notifier)
    ..setStyle(style)
    ..setAnswerMode(answer);
  await tester.pumpAndSettle();
  return engine;
}

/// Набирает номер и ждёт, пока имитация «ответит».
Future<void> _call(WidgetTester tester, String digits) async {
  for (final d in digits.split('')) {
    await tester.tap(find.byKey(Key('key.$d')));
  }
  await tester.tap(find.byKey(const Key('dialer.call')));
  await tester.pump(untilDemoAnswers);
  // Экран разговора проявляется плавно; пока он прозрачный, озвучка его не «видит».
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

/// Показывает входящий звонок. Ждать «полной остановки» анимаций нельзя: ручка ответа качается постоянно.
Future<void> _ring(WidgetTester tester, DemoEngine engine) async {
  engine.simulateIncoming(number: '1002', name: 'Азиз Каримов');
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

Future<void> _press(WidgetTester tester, String key) async {
  await tester.tap(find.byKey(Key(key)));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  testWidgets('кнопки разговора — кнопки с названием; микрофон называет своё состояние, динамик — «вкл/выкл»', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _start(tester);
    await _call(tester, '1002');
    final s = _strings(tester);

    // Подпись под кнопкой микрофона в части языков — «Микрофон», в части — «Mute», поэтому «вкл/выкл» было бы
    // двусмысленным: озвучке говорим прямо, что с микрофоном сейчас.
    expect(_named(s.micOn), isSemantics(isButton: true, hasTapAction: true));
    await _press(tester, 'call.mute');
    expect(_named(s.micMuted), isSemantics(isButton: true));

    expect(_named(s.speaker), isSemantics(isButton: true, hasToggledState: true, isToggled: false, hasTapAction: true));
    await _press(tester, 'call.speaker');
    expect(_named(s.speaker), isSemantics(isToggled: true));

    expect(_named(s.hold), isSemantics(isButton: true, isToggled: false));
    // Обычная кнопка — без «вкл/выкл».
    expect(
      _named(s.keypad),
      isSemantics(isButton: true, hasToggledState: false, hasEnabledState: true, isEnabled: true),
    );
    expect(_named(s.hangUp), isSemantics(isButton: true, hasTapAction: true));

    // Нажатие «голосом» делает то же, что и пальцем.
    tester.semantics.tap(find.semantics.byLabel(s.hold));
    await tester.pump();
    expect(containerOf(tester).read(callProvider)!.held, isTrue);
    semantics.dispose();
  });

  testWidgets('пока идёт вызов, недоступные кнопки разговора так и называются — выключенными', (tester) async {
    final semantics = tester.ensureSemantics();
    await _start(tester);
    for (final d in '1002'.split('')) {
      await tester.tap(find.byKey(Key('key.$d')));
    }
    await tester.tap(find.byKey(const Key('dialer.call')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(containerOf(tester).read(callProvider)!.phase, CallPhase.outgoing);
    expect(
      _named(_strings(tester).keypad),
      isSemantics(isButton: true, hasEnabledState: true, isEnabled: false, hasTapAction: false),
    );
    semantics.dispose();
  });

  testWidgets('клавиши тонового набора: у кнопки «скрыть клавиши» есть название', (tester) async {
    final semantics = tester.ensureSemantics();
    await _start(tester);
    await _call(tester, '1002');
    await _press(tester, 'call.keypad');
    expect(find.bySemanticsLabel(_strings(tester).hideKeypad), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('видеозвонок: кнопки названы, микрофон и камера называют состояние, динамик — «вкл/выкл»', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final engine = await _start(tester);
    engine.videoAllowed = true;
    engine.simulateIncoming(number: '1002', video: true);
    engine.accept();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const Key('call.video')), findsOneWidget);
    final s = _strings(tester);
    // Экран видео — тоже свой «экран» для озвучки: «Видеозвонок: имя».
    expect(_screenNames(), [s.videoCallWith(tester.widget<Text>(find.byKey(const Key('call.video.name'))).data!)]);
    expect(_named(s.micOn), isSemantics(isButton: true, hasTapAction: true));
    expect(_named(s.speaker), isSemantics(isButton: true, isToggled: true));
    expect(_named(s.hangUp), isSemantics(isButton: true));
    // Камера — как микрофон: название говорит, что с ней сейчас («Камера включена»), а не что сделает кнопка.
    expect(_named(s.cameraOn), isSemantics(isButton: true, hasTapAction: true));
    expect(s.cameraOn, 'Камера включена');
    tester.semantics.tap(find.semantics.byLabel(s.cameraOn));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(_named(s.cameraOff), isSemantics(isButton: true, hasTapAction: true));
    expect(find.semantics.byLabel(s.cameraOn), findsNothing);
    semantics.dispose();
  });

  testWidgets('входящий, свайп вверх-вниз: «Принять» — нажатием, «Отклонить» — отдельным действием', (tester) async {
    final semantics = tester.ensureSemantics();
    final engine = await _start(tester, answer: AnswerMode.swipe);
    await _ring(tester, engine);
    final s = _strings(tester);
    final handle = find.semantics.byLabel(s.accept);
    expect(
      handle.evaluate().single,
      isSemantics(isButton: true, hasTapAction: true, customActions: [CustomSemanticsAction(label: s.decline)]),
    );

    tester.semantics.customAction(handle, CustomSemanticsAction(label: s.decline));
    await tester.pump();
    expect(engine.call.value, isNull, reason: 'звонок отклонён без жеста');

    await tester.pump(const Duration(seconds: 1));
    await _ring(tester, engine);
    tester.semantics.tap(find.semantics.byLabel(s.accept));
    await tester.pump();
    expect(engine.call.value!.phase, CallPhase.active, reason: 'на звонок ответили без жеста');
    semantics.dispose();
  });

  testWidgets('входящий, «пилюля»: «Ответить» — нажатием, «Отклонить» — отдельным действием', (tester) async {
    final semantics = tester.ensureSemantics();
    final engine = await _start(tester, style: SadoStyleId.material);
    await _ring(tester, engine);
    expect(find.byKey(const Key('answer.pill')), findsOneWidget);
    final s = _strings(tester);
    final handle = find.semantics.byLabel(s.answerVerb);
    expect(
      handle.evaluate().single,
      isSemantics(isButton: true, hasTapAction: true, customActions: [CustomSemanticsAction(label: s.decline)]),
    );
    tester.semantics.customAction(handle, CustomSemanticsAction(label: s.decline));
    await tester.pump();
    expect(engine.call.value, isNull);
    semantics.dispose();
  });

  testWidgets('входящий в «Купертино»: маленькие кнопки над ползунком — кнопки с названием', (tester) async {
    final semantics = tester.ensureSemantics();
    final engine = await _start(tester, style: SadoStyleId.cupertino);
    await _ring(tester, engine);
    final s = _strings(tester);
    expect(_named(s.silent), isSemantics(isButton: true, hasTapAction: true));
    expect(_named(s.decline), isSemantics(isButton: true, hasTapAction: true));
    tester.semantics.tap(find.semantics.byLabel(s.decline));
    await tester.pump();
    expect(engine.call.value, isNull);
    semantics.dispose();
  });

  testWidgets('пока идёт звонок, озвучка не «видит» под его экраном клавиши набора и вкладки', (tester) async {
    final semantics = tester.ensureSemantics();
    final engine = await _start(tester);
    final s = _strings(tester);
    expect(find.semantics.byLabel(s.tabContacts), findsOne);
    expect(find.semantics.byLabel('5'), findsOne);

    await _ring(tester, engine);
    expect(find.semantics.byLabel(s.tabContacts), findsNothing);
    expect(find.semantics.byLabel('5'), findsNothing);
    expect(find.semantics.byLabel(s.accept), findsOne);

    engine.hangUp();
    await tester.pumpAndSettle();
    expect(find.semantics.byLabel(s.tabContacts), findsOne);
    expect(find.semantics.byLabel('5'), findsOne);
    semantics.dispose();
  });

  testWidgets('экран звонка — отдельный «экран» с названием: «Входящий звонок: имя», потом имя собеседника', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final engine = await _start(tester);
    final s = _strings(tester);
    expect(s.incomingFrom('Азиз Каримов'), 'Входящий звонок: Азиз Каримов');

    // Зазвонил входящий — озвучка видит новый «экран» и читает его название.
    await _ring(tester, engine);
    expect(_screenNames(), [s.incomingFrom('Азиз Каримов')]);
    final incoming = find.semantics
        .byPredicate((node) => node.getSemanticsData().flagsCollection.namesRoute)
        .evaluate()
        .single;
    expect(incoming, isSemantics(scopesRoute: true, namesRoute: true));
    // Кнопки внутри — отдельные элементы, а не часть названия экрана.
    expect(_named(s.accept), isSemantics(isButton: true, hasTapAction: true));

    // Ответили — гаснущий экран входящего своё название сразу перестаёт отдавать, а экран разговора, проявившись,
    // называет собеседника.
    engine.accept();
    await tester.pump();
    expect(_screenNames(), isNot(contains(s.incomingFrom('Азиз Каримов'))));
    await tester.pump(const Duration(milliseconds: 400));
    expect(_screenNames(), ['Азиз Каримов']);

    // Звонок закончился — «экрана» звонка нет.
    engine.hangUp();
    await tester.pumpAndSettle();
    expect(_screenNames(), isNot(contains('Азиз Каримов')));
    semantics.dispose();
  });

  testWidgets('входящий с видео: название экрана — «Входящий видеозвонок: имя», после ответа — «Видеозвонок: имя»', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final engine = await _start(tester);
    final s = _strings(tester);
    // «Видео» в названии — при ответе включится своя камера, человек должен знать это заранее.
    expect(s.incomingFrom('Азиз Каримов', video: true), 'Входящий видеозвонок: Азиз Каримов');
    engine
      ..videoAllowed = true
      ..simulateIncoming(number: '1002', name: 'Азиз Каримов', video: true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(_screenNames(), [s.incomingFrom('Азиз Каримов', video: true)]);

    // Ответили — экран разговора с видео называется иначе: по смене названия слышно, что разговор начался.
    engine.accept();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const Key('call.video')), findsOne);
    expect(_screenNames(), [s.videoCallWith('Азиз Каримов')]);
    expect(s.videoCallWith('Азиз Каримов'), isNot(s.incomingFrom('Азиз Каримов', video: true)));
    engine.hangUp();
    await tester.pumpAndSettle();
    semantics.dispose();
  });

  testWidgets('исходящий: название экрана — «Вызов: имя», после ответа экран называет собеседника', (tester) async {
    final semantics = tester.ensureSemantics();
    await _start(tester);
    final s = _strings(tester);
    expect(s.outgoingTo('Азиз Каримов'), 'Вызов: Азиз Каримов');
    for (final d in '1002'.split('')) {
      await tester.tap(find.byKey(Key('key.$d')));
    }
    await tester.tap(find.byKey(const Key('dialer.call')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(_screenNames(), [s.outgoingTo('Азиз Каримов')]);
    await tester.pump(untilDemoAnswers);
    expect(_screenNames(), ['Азиз Каримов']);
    semantics.dispose();
  });

  testWidgets('строка под именем — «живая область»: ответ озвучка скажет сама, а тиканье таймера — нет', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _start(tester);
    final s = _strings(tester);
    for (final d in '1002'.split('')) {
      await tester.tap(find.byKey(Key('key.$d')));
    }
    await tester.tap(find.byKey(const Key('dialer.call')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    SemanticsNode status() => tester.getSemantics(find.byKey(const Key('call.status')));
    expect(status(), isSemantics(label: s.calling, value: '', isLiveRegion: true));
    final node = status().id;

    // Собеседник ответил: экран тот же (его название заново не читается), а у строки сменилась подпись — мосты
    // Android и iOS объявляют живую область по смене подписи. Узел тот же: новый узел с живой областью мосты
    // объявили бы ещё раз, и при перестройке экрана фаза звучала бы лишний раз.
    await tester.pump(untilDemoAnswers);
    expect(status(), isSemantics(label: s.inCall, isLiveRegion: true));
    expect(status().id, node);
    expect(status().value, matches(RegExp(r'^\d\d:\d\d$')));

    // Таймер тикает в значении (value), подпись та же — каждую секунду озвучка его не читает.
    final before = status().value;
    await tester.pump(const Duration(seconds: 1));
    expect(status(), isSemantics(label: s.inCall, isLiveRegion: true));
    expect(status().value, isNot(before));
    expect(status().id, node);

    // Удержание — другая фаза: подпись меняется, время не называется (на экране его нет).
    await _press(tester, 'call.hold');
    expect(status(), isSemantics(label: s.onHold, value: '', isLiveRegion: true));
    expect(status().id, node);
    await _press(tester, 'call.hold');
    expect(status(), isSemantics(label: s.inCall, isLiveRegion: true));
    expect(status().id, node);
    containerOf(tester).read(callProvider.notifier).hangUp();
    await tester.pumpAndSettle();
    semantics.dispose();
  });

  testWidgets('исходящий с видео: экран — «Видеовызов: имя», после ответа экран видео — «Видеозвонок: имя»', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _start(tester);
    final s = _strings(tester);
    expect(s.outgoingTo('Азиз Каримов', video: true), 'Видеовызов: Азиз Каримов');
    containerOf(tester).read(callProvider.notifier).dial('1002', name: 'Азиз Каримов', video: true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(_screenNames(), [s.outgoingTo('Азиз Каримов', video: true)]);

    // Собеседник ответил — открылся экран видео. Строки под именем там нет, поэтому о начале разговора говорит
    // само название нового экрана: «Видеозвонок: имя», а не одно имя.
    expect(s.videoCallWith('Азиз Каримов'), 'Видеозвонок: Азиз Каримов');
    await tester.pump(untilDemoAnswers);
    expect(find.byKey(const Key('call.video')), findsOne);
    expect(_screenNames(), [s.videoCallWith('Азиз Каримов')]);
    containerOf(tester).read(callProvider.notifier).hangUp();
    await tester.pumpAndSettle();
    semantics.dispose();
  });

  testWidgets(
    'строка «На удержании» — «живая область»: кто на удержании, озвучка говорит сама, и после «Переключить»',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final engine = await _start(tester);
      await startTwoCalls(tester, engine);
      final s = _strings(tester);
      final strip = find.byKey(const Key('call.other.title'));
      // Ответили на второй — первый ушёл на удержание, строка появилась и называет его сама.
      expect(tester.getSemantics(strip), isSemantics(label: '${s.onHold}: Азиз Каримов', isLiveRegion: true));
      // Своя ячейка: кнопки строки — отдельные элементы, в название строки они не попадают.
      expect(_named(s.swapCalls), isSemantics(isButton: true, isLiveRegion: false));

      await _press(tester, 'call.swap');
      expect(tester.getSemantics(strip), isSemantics(label: '${s.onHold}: Шерзод Рахимов', isLiveRegion: true));
      engine.hangUp();
      engine.hangUp();
      await tester.pumpAndSettle();
      semantics.dispose();
    },
  );

  // Клавиши донабора открыли и закрыли — строка под именем и строка «На удержании» остаются теми же узлами.
  // Новый узел с живой областью оба моста объявили бы заново: «Идёт разговор», «На удержании: Азиз Каримов».
  for (final style in SadoStyleId.values) {
    testWidgets('стиль «${style.name}»: клавиши донабора не пересоздают живые области под именем', (tester) async {
      final semantics = tester.ensureSemantics();
      final engine = await _start(tester, style: style);
      await startTwoCalls(tester, engine);
      int id(String key) => tester.getSemantics(find.byKey(Key(key))).id;
      final status = id('call.status');
      final strip = id('call.other.title');

      await _press(tester, 'call.keypad');
      expect(find.byKey(const Key('call.keypadClose')), findsOne);
      expect(id('call.status'), status);
      expect(id('call.other.title'), strip);

      await _press(tester, 'call.keypadClose');
      expect(find.byKey(const Key('call.keypadClose')), findsNothing);
      expect(id('call.status'), status);
      expect(id('call.other.title'), strip);
      engine.hangUp();
      engine.hangUp();
      await tester.pumpAndSettle();
      semantics.dispose();
    });
  }

  testWidgets('карточка второго звонка: озвучка читает её сама, «Отклонить» и «Ответить» — кнопки с названием', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final engine = await _start(tester);
    await _call(tester, '1002');
    engine.simulateIncoming(number: '1005', name: 'Склад');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final s = _strings(tester);
    expect(s.secondCallFrom('Склад'), 'Второй звонок: Склад');
    // Номер есть в контактах — имя оттуда, а не присланное звонящим.

    // Мелодии у второго звонка нет — карточка сама просит озвучку прочитать её, как только появилась.
    expect(
      tester.getSemantics(find.byKey(const Key('call.waiting'))),
      isSemantics(label: s.secondCallFrom('Шерзод Рахимов'), isLiveRegion: true),
    );
    // Слова с карточки отдельно не повторяются.
    expect(find.semantics.byLabel(s.secondCall), findsNothing);
    expect(find.semantics.byLabel('Склад'), findsNothing);
    // Кнопки названы один раз: подсказка при долгом нажатии название не дублирует.
    expect(_named(s.decline), isSemantics(isButton: true, hasTapAction: true));
    expect(_named(s.answerVerb), isSemantics(isButton: true, hasTapAction: true));

    tester.semantics.tap(find.semantics.byLabel(s.answerVerb));
    await tester.pump();
    expect(engine.call.value?.number, '1005', reason: 'ответили на второй без жеста');
    semantics.dispose();
  });

  testWidgets('клавиши набора и широкая кнопка «Позвонить» — кнопки', (tester) async {
    final semantics = tester.ensureSemantics();
    await _start(tester, style: SadoStyleId.material);
    final s = _strings(tester);
    expect(_named(s.call), isSemantics(isButton: true, hasTapAction: true));
    expect(_named('1'), isSemantics(isButton: true, hasTapAction: true));
    expect(_named('*'), isSemantics(isButton: true, hasTapAction: true));
    semantics.dispose();
  });

  testWidgets('нижнее меню: вкладки — кнопки, открытая названа выбранной', (tester) async {
    final semantics = tester.ensureSemantics();
    await _start(tester);
    for (final tab in AppTab.values) {
      expect(
        _node(tester, 'tab.${tab.index}'),
        isSemantics(
          isButton: true,
          hasSelectedState: true,
          isSelected: tab == AppTab.dial,
          isInMutuallyExclusiveGroup: true,
          hasTapAction: true,
        ),
        reason: '$tab',
      );
    }
    await tester.tap(find.byKey(tabKey(AppTab.contacts)));
    await tester.pumpAndSettle();
    expect(_node(tester, 'tab.${AppTab.contacts.index}'), isSemantics(isSelected: true));
    expect(_node(tester, 'tab.${AppTab.dial.index}'), isSemantics(isSelected: false));
    semantics.dispose();
  });

  testWidgets('«Материал»: фильтры истории «Все» и «Пропущенные» — кнопки, выбранный назван выбранным', (tester) async {
    final semantics = tester.ensureSemantics();
    await _start(tester, style: SadoStyleId.material);
    // В «Материале» приложение открывается на клавиатуре; фильтры — на главной вкладке.
    await tester.tap(find.byKey(tabKey(AppTab.history)));
    await tester.pumpAndSettle();
    expect(_node(tester, 'home.all'), isSemantics(isButton: true, isSelected: true, isInMutuallyExclusiveGroup: true));
    expect(_node(tester, 'home.missed'), isSemantics(isButton: true, isSelected: false));
    await tester.tap(find.byKey(const Key('home.missed')));
    await tester.pumpAndSettle();
    expect(_node(tester, 'home.missed'), isSemantics(isSelected: true));
    expect(_node(tester, 'home.all'), isSemantics(isSelected: false));
    semantics.dispose();
  });

  testWidgets('переключатель из двух вариантов: оба — кнопки, выбранный назван выбранным', (tester) async {
    final semantics = tester.ensureSemantics();
    var value = 'a';
    await pumpWidgetIn(
      tester,
      // В столбце, как в приложении (настройки, история): по высоте переключатель занимает сколько ему нужно,
      // а не весь экран.
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          StatefulBuilder(
            builder: (context, setState) => Segmented<String>(
              options: const {'a': 'Первый', 'b': 'Второй'},
              selected: value,
              onChanged: (v) => setState(() => value = v),
            ),
          ),
        ],
      ),
    );
    Matcher option({required bool selected}) => isSemantics(
      isButton: true,
      hasSelectedState: true,
      isSelected: selected,
      isInMutuallyExclusiveGroup: true,
      hasTapAction: true,
    );
    expect(_named('Первый'), option(selected: true));
    expect(_named('Второй'), option(selected: false));
    // Вариант для озвучки — во всю высоту нажимаемой области (48 точек), хотя плашка на вид ниже.
    expect(_named('Первый').rect.height, greaterThanOrEqualTo(48));

    tester.semantics.tap(find.semantics.byLabel('Второй'));
    await tester.pumpAndSettle();
    expect(value, 'b');
    expect(_named('Второй'), option(selected: true));
    expect(_named('Первый'), option(selected: false));

    // Пальцем — тоже, в том числе в прозрачное поле над плашкой: нажатие достаётся варианту под пальцем.
    final first = tester.getRect(find.text('Первый'));
    final look = tester.getRect(find.byType(Segmented<String>));
    expect(look.height, 48);
    expect(look.top, lessThan(tester.getRect(find.text('Первый')).top - 10), reason: 'над плашкой есть поле');
    await tester.tapAt(Offset(first.center.dx, look.top + 1));
    await tester.pumpAndSettle();
    expect(value, 'a');
    semantics.dispose();
  });

  testWidgets('переключатель настройки подписан своими словами «Включено» и «Выключено»', (tester) async {
    await pumpWidgetIn(tester, SettingSwitch(value: false, onChanged: (_) {}));
    final s = _strings(tester);
    expect(find.text(s.switchOn), findsOneWidget);
    expect(find.text(s.switchOff), findsOneWidget);
  });

  testWidgets('переключатель с названием: озвучка читает «Название: вариант», на экране — только вариант', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    var value = false;
    await pumpWidgetIn(
      tester,
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          StatefulBuilder(
            builder: (context, setState) =>
                SettingSwitch(title: 'Не беспокоить', value: value, onChanged: (v) => setState(() => value = v)),
          ),
        ],
      ),
    );
    final s = _strings(tester);
    expect(find.text(s.switchOff), findsOneWidget, reason: 'на экране название не повторяется');
    expect(find.text('Не беспокоить'), findsNothing);
    expect(
      _named('Не беспокоить: ${s.switchOff}'),
      isSemantics(isButton: true, isSelected: true, isInMutuallyExclusiveGroup: true, hasTapAction: true),
    );
    expect(_named('Не беспокоить: ${s.switchOn}'), isSemantics(isButton: true, isSelected: false));
    expect(find.semantics.byLabel(s.switchOff), findsNothing, reason: '«Выключено» без названия не звучит');

    tester.semantics.tap(find.semantics.byLabel('Не беспокоить: ${s.switchOn}'));
    await tester.pumpAndSettle();
    expect(value, isTrue);
    expect(_named('Не беспокоить: ${s.switchOn}'), isSemantics(isSelected: true));
    semantics.dispose();
  });

  testWidgets('в настройках переключатели названы своими настройками', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpApp(tester, saved: realAccount, savedPassword: 'secret');
    await tester.tap(find.byKey(tabKey(AppTab.more)));
    await tester.pumpAndSettle();
    final s = _strings(tester);
    final dnd = find.byKey(const Key('settings.dnd'));
    await revealSetting(tester, dnd);
    expect(_named('${s.dnd}: ${s.switchOff}'), isSemantics(isButton: true, isSelected: true));
    expect(_named('${s.dnd}: ${s.switchOn}'), isSemantics(isButton: true, isSelected: false));
    final background = find.byKey(const Key('settings.background'));
    await revealSetting(tester, background);
    expect(_named('${s.background}: ${s.backgroundOn}'), isSemantics(isButton: true));
    expect(_named('${s.background}: ${s.backgroundOff}'), isSemantics(isButton: true));
    semantics.dispose();
  });

  testWidgets('значки приложения: кнопки с названием, выбранный назван выбранным', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [callKeeperProvider.overrideWithValue(_IconPhone())],
        child: MaterialApp(
          theme: buildTheme(styleSpecOf(SadoStyleId.emerald), Brightness.light),
          locale: const Locale('ru'),
          supportedLocales: S.supportedLocales,
          localizationsDelegates: const [S.delegate, ...GlobalMaterialLocalizations.delegates],
          home: const Scaffold(body: Center(child: AppIconRow())),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final s = _strings(tester);
    Matcher icon({required bool selected}) => isSemantics(
      isButton: true,
      hasSelectedState: true,
      isSelected: selected,
      isInMutuallyExclusiveGroup: true,
      hasTapAction: true,
    );
    expect(_named(s.styleName(SadoStyleId.emerald)), icon(selected: true));
    expect(_named(s.styleName(SadoStyleId.night)), icon(selected: false));

    // Выбрали другой значок — выбранным назван он.
    tester.semantics.tap(find.semantics.byLabel(s.styleName(SadoStyleId.night)));
    await tester.pumpAndSettle();
    expect(_named(s.styleName(SadoStyleId.night)), icon(selected: true));
    expect(_named(s.styleName(SadoStyleId.emerald)), icon(selected: false));
    semantics.dispose();
  });

  testWidgets('значок без подписи назван: «стереть» в наборе', (tester) async {
    final semantics = tester.ensureSemantics();
    await _start(tester);
    final s = _strings(tester);
    await _press(tester, 'key.1');
    expect(_named(s.backspace), isSemantics(isButton: true));
    semantics.dispose();
  });

  testWidgets('долгое нажатие подсказано озвучке: «Стереть» — стереть всё, «0» — поставить «+»', (tester) async {
    final semantics = tester.ensureSemantics();
    await _start(tester);
    final s = _strings(tester);
    await _press(tester, 'key.1');
    expect(_named(s.backspace), isSemantics(isButton: true, hasLongPressAction: true, onLongPressHint: s.eraseAll));
    expect(
      _keyNode(tester, 'key.0'),
      isSemantics(isButton: true, hasLongPressAction: true, onLongPressHint: s.typePlus),
    );
    // У остальных клавиш долгого нажатия нет — и подсказки тоже.
    expect(_keyNode(tester, 'key.5').hintOverrides?.onLongPressHint, isNull);
    semantics.dispose();
  });

  testWidgets('строка своего контакта — одна остановка: «позвонить» нажатием, «изменить» и «удалить» действиями', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _start(tester);
    final s = _strings(tester);
    await tester.tap(find.byKey(tabKey(AppTab.contacts)));
    await tester.pumpAndSettle();

    // Кнопка «позвонить» справа делает то же, что нажатие на строку, — отдельной безымянной остановки нет.
    expect(find.semantics.byLabel(s.call), findsNothing);
    // Сначала имя: инициалы с аватара («АК») не зачитываются.
    final aziz = find.semantics.byLabel(RegExp('^Азиз Каримов'));
    expect(aziz, findsOne);
    expect(
      aziz.evaluate().single,
      isSemantics(
        hasTapAction: true,
        hasLongPressAction: true,
        onTapHint: s.call,
        customActions: [
          CustomSemanticsAction(label: s.editContact),
          CustomSemanticsAction(label: s.delete),
        ],
      ),
    );

    // «Изменить» — сразу окно контакта, без меню.
    tester.semantics.customAction(aziz, CustomSemanticsAction(label: s.editContact));
    await tester.pumpAndSettle();
    expect(tester.widget<TextFormField>(find.byKey(const Key('contact.name'))).controller!.text, 'Азиз Каримов');
    await tester.tapAt(const Offset(10, 10)); // закрываем окно, ничего не меняя
    await tester.pumpAndSettle();

    // «Удалить» — с тем же «Вернуть», что и через меню.
    tester.semantics.customAction(aziz, CustomSemanticsAction(label: s.delete));
    await tester.pumpAndSettle();
    expect(find.text('Азиз Каримов'), findsNothing);
    tester.semantics.tap(find.semantics.byLabel(s.undo));
    await tester.pumpAndSettle();
    expect(find.text('Азиз Каримов'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('перевод звонка: у «стереть» есть название', (tester) async {
    final semantics = tester.ensureSemantics();
    await _start(tester);
    await _call(tester, '1002');
    await _press(tester, 'call.transfer');
    await tester.pumpAndSettle();
    await _press(tester, 'transfer.key.1');
    final s = _strings(tester);
    expect(_named(s.backspace), isSemantics(isButton: true, hasTapAction: true, onLongPressHint: s.eraseAll));
    expect(_keyNode(tester, 'transfer.key.0'), isSemantics(onLongPressHint: s.typePlus));
    semantics.dispose();
  });

  testWidgets('вход: «глаз» у пароля говорит, что он сделает', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpApp(tester, saved: const {'lang': 'ru'});
    final s = _strings(tester);
    expect(find.bySemanticsLabel(s.showPassword), findsOneWidget);
    expect(find.bySemanticsLabel(s.hidePassword), findsNothing);
    await tester.tap(find.bySemanticsLabel(s.showPassword));
    await tester.pump();
    expect(find.bySemanticsLabel(s.hidePassword), findsOneWidget);
    expect(find.bySemanticsLabel(s.showPassword), findsNothing);
    semantics.dispose();
  });

  testWidgets('входящий, ползунок: кружок — одна кнопка «Принять», без повтора жестом', (tester) async {
    final semantics = tester.ensureSemantics();
    final engine = await _start(tester, answer: AnswerMode.slider);
    await _ring(tester, engine);
    final s = _strings(tester);
    // Жест ползунка озвучке не отдаём: иначе у кружка, кроме нажатия, были бы ещё «прокрутки» влево-вправо.
    expect(
      _named(s.accept),
      isSemantics(isButton: true, hasTapAction: true, hasScrollLeftAction: false, hasScrollRightAction: false),
    );
    expect(_named(s.decline), isSemantics(isButton: true, hasTapAction: true));
    tester.semantics.tap(find.semantics.byLabel(s.accept));
    await tester.pump();
    expect(engine.call.value!.phase, CallPhase.active);
    semantics.dispose();
  });

  testWidgets('карточки стиля: кнопки с названием, выбранная названа выбранной', (tester) async {
    final semantics = tester.ensureSemantics();
    await _start(tester);
    await tester.tap(find.byKey(tabKey(AppTab.more)));
    await tester.pumpAndSettle();
    final s = _strings(tester);
    final chosen = sadoStyles.first.id;
    final another = sadoStyles[1].id;
    expect(chosen, SadoStyleId.emerald);
    Matcher card(SadoStyleId id, {required bool selected}) => isSemantics(
      label: s.styleName(id),
      isButton: true,
      hasSelectedState: true,
      isSelected: selected,
      isInMutuallyExclusiveGroup: true,
      hasTapAction: true,
    );
    expect(_node(tester, 'style.${chosen.name}'), card(chosen, selected: true));
    expect(_node(tester, 'style.${another.name}'), card(another, selected: false));

    // Выбрали другой стиль «голосом» — выбранной названа его карточка.
    tester.semantics.tap(find.semantics.byLabel(s.styleName(another)));
    await tester.pumpAndSettle();
    expect(containerOf(tester).read(settingsProvider).styleId, another);
    expect(_node(tester, 'style.${another.name}'), card(another, selected: true));
    expect(_node(tester, 'style.${chosen.name}'), card(chosen, selected: false));
    semantics.dispose();
  });

  testWidgets('выбор из списка в настройках: варианты — кнопки, текущий назван выбранным', (tester) async {
    final semantics = tester.ensureSemantics();
    await _start(tester, answer: AnswerMode.buttons);
    await tester.tap(find.byKey(tabKey(AppTab.more)));
    await tester.pumpAndSettle();
    final row = find.byKey(const Key('settings.answer'));
    await revealSetting(tester, row);
    await tester.tap(row);
    await tester.pumpAndSettle();
    final s = _strings(tester);
    Matcher option({required bool selected}) => isSemantics(
      isButton: true,
      hasSelectedState: true,
      isSelected: selected,
      isInMutuallyExclusiveGroup: true,
      hasTapAction: true,
    );
    expect(_named(s.answerButtons), option(selected: true));
    expect(_named(s.answerSwipe), option(selected: false));
    expect(_named(s.answerAuto), option(selected: false));

    tester.semantics.tap(find.semantics.byLabel(s.answerSwipe));
    await tester.pumpAndSettle();
    expect(containerOf(tester).read(settingsProvider).answerMode, AnswerMode.swipe);
    semantics.dispose();
  });

  testWidgets('лист «Куда выводить звук»: устройства — кнопки, текущее названо выбранным', (tester) async {
    final semantics = tester.ensureSemantics();
    final engine = SpyEngine(extraRoutes: const [AudioRoute(AudioKind.bluetooth, 'Buds')]);
    await pumpApp(tester, saved: demoAccount, engine: (_) => engine);
    await _call(tester, '5');
    await _press(tester, 'call.speaker');
    await tester.pumpAndSettle();
    final s = _strings(tester);
    Matcher output({required bool selected}) => isSemantics(
      isButton: true,
      hasSelectedState: true,
      isSelected: selected,
      isInMutuallyExclusiveGroup: true,
      hasTapAction: true,
    );
    expect(_named(s.outputEarpiece), output(selected: true));
    expect(_named('${s.outputBluetooth} · Buds'), output(selected: false));

    tester.semantics.tap(find.semantics.byLabel('${s.outputBluetooth} · Buds'));
    await tester.pumpAndSettle();
    expect(containerOf(tester).read(callProvider)!.route, AudioKind.bluetooth);
    // Подпись под кнопкой по-прежнему «Динамик», а озвучка называет само устройство — иначе с наушниками
    // она говорила бы «Динамик, включено».
    expect(_named(s.outputBluetooth), isSemantics(isButton: true, hasToggledState: true, isToggled: true));
    expect(find.semantics.byLabel(s.speaker), findsNothing);
    semantics.dispose();
  });

  // Мягкий перенос (U+00AD) нужен только для рисования подписей под кнопками разговора. В то, что слышит
  // человек, он попадать не должен — ни с кнопок, ни из окон, где те же слова стоят без кнопок.
  testWidgets('мягкий перенос не попадает в озвучку: разговор, окно звука, перевод и видео (de, it, ru)', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final shy = String.fromCharCode(0xAD);
    List<String> withShy() => [
      for (final node in find.semantics.byPredicate((node) {
        final d = node.getSemanticsData();
        return [d.label, d.value, d.hint, d.tooltip].any((text) => text.contains(shy));
      }).evaluate())
        node.label,
    ];
    Future<void> close() async {
      Navigator.of(tester.element(find.byType(BottomSheet))).pop();
      await tester.pumpAndSettle();
    }

    for (final lang in ['de', 'it', 'ru']) {
      final s = S.byCode(lang);
      // В этих языках у части подписей под кнопками правда есть перенос — проверка не впустую.
      expect([s.mic, s.keypad, s.speaker, s.transfer].map(s.buttonLabel).where((t) => t.contains(shy)), isNotEmpty);
      final engine = SpyEngine(extraRoutes: const [AudioRoute(AudioKind.bluetooth, 'Buds')]);
      await pumpApp(tester, saved: {...demoAccount, 'lang': lang}, engine: (_) => engine);
      containerOf(tester).read(callProvider.notifier).dial('1002');
      await tester.pump(untilDemoAnswers);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(withShy(), isEmpty, reason: '$lang: разговор');
      // А под самой кнопкой «Динамик» на немецком и итальянском перенос остался.
      final speakerText = find.descendant(of: find.byKey(const Key('call.speaker')), matching: find.byType(Text));
      expect(tester.widget<Text>(speakerText).data, s.buttonLabel(s.speaker));

      await _press(tester, 'call.speaker');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('output.speaker')), findsOne);
      expect(withShy(), isEmpty, reason: '$lang: окно звука');
      await close();

      await _press(tester, 'call.transfer');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('transfer.submit')), findsOne);
      expect(withShy(), isEmpty, reason: '$lang: окно перевода');
      await close();
      engine.hangUp();
      await tester.pumpAndSettle();

      engine
        ..videoAllowed = true
        ..simulateIncoming(number: '1002', video: true)
        ..accept();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('call.video')), findsOne);
      expect(withShy(), isEmpty, reason: '$lang: видеозвонок');
      engine.hangUp();
      await tester.pumpAndSettle();
    }
    semantics.dispose();
  });

  for (final style in const [SadoStyleId.emerald, SadoStyleId.cupertino, SadoStyleId.material]) {
    testWidgets('разговор в стиле «${style.name}»: «Завершить» озвучка читает один раз', (tester) async {
      final semantics = tester.ensureSemantics();
      await _start(tester, style: style);
      await _call(tester, '1002');
      final s = _strings(tester);
      expect(find.semantics.byLabel(s.hangUp), findsOne);
      expect(_named(s.hangUp), isSemantics(isButton: true, hasTapAction: true));
      semantics.dispose();
    });
  }

  testWidgets('вибрация при звонке: переключатель назван и говорит, включён ли он', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpApp(tester, saved: realAccount, savedPassword: 'secret');
    await tester.tap(find.byKey(tabKey(AppTab.more)));
    await tester.pumpAndSettle();
    final toggle = find.byKey(const Key('settings.ringVibration.switch'));
    await revealSetting(tester, toggle);
    final s = _strings(tester);
    // Название и состояние — в одном элементе: озвучка читает «Вибрация, включено», а не два элемента подряд.
    final node = tester.getSemantics(toggle);
    expect(node.label, contains(s.ringVibration));
    expect(node, isSemantics(hasToggledState: true, hasTapAction: true));
    semantics.dispose();
  });

  testWidgets('пометка записи, «Проверить обновления», строки настроек и «Показать входящий» — кнопки', (tester) async {
    final semantics = tester.ensureSemantics();
    await _start(tester);
    final s = _strings(tester);
    await tester.tap(find.byKey(tabKey(AppTab.more)));
    await tester.pumpAndSettle();
    for (final key in ['settings.checkUpdates', 'settings.demoIncoming', 'settings.answer']) {
      await revealSetting(tester, find.byKey(Key(key)));
      expect(tester.getSemantics(find.byKey(Key(key))), isSemantics(isButton: true, hasTapAction: true), reason: key);
    }
    // «Проверить обновления» — отдельный элемент: «Версия …» над ней озвучка читает отдельно, а не одной
    // надписью с кнопкой. И нажимается она, как соседняя «Скопировать журнал», не меньше чем на 48 точек.
    final updates = tester.getSemantics(find.byKey(const Key('settings.checkUpdates')));
    expect(updates.label, s.checkUpdates);
    expect(updates.rect.height, greaterThanOrEqualTo(48));

    // Пометка записи видна, если АТС сообщила код записи.
    containerOf(tester).read(pbxFeaturesProvider.notifier).set(const PbxFeatures(recordCode: '*1'));
    await tester.tap(find.byKey(tabKey(AppTab.dial)));
    await tester.pumpAndSettle();
    await _call(tester, '1002');
    // Пометка — переключатель: озвучка говорит и надпись, и «вкл/выкл».
    expect(
      tester.getSemantics(find.byKey(const Key('call.record'))),
      isSemantics(isButton: true, hasTapAction: true, label: s.record, hasToggledState: true, isToggled: false),
    );
    await _press(tester, 'call.record');
    expect(
      tester.getSemantics(find.byKey(const Key('call.record'))),
      isSemantics(isButton: true, label: s.recordingOn, hasToggledState: true, isToggled: true),
    );
    semantics.dispose();
  });

  testWidgets('список языков: название языка озвучка читает на нём самом («Deutsch» — по-немецки)', (tester) async {
    final semantics = tester.ensureSemantics();
    await _start(tester);
    await tester.tap(find.byKey(tabKey(AppTab.more)));
    await tester.pumpAndSettle();
    await revealSetting(tester, find.byKey(const Key('settings.language')));
    await tester.tap(find.byKey(const Key('settings.language')));
    await tester.pumpAndSettle();
    for (final MapEntry(key: code, value: name) in S.languageNames.entries) {
      expect(_named(name).getSemanticsData().locale, Locale(code), reason: name);
    }
    // «Как в телефоне» написано на языке приложения — своего языка у варианта нет.
    expect(_named(_strings(tester).langSystem).getSemanticsData().locale, isNull);
    semantics.dispose();
  });

  testWidgets('история: значок направления назван — входящий, исходящий; «пропущен» звучит один раз', (tester) async {
    final semantics = tester.ensureSemantics();
    await _start(tester);
    await tester.tap(find.byKey(tabKey(AppTab.history)));
    await tester.pumpAndSettle();
    final s = _strings(tester);
    // Название значка входит в описание строки: «имя, направление, номер и длительность». Строка начинается
    // с имени: инициалы с аватара не зачитываются.
    Finder row(String name, String direction) => find.bySemanticsLabel(RegExp('^$name\n$direction\n'));
    expect(row('Азиз Каримов', s.historyOutgoing), findsOneWidget);
    expect(row('Склад', s.historyIncoming), findsOneWidget);
    // У пропущенного значок без названия: «пропущен» уже написано в строке (раньше звучало «Пропущенный …
    // пропущен»).
    final missed = tester.getSemantics(find.bySemanticsLabel(RegExp('^Дилноза Юсупова\n')));
    expect(RegExp(s.missed, caseSensitive: false).allMatches(missed.label), hasLength(1), reason: missed.label);
    semantics.dispose();
  });

  testWidgets('история: строка — кнопка «позвонить»', (tester) async {
    final semantics = tester.ensureSemantics();
    await _start(tester);
    await tester.tap(find.byKey(tabKey(AppTab.history)));
    await tester.pumpAndSettle();
    final s = _strings(tester);
    final aziz = find.semantics.byLabel(RegExp('^Азиз Каримов\n${s.historyOutgoing}\n'));
    expect(
      aziz.evaluate().single,
      isSemantics(isButton: true, hasTapAction: true, onTapHint: s.call, hasLongPressAction: false),
    );
    // Незнакомый номер долгим нажатием сохраняют в контакты — озвучка говорит, что сделает удержание.
    final stranger = find.semantics.byLabel(RegExp('^90 555 01 22\n${s.historyIncoming}\n'));
    expect(
      stranger.evaluate().single,
      isSemantics(
        isButton: true,
        hasTapAction: true,
        hasLongPressAction: true,
        onTapHint: s.call,
        onLongPressHint: s.newContact,
      ),
    );
    tester.semantics.longPress(stranger);
    await tester.pumpAndSettle();
    expect(tester.widget<TextFormField>(find.byKey(const Key('contact.number'))).controller!.text, '905550122');
    semantics.dispose();
  });

  testWidgets('заголовки экрана, разделов и листа озвучка называет заголовками', (tester) async {
    final semantics = tester.ensureSemantics();
    await _start(tester);
    final s = _strings(tester);
    // Узел озвучки самой надписи заголовка: в нём только она, без соседей.
    SemanticsNode title<T extends Widget>() =>
        tester.getSemantics(find.descendant(of: find.byType(T), matching: find.byType(Text)).first);

    await tester.tap(find.byKey(tabKey(AppTab.history)));
    await tester.pumpAndSettle();
    expect(title<ScreenTitle>(), isSemantics(label: s.history, isHeader: true));

    await tester.tap(find.byKey(tabKey(AppTab.more)));
    await tester.pumpAndSettle();
    expect(title<ScreenTitle>(), isSemantics(label: s.settings, isHeader: true));
    final about = find.widgetWithText(SectionLabel, s.about);
    await revealSetting(tester, about);
    expect(
      tester.getSemantics(find.descendant(of: about, matching: find.byType(Text))),
      isSemantics(label: s.about, isHeader: true),
    );

    // В «Материале» история разбита по дням: «Сегодня», «Вчера», «Раньше» — тоже заголовки, каждый отдельно.
    final settings = containerOf(tester).read(settingsProvider.notifier)..setStyle(SadoStyleId.material);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(tabKey(AppTab.history)));
    await tester.pumpAndSettle();
    for (final day in [s.today, s.yesterdayTitle, s.earlier]) {
      expect(tester.getSemantics(find.text(day)), isSemantics(label: day, isHeader: true), reason: day);
    }
    settings.setStyle(SadoStyleId.emerald);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(tabKey(AppTab.dial)));
    await tester.pumpAndSettle();
    await _call(tester, '1002');
    await _press(tester, 'call.transfer');
    await tester.pumpAndSettle();
    expect(title<SheetTitle>(), isSemantics(label: s.transferTitle, isHeader: true));
    // Подсказка рядом с заголовком листа — обычная надпись, признак «заголовок» ей не достался.
    expect(_named(s.transferHint), isSemantics(isHeader: false));
    semantics.dispose();
  });

  testWidgets('«Материал»: «Новый контакт» на наборе — кнопка', (tester) async {
    final semantics = tester.ensureSemantics();
    await _start(tester, style: SadoStyleId.material);
    await tester.tap(find.byKey(tabKey(AppTab.dial)));
    await tester.pumpAndSettle();
    for (final d in '555'.split('')) {
      await tester.tap(find.byKey(Key('key.$d')));
    }
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(find.byKey(const Key('dialer.saveContact'))),
      isSemantics(label: _strings(tester).newContact, isButton: true, hasTapAction: true),
    );
    semantics.dispose();
  });

  testWidgets('«Материал»: чип «Без звука» — кнопка, после нажатия — выключенная', (tester) async {
    final semantics = tester.ensureSemantics();
    final engine = await _start(tester, style: SadoStyleId.material);
    await _ring(tester, engine);
    final s = _strings(tester);
    final chip = find.byKey(const Key('call.silence'));
    expect(
      tester.getSemantics(chip),
      isSemantics(label: s.silent, isButton: true, hasEnabledState: true, isEnabled: true, hasTapAction: true),
    );
    tester.semantics.tap(find.semantics.byLabel(s.silent));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      tester.getSemantics(chip),
      isSemantics(label: s.silent, isButton: true, hasEnabledState: true, isEnabled: false, hasTapAction: false),
    );
    engine.hangUp();
    await tester.pumpAndSettle();
    semantics.dispose();
  });
}

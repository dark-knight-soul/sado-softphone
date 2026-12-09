// Крупный системный шрифт (настройка телефона «размер шрифта»): основные экраны во всех стилях
// помещаются без переполнений при увеличении в 1,3 и в 1,5 раза. Набор номера, входящий и разговор —
// ещё и в крайних случаях: маленький экран 320×568 с шрифтом ×1,3 и обычный экран с шрифтом ×2,0.
// На маленьком экране с шрифтом ×1,3 — ещё запись разговора и два звонка (строка удержания).
// Подписи кнопок разговора на всех языках при ×1,5 видны целиком (длинные — в две строки).
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sado/core/l10n/strings.dart';
import 'package:sado/core/models/pbx_features.dart';
import 'package:sado/core/theme/sado_style.dart';
import 'package:sado/core/theme/style_ids.dart';
import 'package:sado/features/calls/state/call_controller.dart';
import 'package:sado/features/calls/state/pbx_features_controller.dart';
import 'package:sado/features/calls/ui/widgets/call_action_button.dart';
import 'package:sado/sip/demo_engine.dart';

import '../support/actions.dart';
import '../support/pump_app.dart';
import '../support/real_font.dart';

/// Обычный телефон в точках и полосы системы сверху и снизу.
const _size = Size(390, 844);
const _bars = FakeViewPadding(top: 38, bottom: 22);

/// Нажимает кнопку, если она есть: «Ещё» в разговоре есть не во всех стилях.
Future<void> _tapIfShown(WidgetTester tester, String key) async {
  if (find.byKey(Key(key)).evaluate().isNotEmpty) await tapAndSettle(tester, key);
}

Future<void> _openTab(WidgetTester tester, AppTab tab, {required bool unified}) async {
  // В «Материале» внизу две вкладки; контакты и настройки открываются значками в верхней строке главной.
  if (unified && (tab == AppTab.contacts || tab == AppTab.more)) {
    await tapAndSettle(tester, 'tab.${AppTab.history.index}');
  }
  await tapAndSettle(tester, 'tab.${tab.index}');
}

/// Запускает демонстрацию в стиле [id] на экране [size] с полосами системы [bars] и шрифтом ×[scale].
/// Возвращает движок и признак «Материала» (в нём другая главная).
Future<(DemoEngine, bool)> _launch(
  WidgetTester tester,
  SadoStyleId id, {
  required Size size,
  required FakeViewPadding bars,
  required double scale,
  String lang = 'ru',
}) async {
  final engine = DemoEngine();
  await pumpApp(tester, saved: {...demoAccount, 'style': id.name, 'lang': lang}, engine: (_) => engine, size: size);
  tester.view.padding = bars;
  tester.view.viewPadding = bars;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await settleFrames(tester);
  final home = tester.element(find.byType(Scaffold).first);
  expect(MediaQuery.textScalerOf(home).scale(10), closeTo(10 * scale, 0.001), reason: 'крупный шрифт включён');
  return (engine, SadoStyle.of(home).unifiedHome);
}

/// Набор номера, входящий и разговор (с «Ещё» и клавишами) — то, что должно помещаться при любом шрифте.
Future<void> _callScreens(
  WidgetTester tester,
  LayoutProblems problems,
  DemoEngine engine,
  String Function(String screen) at, {
  required bool unified,
}) async {
  problems.where = at('набор номера');
  await _openTab(tester, AppTab.dial, unified: unified);
  // Незнакомый номер: в «Материале» над клавишами появляется ещё и строка «Новый контакт».
  for (final digit in '905550122'.split('')) {
    await tester.tap(find.byKey(Key('key.$digit')));
  }
  await settleFrames(tester);
  expect(find.byKey(const Key('dialer.call')).hitTestable(), findsOneWidget, reason: at('кнопка вызова на экране'));
  if (styleOf(tester).numberInSheet) {
    expect(find.byKey(const Key('dialer.saveContact')).hitTestable(), findsOneWidget, reason: at('«Новый контакт»'));
  }

  problems.where = at('входящий звонок');
  engine.simulateIncoming(number: '1002', name: 'Азиз Каримов');
  await settleFrames(tester);
  expect(find.text('Азиз Каримов').hitTestable(), findsWidgets, reason: at('входящий на экране'));

  problems.where = at('разговор');
  engine.accept();
  await settleFrames(tester);
  expect(find.byKey(const Key('call.hangup')).hitTestable(), findsOneWidget, reason: at('разговор на экране'));

  problems.where = at('разговор, «Ещё»');
  await _tapIfShown(tester, 'call.more');
  await _tapIfShown(tester, 'call.more');

  problems.where = at('разговор, клавиши');
  await tapAndSettle(tester, 'call.keypad');
  await tapAndSettle(tester, 'call.keypadClose');

  problems.where = at('конец разговора');
  engine.hangUp();
  await settleFrames(tester);
}

/// Разговор с кнопкой записи (до нажатия — «Записать», после — «Идёт запись») и два разговора: первый на
/// удержании, под шапкой — строка удержания с «Поменять», «Соединить» и «Объединить». АТС сообщила коды записи
/// и конференции.
Future<void> _recordingAndTwoCalls(
  WidgetTester tester,
  LayoutProblems problems,
  DemoEngine engine,
  String Function(String screen) at, {
  required bool unified,
}) async {
  final container = containerOf(tester);
  container.read(pbxFeaturesProvider.notifier).set(const PbxFeatures(conferencePrefix: '*3', recordCode: '*1'));
  problems.where = at('разговор с кнопкой записи');
  await _openTab(tester, AppTab.dial, unified: unified);
  for (final digit in '1002'.split('')) {
    await tester.tap(find.byKey(Key('key.$digit')));
  }
  await tester.tap(find.byKey(const Key('dialer.call')));
  await tester.pump(untilDemoAnswers);
  await settleFrames(tester);
  expect(find.byKey(const Key('call.record')).hitTestable(), findsOneWidget, reason: at('кнопка записи на экране'));

  problems.where = at('идёт запись');
  await tapAndSettle(tester, 'call.record');
  await _tapIfShown(tester, 'call.more');
  await _tapIfShown(tester, 'call.more');

  problems.where = at('второй звонок');
  engine.simulateIncoming(number: '1020', name: 'Вера Пак');
  await settleFrames(tester);

  problems.where = at('два разговора');
  await tapAndSettle(tester, 'call.waiting.accept');
  expect(find.byKey(const Key('call.other')).hitTestable(), findsOneWidget, reason: at('строка удержания на экране'));
  expect(find.byKey(const Key('call.hangup')).hitTestable(), findsOneWidget, reason: at('«Завершить» на экране'));
  problems.where = at('два разговора, «Ещё»');
  await _tapIfShown(tester, 'call.more');
  await _tapIfShown(tester, 'call.more');

  problems.where = at('конец разговоров');
  for (var i = 0; i < 3 && container.read(callProvider) != null; i++) {
    engine.hangUp();
    await settleFrames(tester);
  }
  container.read(pbxFeaturesProvider.notifier).set(PbxFeatures.none);
  await settleFrames(tester);
}

/// Подписи кнопок разговора на экране, которые не поместились: обрезаны многоточием или разорваны посреди слова
/// (строк больше, чем мест для переноса плюс одна).
List<String> _cutLabels(WidgetTester tester) {
  final buttons = find.byType(CallActionButton);
  return [
    for (var i = 0; i < buttons.evaluate().length; i++)
      if (_isCut(tester, buttons.at(i))) tester.widget<CallActionButton>(buttons.at(i)).label,
  ];
}

bool _isCut(WidgetTester tester, Finder button) {
  // Последняя надпись в кнопке — подпись (первая — значок). Берём её такой, как она нарисована: под кнопкой
  // длинное слово может быть с мягким переносом (S.buttonLabel), а в самой кнопке хранится обычная надпись.
  final text = tester.renderObject<RenderParagraph>(find.descendant(of: button, matching: find.byType(RichText)).last);
  final label = text.text.toPlainText();
  final boxes = text.getBoxesForSelection(TextSelection(baseOffset: 0, extentOffset: label.length));
  final lines = {for (final box in boxes) box.top.round()}.length;
  return text.didExceedMaxLines || lines > 1 + RegExp(r'[\s\-\u00AD]').allMatches(label).length;
}

/// Проходит по основным экранам приложения и отмечает в [problems], где что не поместилось.
Future<void> _walk(WidgetTester tester, LayoutProblems problems, SadoStyleId id, double scale) async {
  String at(String screen) => '${id.name} ×$scale, $screen';
  problems.where = at('запуск');
  final (engine, unified) = await _launch(tester, id, size: _size, bars: _bars, scale: scale);

  problems.where = at('история');
  await _openTab(tester, AppTab.history, unified: unified);

  problems.where = at('контакты');
  await _openTab(tester, AppTab.contacts, unified: unified);
  expect(find.text('Азиз Каримов').hitTestable(), findsWidgets, reason: at('контакты открыты'));
  await settleFrames(tester);

  problems.where = at('настройки');
  await _openTab(tester, AppTab.more, unified: unified);
  final list = tester.state<ScrollableState>(
    find.descendant(of: find.byKey(const Key('settings.list')), matching: find.byType(Scrollable)).first,
  );
  for (var i = 0; i < 40 && list.position.pixels < list.position.maxScrollExtent; i++) {
    list.position.jumpTo((list.position.pixels + 500).clamp(0, list.position.maxScrollExtent));
    await tester.pump();
  }
  await settleFrames(tester);

  await _callScreens(tester, problems, engine, at, unified: unified);
}

void main() {
  for (final scale in [1.3, 1.5]) {
    testWidgets('шрифт телефона ×$scale: основные экраны во всех стилях помещаются', (tester) async {
      if (!await requireRoboto(tester)) return;
      final problems = LayoutProblems();
      try {
        for (final id in SadoStyleId.values) {
          await _walk(tester, problems, id, scale);
        }
      } finally {
        expect(problems.finish(), isEmpty);
      }
    });

    testWidgets('шрифт телефона ×$scale: экран входа помещается', (tester) async {
      if (!await requireRoboto(tester)) return;
      final problems = LayoutProblems()..where = 'вход ×$scale';
      try {
        await pumpApp(tester, saved: const {'lang': 'ru'}, size: _size);
        tester.view.padding = _bars;
        tester.view.viewPadding = _bars;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await settleFrames(tester);
        await tester.enterText(find.byKey(const Key('login.server')), 'ws://192.0.2.10:5066');
        await settleFrames(tester);
      } finally {
        expect(problems.finish(), isEmpty);
      }
    });
  }

  // Крайние случаи: маленький экран с крупным шрифтом и обычный экран с самым крупным шрифтом телефона.
  for (final (size, bars, scale) in const [
    (Size(320, 568), FakeViewPadding(top: 24, bottom: 48), 1.3),
    (Size(390, 844), FakeViewPadding(top: 38, bottom: 22), 2.0),
  ]) {
    final screen = '${size.width.toInt()}×${size.height.toInt()}';
    testWidgets('шрифт телефона ×$scale на экране $screen: набор, входящий и разговор во всех стилях помещаются', (
      tester,
    ) async {
      if (!await requireRoboto(tester)) return;
      final problems = LayoutProblems();
      try {
        for (final id in SadoStyleId.values) {
          String at(String place) => '${id.name} $screen ×$scale, $place';
          problems.where = at('запуск');
          final (engine, unified) = await _launch(tester, id, size: size, bars: bars, scale: scale);
          await _callScreens(tester, problems, engine, at, unified: unified);
        }
      } finally {
        expect(problems.finish(), isEmpty);
      }
    });
  }

  testWidgets('шрифт телефона ×1.3 на экране 320×568: запись разговора и два звонка во всех стилях помещаются', (
    tester,
  ) async {
    if (!await requireRoboto(tester)) return;
    final problems = LayoutProblems();
    try {
      for (final id in SadoStyleId.values) {
        String at(String place) => '${id.name} 320×568 ×1.3, $place';
        problems.where = at('запуск');
        final (engine, unified) = await _launch(
          tester,
          id,
          size: const Size(320, 568),
          bars: const FakeViewPadding(top: 24, bottom: 48),
          scale: 1.3,
        );
        await _recordingAndTwoCalls(tester, problems, engine, at, unified: unified);
      }
    } finally {
      expect(problems.finish(), isEmpty);
    }
  });

  // Подписи кнопок разговора на всех языках (самые длинные — немецкие и французские). При шрифте ×1,5 они видны
  // целиком (на второй строке, а не с многоточием). При ×2 и на маленьком экране с ×1,3 — раскладка не ломается
  // от двух строк.
  for (final (size, bars, scale) in const [
    (Size(390, 844), FakeViewPadding(top: 38, bottom: 22), 1.5),
    (Size(390, 844), FakeViewPadding(top: 38, bottom: 22), 2.0),
    (Size(320, 568), FakeViewPadding(top: 24, bottom: 48), 1.3),
  ]) {
    final screen = '${size.width.toInt()}×${size.height.toInt()}';
    final mustFit = scale == 1.5;
    testWidgets('шрифт телефона ×$scale на экране $screen, все языки: кнопки разговора '
        '${mustFit ? 'с подписями целиком' : 'помещаются'}', (tester) async {
      if (!await requireRoboto(tester)) return;
      final problems = LayoutProblems();
      final cut = <String>[];
      try {
        for (final lang in S.languageNames.keys) {
          for (final id in SadoStyleId.values) {
            String at(String place) => '$lang ${id.name} $screen ×$scale, $place';
            problems.where = at('запуск');
            final (engine, unified) = await _launch(tester, id, size: size, bars: bars, scale: scale, lang: lang);
            problems.where = at('разговор');
            await _openTab(tester, AppTab.dial, unified: unified);
            for (final digit in '1002'.split('')) {
              await tester.tap(find.byKey(Key('key.$digit')));
            }
            await tester.tap(find.byKey(const Key('dialer.call')));
            await tester.pump(untilDemoAnswers);
            await settleFrames(tester);
            // В «Материале» удержание и перевод — во втором ряду, под «Ещё».
            problems.where = at('разговор, «Ещё»');
            await _tapIfShown(tester, 'call.more');
            cut.addAll(_cutLabels(tester).map(at));
            engine.hangUp();
            await settleFrames(tester);
          }
        }
      } finally {
        expect(problems.finish(), isEmpty);
      }
      // При ×2 в «Материале» (четыре кнопки в ряд) немецкое «Laut-sprecher» не помещается и в две строки —
      // там многоточие: сокращать ли перевод, решает владелец.
      if (mustFit) expect(cut, isEmpty, reason: 'подписи обрезаны или разорваны посреди слова');
    });
  }

  group('нет настоящего шрифта (missingFontVerdict)', () {
    test('шрифт есть — тест выполняется', () {
      final calls = <String>[];
      final verdict = missingFontVerdict(loaded: true, ci: true, fail: calls.add, skip: calls.add);
      expect(verdict, isNull);
      expect(calls, isEmpty);
    });

    test('на сервере сборки (CI=true) — ошибка, а не тихий пропуск', () {
      final failed = <String>[];
      final skipped = <String>[];
      missingFontVerdict(loaded: false, ci: true, fail: failed.add, skip: skipped.add);
      expect(failed.single, contains('CI=true'));
      expect(skipped, isEmpty);
    });

    test('на машине разработчика — пропуск с понятной причиной', () {
      final failed = <String>[];
      final skipped = <String>[];
      missingFontVerdict(loaded: false, ci: false, fail: failed.add, skip: skipped.add);
      expect(failed, isEmpty);
      expect(skipped.single, contains('Roboto'));
    });
  });
}

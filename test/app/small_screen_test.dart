// Маленький экран (320×568 с полосами системы) и настоящий шрифт приложения: экраны звонка помещаются.
// Остальные тесты «помещается на 320×568» идут со шрифтом-заглушкой, у которого другая высота строк, —
// с настоящим Roboto эти места раньше не помещались на несколько точек.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sado/core/theme/style_ids.dart';
import 'package:sado/features/contacts/state/directory_data.dart';

import '../support/actions.dart';
import '../support/pump_app.dart';
import '../support/real_font.dart';
import '../support/spy_engine.dart';

const _size = Size(320, 568);

/// Строка состояния сверху и три кнопки навигации снизу — как на недорогом телефоне.
const _bars = FakeViewPadding(top: 24, bottom: 48);

/// Обычная учётная запись, у которой с прошлого запуска сохранён справочник АТС: в нём есть код записи
/// разговора (под именем появляется кнопка записи) и конференция.
Map<String, Object> _accountWithRecording() => {
  ...realAccount,
  'directory.known': 'sado.test',
  'directory.cache': jsonEncode({
    'for': 'sado.test|1003',
    'data': parseDirectory(
      jsonEncode({
        'self': '1003',
        'entries': [
          {'number': '1002', 'name': 'Борис Ли', 'department': 'Продажи', 'webrtc': true},
          {'number': '1020', 'name': 'Вера Пак', 'department': 'Бухгалтерия', 'webrtc': true},
        ],
        'features': {'conference': '*3', 'conference_digits': 6, 'record': '*1'},
      }),
      self: '1003',
      etag: '"v1"',
    )!.toJson(),
  }),
};

Future<SpyEngine> _start(WidgetTester tester, SadoStyleId id, {Map<String, Object> saved = const {}}) async {
  final engine = SpyEngine();
  await pumpApp(
    tester,
    saved: {...demoAccount, 'style': id.name, ...saved},
    savedPassword: 'secret',
    engine: (_) => engine,
    size: _size,
  );
  tester.view.padding = _bars;
  tester.view.viewPadding = _bars;
  await settleFrames(tester);
  await tapAndSettle(tester, 'tab.${AppTab.dial.index}');
  return engine;
}

Future<void> _dial(WidgetTester tester, String digits) async {
  for (final d in digits.split('')) {
    await tester.tap(find.byKey(Key('key.$d')));
  }
  await tester.tap(find.byKey(const Key('dialer.call')));
}

/// Запускает [body] для каждого стиля и требует, чтобы ничего не переполнилось.
void _everyStyle(
  String name,
  Future<void> Function(WidgetTester tester, SadoStyleId id, LayoutProblems problems) body,
) {
  testWidgets(name, (tester) async {
    if (!await requireRoboto(tester)) return;
    final problems = LayoutProblems();
    try {
      for (final id in SadoStyleId.values) {
        problems.where = id.name;
        await body(tester, id, problems);
      }
    } finally {
      expect(problems.finish(), isEmpty);
    }
  });
}

void main() {
  _everyStyle('исходящий вызов сохранённому контакту и незнакомому номеру', (tester, id, problems) async {
    for (final number in ['1002', '905550122']) {
      final engine = await _start(tester, id);
      problems.where = '${id.name}, вызов $number';
      await _dial(tester, number);
      await settleFrames(tester);
      expect(find.byKey(const Key('call.hangup')).hitTestable(), findsOneWidget);
      engine.hangUp();
      await settleFrames(tester);
    }
  });

  _everyStyle('разговор: раскрытое «Ещё» (с кнопкой записи и без) и клавиши', (tester, id, problems) async {
    for (final account in [demoAccount, _accountWithRecording()]) {
      final engine = await _start(tester, id, saved: account);
      final recording = account['account.server'] != 'demo';
      problems.where = '${id.name}${recording ? ', с кнопкой записи' : ''}';
      await _dial(tester, '1002');
      await tester.pump(untilDemoAnswers);
      await settleFrames(tester);
      if (recording) expect(find.byKey(const Key('call.record')), findsOneWidget);
      if (find.byKey(const Key('call.more')).evaluate().isNotEmpty) {
        await tapAndSettle(tester, 'call.more');
        await tapAndSettle(tester, 'call.more');
      }
      await tapAndSettle(tester, 'call.keypad');
      await tapAndSettle(tester, 'call.keypadClose');
      engine.hangUp();
      await settleFrames(tester);
    }
  });

  _everyStyle('два звонка: второй ждёт ответа, первый на удержании, оба на удержании, раскрытое «Ещё»', (
    tester,
    id,
    problems,
  ) async {
    for (final account in [demoAccount, _accountWithRecording()]) {
      final engine = await _start(tester, id, saved: account);
      final tag = '${id.name}${account['account.server'] == 'demo' ? '' : ', с кнопкой записи'}';
      await _dial(tester, '1002');
      await tester.pump(untilDemoAnswers);
      await settleFrames(tester);

      problems.where = '$tag, второй звонит';
      engine.simulateIncoming(number: '1020', name: 'Вера Пак');
      await settleFrames(tester);
      expect(find.byKey(const Key('call.waiting')), findsOneWidget);

      problems.where = '$tag, первый на удержании';
      await tapAndSettle(tester, 'call.waiting.accept');
      expect(find.byKey(const Key('call.other')), findsOneWidget);

      // В «Материале» удержание спрятано под «Ещё».
      final hasMore = find.byKey(const Key('call.more')).evaluate().isNotEmpty;
      problems.where = '$tag, два звонка и «Ещё»';
      if (hasMore) await tapAndSettle(tester, 'call.more');

      // Удержать и текущий звонок (там, где при двух звонках кнопка удержания остаётся на экране).
      if (find.byKey(const Key('call.hold')).evaluate().isNotEmpty) {
        problems.where = '$tag, оба на удержании';
        await tapAndSettle(tester, 'call.hold');
        expect(engine.call.value!.held, isTrue);
        if (hasMore) await tapAndSettle(tester, 'call.more');
        if (hasMore) await tapAndSettle(tester, 'call.more');
        await tapAndSettle(tester, 'call.hold');
      }
      if (hasMore) await tapAndSettle(tester, 'call.more');

      problems.where = '$tag, два звонка и клавиши';
      await tapAndSettle(tester, 'call.keypad');
      await tapAndSettle(tester, 'call.keypadClose');
      engine.hangUp();
      await settleFrames(tester);
      engine.hangUp();
      await settleFrames(tester);
    }
  });

  for (final answer in ['buttons', 'swipe', 'slider', 'pill']) {
    _everyStyle('входящий, способ ответа «$answer»: обычный и видео, с именем и без', (tester, id, problems) async {
      for (final video in [false, true]) {
        for (final name in ['Азиз Каримов', null]) {
          final engine = await _start(tester, id, saved: {'answerMode': answer});
          engine.videoAllowed = true;
          problems.where = '${id.name}, $answer${video ? ', видео' : ''}${name == null ? ', без имени' : ''}';
          engine.simulateIncoming(number: name == null ? '905550122' : '1002', name: name, video: video);
          await settleFrames(tester);
          expect(find.byKey(const ValueKey('call.incoming')), findsOneWidget);
          engine.hangUp();
          await settleFrames(tester);
        }
      }
    });
  }
}

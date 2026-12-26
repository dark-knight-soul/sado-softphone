import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sado/core/diagnostics/diagnostics_log.dart';
import 'package:sado/core/diagnostics/diagnostics_log_provider.dart';
import 'package:sado/core/theme/style_ids.dart';
import 'package:sado/features/settings/state/app_version.dart';
import 'package:sado/features/settings/state/update_check.dart';
import 'package:sado/features/settings/state/update_check_web.dart' as web;
import 'package:sado/features/settings/state/update_checker_provider.dart';

import '../support/actions.dart';
import '../support/pump_app.dart';

/// Проверка без сети: отвечает заданным итогом и считает, сколько раз её вызвали.
class FakeUpdateChecker implements UpdateChecker {
  FakeUpdateChecker(this.result);

  UpdateResult result;
  int calls = 0;

  /// false — как в браузерной версии: проверки здесь нет.
  @override
  bool supported = true;

  /// Если задан — ответ задерживается, пока тест его не завершит (чтобы увидеть крутилку).
  Completer<void>? gate;

  @override
  Future<UpdateResult> check() async {
    calls++;
    await gate?.future;
    return result;
  }
}

/// Проверка, которая падает с ошибкой в коде, а не со сбоем сети (тот она ловит сама и отвечает «не удалось»).
class _BrokenChecker implements UpdateChecker {
  int calls = 0;

  @override
  bool get supported => true;

  @override
  Future<UpdateResult> check() async {
    calls++;
    throw StateError('проверка сломалась');
  }
}

/// Как `pumpApp`, но вместо настоящей проверки обновлений — [checker].
Future<PumpedApp> pumpWithChecker(
  WidgetTester tester,
  FakeUpdateChecker checker, {
  Map<String, Object> saved = demoAccount,
  Size size = const Size(390, 844),
}) => pumpApp(tester, saved: saved, size: size, overrides: [updateCheckerProvider.overrideWithValue(checker)]);

/// Открывает вкладку «Ещё» и докручивает до кнопки проверки.
Future<void> openAbout(WidgetTester tester) async {
  final more = find.byKey(tabKey(AppTab.more));
  // В стиле «Материал» вкладки «Ещё» в меню нет: настройки открываются кнопкой в строке поиска «Главной».
  if (more.evaluate().isEmpty) {
    await tester.tap(find.byKey(tabKey(AppTab.history)));
    await tester.pumpAndSettle();
  }
  await tester.tap(more);
  await tester.pumpAndSettle();
  await tester.scrollUntilVisible(
    find.byKey(const Key('settings.checkUpdates')),
    120,
    scrollable: scrollableOf('settings.list'),
  );
  await tester.pumpAndSettle();
}

/// Элемент отрисовки, на который жалуется ошибка (у переполнения он указан в подробностях).
RenderObject? _renderObjectOf(FlutterErrorDetails details) {
  for (final node in details.informationCollector?.call() ?? const <DiagnosticsNode>[]) {
    final value = node.value;
    if (value is RenderObject) return value;
  }
  return null;
}

/// Лежит ли элемент отрисовки внутри раздела «О приложении».
bool _insideAbout(RenderObject object) {
  final creator = object.debugCreator;
  if (creator is! DebugCreator) return true; // не разобрать — на всякий случай считаем своим
  var inside = creator.element.widget.key == const Key('settings.about');
  creator.element.visitAncestorElements((e) {
    if (e.widget.key == const Key('settings.about')) inside = true;
    return !inside;
  });
  return inside;
}

const _page = 'https://github.com/dark-knight-soul/sado-softphone/releases/tag/v1.2.0';

void main() {
  group('compareVersions', () {
    test('сравнивает по числам, а не как текст', () {
      expect(compareVersions('1.10.0', '1.9.3'), 1);
      expect(compareVersions('1.9.3', '1.10.0'), -1);
      expect(compareVersions('1.0.0', '1.0.0'), 0);
      expect(compareVersions('2.0.0', '1.99.99'), 1);
      expect(compareVersions('1.2', '1.2.0'), 0);
      expect(compareVersions('1.2.1', '1.2'), 1);
    });

    test('номер сборки и приписки после - не учитываются', () {
      expect(compareVersions('1.2.0+5', '1.2.0'), 0);
      expect(compareVersions('1.2.0-beta', '1.2.0'), 0);
      expect(compareVersions('1.3.0-rc.1', '1.2.9'), 1);
    });

    test('непонятный номер — null', () {
      expect(compareVersions('', '1.0.0'), isNull);
      expect(compareVersions('1..0', '1.0.0'), isNull);
      expect(compareVersions('1.x.0', '1.0.0'), isNull);
      expect(compareVersions('latest', '1.0.0'), isNull);
      expect(compareVersions('1.0.0', '1.0. 1'), isNull);
    });
  });

  group('readLatestRelease', () {
    String body(String tag, String url) => '{"tag_name": "$tag", "html_url": "$url"}';

    test('новее — доступна, с адресом страницы; не новее — последняя', () {
      final newer = readLatestRelease(200, body('v1.2.0', _page), current: '1.0.0');
      expect(newer, isA<UpdateAvailable>());
      expect((newer as UpdateAvailable).version, '1.2.0');
      expect(newer.url, _page);
      expect(readLatestRelease(200, body('v1.0.0', _page), current: '1.0.0'), isA<UpToDate>());
      expect(readLatestRelease(200, body('0.9.0', _page), current: '1.0.0'), isA<UpToDate>());
    });

    test('ссылка из ответа не берётся: страница собирается из номера версии', () {
      for (final url in ['https://evil.example/sado.apk', '$_page/../../../../../evil/app', '$_page/%2e%2e/%2e%2e/x']) {
        final result = readLatestRelease(200, body('v1.2.0', url), current: '1.0.0');
        expect((result as UpdateAvailable).url, _page, reason: url);
      }
    });

    test('метка выпуска с лишними знаками — не удалось', () {
      for (final tag in [
        'v9.0.0-/../../x',
        'v9.0.0+%2e%2e',
        'v9.0.0-?a=b',
        'v9.0.0-#x',
        'v9.0.0- x',
        '9.0.0-${'a' * 60}',
      ]) {
        expect(readLatestRelease(200, body(tag, _page)), isA<UpdateFailed>(), reason: tag);
      }
      expect(readLatestRelease(200, body('v9.0.0-beta.1', _page)), isA<UpdateAvailable>());
    });

    test('плохой ответ или статус — не удалось', () {
      expect(readLatestRelease(404, body('v9.0.0', _page)), isA<UpdateFailed>());
      expect(readLatestRelease(200, 'not json'), isA<UpdateFailed>());
      expect(readLatestRelease(200, '[]'), isA<UpdateFailed>());
      expect(readLatestRelease(200, '{"tag_name": 5, "html_url": "$_page"}'), isA<UpdateFailed>());
      expect(readLatestRelease(200, body('nightly', _page)), isA<UpdateFailed>());
    });
  });

  test('константа версии совпадает с pubspec.yaml', () {
    final line = File('pubspec.yaml').readAsLinesSync().firstWhere((l) => l.startsWith('version:'));
    final version = line.substring('version:'.length).trim().split('+').first;
    expect(appVersion, version);
  });

  testWidgets('до нажатия запроса нет; после — «последняя версия»', (tester) async {
    final checker = FakeUpdateChecker(const UpToDate())..gate = Completer<void>();
    await pumpWithChecker(tester, checker);
    await openAbout(tester);
    expect(find.text('Версия $appVersion'), findsOneWidget);
    expect(find.text('Проверка обращается к GitHub и выполняется только по нажатию.'), findsOneWidget);
    expect(checker.calls, 0);

    await tester.tap(find.byKey(const Key('settings.checkUpdates')));
    await tester.pump();
    expect(checker.calls, 1);
    expect(find.byKey(const Key('settings.updateProgress')), findsOneWidget);

    checker.gate!.complete();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('settings.updateProgress')), findsNothing);
    expect(find.text('У вас последняя версия'), findsOneWidget);
    expect(find.byKey(const Key('settings.openRelease')), findsNothing);
    expect(checker.calls, 1);
  });

  testWidgets('новая версия: кнопка открывает страницу выпуска', (tester) async {
    final checker = FakeUpdateChecker(const UpdateAvailable('1.2.0', _page));
    final keeper = (await pumpWithChecker(tester, checker)).keeper;
    await openAbout(tester);
    await tester.tap(find.byKey(const Key('settings.checkUpdates')));
    await tester.pumpAndSettle();
    expect(find.text('Доступна версия 1.2.0'), findsOneWidget);

    final open = find.byKey(const Key('settings.openRelease'));
    await revealSetting(tester, open);
    expect(find.text('Открыть страницу загрузки'), findsOneWidget);
    await tester.tap(open);
    await tester.pump();
    expect(keeper.log, contains('openUrl: $_page'));
  });

  testWidgets('сбой: «не удалось проверить», ссылки нет', (tester) async {
    final checker = FakeUpdateChecker(const UpdateFailed());
    final keeper = (await pumpWithChecker(tester, checker)).keeper;
    await openAbout(tester);
    await tester.tap(find.byKey(const Key('settings.checkUpdates')));
    await tester.pumpAndSettle();
    expect(find.text('Не удалось проверить. Попробуйте позже.'), findsOneWidget);
    expect(find.byKey(const Key('settings.openRelease')), findsNothing);
    expect(keeper.log.where((l) => l.startsWith('openUrl')), isEmpty);
  });

  testWidgets('проверка упала с ошибкой: «не удалось», крутилки нет, кнопка снова нажимается, сбой в журнале', (
    tester,
  ) async {
    final checker = _BrokenChecker();
    final log = DiagnosticsLog();
    await pumpApp(
      tester,
      saved: demoAccount,
      overrides: [updateCheckerProvider.overrideWithValue(checker), diagnosticsLogProvider.overrideWithValue(log)],
    );
    await openAbout(tester);
    await tester.tap(find.byKey(const Key('settings.checkUpdates')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('settings.updateProgress')), findsNothing);
    expect(find.text('Не удалось проверить. Попробуйте позже.'), findsOneWidget);
    expect(log.export(), contains('AboutSection.check'));

    // Кнопка не осталась выключенной: можно попробовать ещё раз.
    await tester.tap(find.byKey(const Key('settings.checkUpdates')));
    await tester.pumpAndSettle();
    expect(checker.calls, 2);
    expect(find.text('Не удалось проверить. Попробуйте позже.'), findsOneWidget);
  });

  testWidgets('итог проверки озвучка читает сама: он появляется не там, где нажимали', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpWithChecker(tester, FakeUpdateChecker(const UpToDate()));
    await openAbout(tester);
    await tester.tap(find.byKey(const Key('settings.checkUpdates')));
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(find.byKey(const Key('settings.updateStatus'))),
      isSemantics(label: 'У вас последняя версия', isLiveRegion: true),
    );
    semantics.dispose();
  });

  test('браузерная заглушка: проверки нет, а если всё же спросят — «не удалось», а не «последняя версия»', () async {
    final checker = web.createUpdateChecker();
    expect(checker.supported, isFalse);
    expect(await checker.check(), isA<UpdateFailed>());
  });

  testWidgets('там, где проверки нет (браузер): ни кнопки, ни пояснения; версия и журнал на месте', (tester) async {
    final checker = FakeUpdateChecker(const UpToDate())..supported = false;
    await pumpWithChecker(tester, checker);
    final more = find.byKey(tabKey(AppTab.more));
    await tester.tap(more);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const Key('settings.copyLog')),
      120,
      scrollable: scrollableOf('settings.list'),
    );
    await tester.pumpAndSettle();
    expect(find.text('Версия $appVersion'), findsOneWidget);
    expect(find.byKey(const Key('settings.checkUpdates')), findsNothing);
    expect(find.text('Проверка обращается к GitHub и выполняется только по нажатию.'), findsNothing);
    expect(checker.calls, 0);
  });

  testWidgets('раздел помещается на маленьком экране во всех стилях', (tester) async {
    // Ловим сообщения о переполнении сами и засчитываем только те, что случились внутри раздела.
    // В тестовом шрифте каждая буква — квадрат, поэтому строки выше (например, «Ответ на звонок»
    // в «Купертино») переполняются только здесь, а не на телефоне; к этому разделу они не относятся.
    final problems = <String>[];
    final original = FlutterError.onError;
    FlutterError.onError = (details) {
      final culprit = _renderObjectOf(details);
      if (culprit == null || _insideAbout(culprit)) problems.add(details.exceptionAsString());
    };
    try {
      for (final id in SadoStyleId.values) {
        final checker = FakeUpdateChecker(const UpdateAvailable('1.2.0', _page));
        await pumpWithChecker(tester, checker, saved: {...demoAccount, 'style': id.name}, size: const Size(320, 568));
        await openAbout(tester);
        await tester.tap(find.byKey(const Key('settings.checkUpdates')));
        await tester.pumpAndSettle();
        // Самый высокий вариант раздела — с итогом и кнопкой; докручиваем до самого низа.
        await tester.scrollUntilVisible(
          find.text('Проверка обращается к GitHub и выполняется только по нажатию.'),
          60,
          scrollable: scrollableOf('settings.list'),
        );
        expect(problems, isEmpty, reason: id.name);
        // Раздел отдаёт свои строки в общий список настроек — смотрим на каждую, что сейчас на экране.
        for (final key in const ['settings.checkUpdates', 'settings.updateStatus', 'settings.openRelease']) {
          final part = tester.getRect(find.byKey(Key(key)));
          expect(part.left, greaterThanOrEqualTo(0), reason: '${id.name}, $key');
          expect(part.right, lessThanOrEqualTo(320), reason: '${id.name}, $key');
        }
      }
    } finally {
      FlutterError.onError = original;
    }
  });
}

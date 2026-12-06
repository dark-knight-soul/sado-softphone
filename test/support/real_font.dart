import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

// Помощники тестов «помещается ли на экране»: настоящий шрифт приложения, сбор переполнений и короткое
// ожидание анимаций. Общие для small_screen_test.dart, large_font_test.dart и других тестов вёрстки.

/// Где лежат шрифты Roboto из комплекта Flutter (относительно FLUTTER_ROOT).
const _fontsDir = 'bin/cache/artifacts/material_fonts';

/// Настоящий шрифт приложения (Roboto) из комплекта Flutter. Шрифт-заглушка тестов рисует каждую букву
/// квадратом — почти вдвое шире настоящей и с другой высотой строки; с ним проверка «помещается ли»
/// проверяла бы не то, что увидит человек. Возвращает false, если шрифтов на этой машине нет.
Future<bool> loadRoboto() async {
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root == null) return false;
  final dir = '$root/$_fontsDir';
  const names = ['Roboto-Light', 'Roboto-Regular', 'Roboto-Medium', 'Roboto-Bold', 'Roboto-Black'];
  if (names.any((name) => !File('$dir/$name.ttf').existsSync())) return false;
  // Под именем FlutterTest — тоже: так настоящий шрифт получают и надписи без явно названного шрифта.
  for (final family in ['Roboto', 'FlutterTest']) {
    final loader = FontLoader(family);
    for (final name in names) {
      loader.addFont(Future.value(ByteData.view(File('$dir/$name.ttf').readAsBytesSync().buffer)));
    }
    await loader.load();
  }
  return true;
}

/// Идёт ли прогон на сервере сборки (там задана переменная окружения `CI=true`).
bool get onCi => Platform.environment['CI']?.toLowerCase() == 'true';

/// Решает, что делать тесту, которому нужен настоящий шрифт: [loaded] — удалось ли его загрузить, [ci] —
/// идёт ли прогон на сервере сборки. Возвращает null, если шрифт есть и тест можно выполнять; иначе —
/// причину. На сервере сборки отсутствие шрифта — ошибка ([fail]): там тест обязан выполняться, тихий
/// пропуск означал бы, что вёрстку никто не проверил. На машине разработчика тест пропускается ([skip]).
String? missingFontVerdict({
  required bool loaded,
  required bool ci,
  required void Function(String reason) fail,
  required void Function(String reason) skip,
}) {
  if (loaded) return null;
  const reason = 'нет шрифтов Roboto из комплекта Flutter ($_fontsDir)';
  if (ci) {
    fail('$reason — на сервере сборки (CI=true) этот тест обязан выполняться, пропускать его нельзя');
  } else {
    skip('$reason — тест пропущен; на сервере сборки (CI=true) это было бы ошибкой');
  }
  return reason;
}

/// Загружает настоящий шрифт. true — тест можно выполнять. Если шрифта нет: на машине разработчика тест
/// помечается пропущенным с понятной причиной и возвращается false, на сервере сборки тест падает.
Future<bool> requireRoboto(WidgetTester tester) async {
  final loaded = await tester.runAsync(loadRoboto) ?? false;
  return missingFontVerdict(loaded: loaded, ci: onCi, fail: (reason) => fail(reason), skip: markTestSkipped) == null;
}

/// Собирает сообщения о переполнениях и других сбоях рисования, пока идёт тест: так в отчёте видны сразу
/// все места, а не только первое. В конце теста: `expect(problems.finish(), isEmpty)`.
class LayoutProblems {
  LayoutProblems() {
    _previous = FlutterError.onError;
    FlutterError.onError = (details) => _found.add('$where: ${details.exceptionAsString().split('\n').first}');
  }

  late final void Function(FlutterErrorDetails details)? _previous;
  final _found = <String>[];

  /// Что сейчас на экране — попадёт в сообщение.
  String where = '';

  /// Возвращает прежнюю обработку ошибок и отдаёт всё найденное.
  List<String> finish() {
    FlutterError.onError = _previous;
    return _found;
  }
}

/// Даёт экрану дорисоваться и закончить короткие анимации. `pumpAndSettle` здесь не годится: на экране
/// входящего ручка ответа качается постоянно.
Future<void> settleFrames(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump(const Duration(milliseconds: 350));
}

/// Нажимает виджет с ключом [key] и ждёт, пока экран дорисуется.
Future<void> tapAndSettle(WidgetTester tester, String key) async {
  await tester.tap(find.byKey(Key(key)));
  await settleFrames(tester);
}

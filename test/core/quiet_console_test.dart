// Консоль телефона (logcat) в собранном приложении: библиотеки в неё ничего не печатают.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sado/app/bootstrap.dart';
import 'package:sado/core/diagnostics/diagnostics_log.dart';
import 'package:sado/core/utils/quiet_console.dart';
// Та самая печать библиотеки: непонятный ответ АТС целиком. Версия пакета закреплена.
// ignore: implementation_imports
import 'package:sip_ua/src/grammar.dart';

/// Что напечатал [body].
List<String> _printed(void Function() body) {
  final lines = <String>[];
  runZoned(body, zoneSpecification: ZoneSpecification(print: (_, _, _, line) => lines.add(line)));
  return lines;
}

void main() {
  const secret = '"Анна" <<<sip:998901234567@pbx';
  void parseBad() {
    try {
      Grammar.parse(secret, 'Name_Addr_Header');
    } on FormatException {
      // Так библиотека и отвечает на непонятный текст; тесту важна печать перед этим.
    }
  }

  test('библиотека звонков печатает непонятый ответ сама — в собранном приложении это не видно', () {
    expect(_printed(parseBad).join(), contains('998901234567'), reason: 'если печати больше нет, глушитель не нужен');
    expect(_printed(() => withQuietConsole(parseBad, quiet: true)), isEmpty);
    expect(_printed(() => withQuietConsole(parseBad, quiet: false)), isNotEmpty, reason: 'в отладке видно всё');
  });

  test('и то, что напечатано позже, уже после запуска', () async {
    final lines = <String>[];
    await runZoned(
      () =>
          withQuietConsole(() => Future<void>.delayed(Duration.zero, () => debugPrintSynchronously('x')), quiet: true),
      zoneSpecification: ZoneSpecification(print: (_, _, _, line) => lines.add(line)),
    );
    expect(lines, isEmpty);
  });

  test('никем не пойманную ошибку Flutter в собранном приложении не печатает: обработчик отвечает «обработана»', () {
    final flutter = FlutterError.onError;
    final platform = PlatformDispatcher.instance.onError;
    addTearDown(() {
      FlutterError.onError = flutter;
      PlatformDispatcher.instance.onError = platform;
    });
    PlatformDispatcher.instance.onError = null;
    final log = DiagnosticsLog();
    catchUnhandledErrors(log: log, quiet: true);
    expect(PlatformDispatcher.instance.onError!(StateError('998901234567'), StackTrace.empty), isTrue);
    expect(log.entries, hasLength(1), reason: 'в свой журнал ошибка попала');
  });
}

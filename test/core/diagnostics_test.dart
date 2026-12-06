// Журнал сбоев (lib/core/diagnostics): кольцо в памяти, выгрузка текстом, обезличивание и общий перехват
// ошибок из app/bootstrap.dart.
import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sado/app/bootstrap.dart';
import 'package:sado/core/diagnostics/diagnostics_log.dart';
import 'package:sado/core/diagnostics/diagnostics_log_provider.dart';

/// Личное, чего в журнале быть не должно: номера, адреса, ссылки, пароль.
const _private = [
  '998901234567',
  '90 123-45-67',
  '1003',
  'pbx.example.com',
  'sip:',
  'wss:',
  'sado:',
  'hunter2',
  '192.168',
  'anna@corp',
];

void _expectNothingPrivate(String text) {
  for (final secret in _private) {
    expect(text, isNot(contains(secret)), reason: '«$secret» попало в журнал:\n$text');
  }
}

void main() {
  group('кольцо', () {
    test('хранит не больше заданного: старые записи вытесняются, порядок — от старой к новой', () {
      final log = DiagnosticsLog(capacity: 3);
      for (var i = 1; i <= 5; i++) {
        log.note('место', 'событие $i');
      }
      expect(log.entries, hasLength(3));
      expect([for (final entry in log.entries) entry.text], ['событие 3', 'событие 4', 'событие 5']);
      expect(log.dropped, 2);

      log.clear();
      expect(log.entries, isEmpty);
      expect(log.dropped, 0);
    });

    test('по умолчанию — последние 300 записей', () {
      final log = DiagnosticsLog();
      for (var i = 0; i < 1000; i++) {
        log.note('место', 'событие');
      }
      expect(log.entries, hasLength(300));
      expect(log.dropped, 700);
    });

    test('слишком длинный текст обрезается', () {
      final log = DiagnosticsLog()..note('место', 'а' * 1000);
      expect(log.entries.single.text, hasLength(DiagnosticsLog.maxText + 1));
      expect(log.entries.single.text, endsWith('…'));
    });
  });

  group('выгрузка текстом', () {
    test('заголовок, вытесненные, по строке на запись — со временем, местом, типом ошибки и строкой кода', () {
      final log = DiagnosticsLog(capacity: 2);
      withClock(Clock.fixed(DateTime(2026, 12, 5, 21, 14, 3, 7)), () {
        log.note('Старое', 'вытеснится');
        log.note('PushSleepController', 'уснул');
        log.error(
          'EngineOwner.prepare',
          TimeoutException('пусто'),
          stack: StackTrace.fromString('#0      EngineOwner.prepare (package:sado/session/engine_owner.dart:58:7)'),
          text: 'вход: движок не смог подключиться',
        );
      });
      final lines = log.export(header: 'SADO 1.7.0').trimRight().split('\n');
      expect(lines, [
        'SADO 1.7.0',
        '… старых записей вытеснено: 1',
        '2026-12-05 21:14:03.007  PushSleepController  уснул',
        '2026-12-05 21:14:03.007  EngineOwner.prepare  [TimeoutException]  вход: движок не смог подключиться'
            '  @ package:sado/session/engine_owner.dart:58',
      ]);
    });

    test('пустой журнал так и говорит', () {
      expect(DiagnosticsLog().export(), '(записей нет)\n');
    });

    test('экран берёт журнал провайдером, а провайдер отдаёт журнал приложения', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect(container.read(diagnosticsLogProvider), same(diagnosticsLog));
    });
  });

  group('личного в журнале нет', () {
    test('текст ошибки не пишется вовсе — только её тип', () {
      final log = DiagnosticsLog()
        ..error(
          'SipEngine.dial',
          Exception('звонок на 998901234567 через sip:1003@pbx.example.com, пароль hunter2'),
          text: 'набор',
        );
      final text = log.export();
      _expectNothingPrivate(text);
      expect(text, contains('[_Exception]'));
      expect(text, isNot(contains('звонок на')));
    });

    test('то, что похоже на номер, ссылку, адрес или пароль, вычищается и из текста записи', () {
      final log = DiagnosticsLog()
        ..note(
          'Место 1003',
          'номер +998 90 123-45-67 и 1003, sip:1003@pbx.example.com, wss://pbx.example.com:8089/ws, '
              'sado://setup?server=pbx.example.com&password=hunter2, сервер pbx.example.com, '
              'адрес 192.168.0.10, почта anna@corp.uz, password=hunter2, token: abc',
        );
      final text = log.export();
      _expectNothingPrivate(text);
      expect(text, isNot(contains('abc')), reason: 'значение после «token:»');
      expect(text, contains('<цифры>'));
      expect(text, contains('<ссылка>'));
      expect(text, contains('<адрес>'));
    });

    test('короткие числа и обычные слова остаются: журнал должен оставаться читаемым', () {
      expect(DiagnosticsLog.scrub('осталось 2 звонка из 10, канал закрыт'), 'осталось 2 звонка из 10, канал закрыт');
      expect(DiagnosticsLog.scrub('«ring»: телефон ответил ошибкой denied'), '«ring»: телефон ответил ошибкой denied');
    });
  });

  group('строка кода из стека', () {
    test('берётся первая строка из самого приложения, иначе — первая из любого пакета', () {
      expect(
        DiagnosticsLog.codeLineOf(
          StackTrace.fromString(
            '#0      RTCSession.refer (package:sip_ua/src/rtc_session.dart:120:5)\n'
            '#1      SipTransfer._refer (package:sado/sip/real/sip_transfer.dart:202:21)\n'
            '#2      main (file:///C:/app/main.dart:3:1)',
          ),
        ),
        'package:sado/sip/real/sip_transfer.dart:202',
      );
      expect(
        DiagnosticsLog.codeLineOf(StackTrace.fromString('#0      Foo.bar (package:sip_ua/src/ua.dart:44:9)')),
        'package:sip_ua/src/ua.dart:44',
      );
      // Так стек выглядит в браузере.
      expect(
        DiagnosticsLog.codeLineOf(StackTrace.fromString('package:sado/session/engine_owner.dart 125:7  _connect')),
        'package:sado/session/engine_owner.dart:125',
      );
      expect(DiagnosticsLog.codeLineOf(StackTrace.fromString('main.dart.js 2:1234')), isNull);
      expect(DiagnosticsLog.codeLineOf(null), isNull);
    });
  });

  group('общий перехват ошибок (app/bootstrap.dart)', () {
    test('ошибки Flutter и никем не пойманные ошибки Dart попадают в журнал и уходят прежним обработчикам', () {
      final originalFlutter = FlutterError.onError;
      final originalPlatform = PlatformDispatcher.instance.onError;
      addTearDown(() {
        FlutterError.onError = originalFlutter;
        PlatformDispatcher.instance.onError = originalPlatform;
      });

      // Прежние обработчики — свои, чтобы видеть, что до них дошло.
      final toFlutter = <FlutterErrorDetails>[];
      final toPlatform = <Object>[];
      void flutterHandler(FlutterErrorDetails details) => toFlutter.add(details);
      bool platformHandler(Object error, StackTrace stack) {
        toPlatform.add(error);
        return true;
      }

      FlutterError.onError = flutterHandler;
      PlatformDispatcher.instance.onError = platformHandler;

      final log = DiagnosticsLog();
      final restore = catchUnhandledErrors(log: log);

      final details = FlutterErrorDetails(
        exception: StateError('не удалось показать звонок 998901234567'),
        stack: StackTrace.fromString('#0      CallScreen.build (package:sado/features/calls/ui/call_screen.dart:40:3)'),
        library: 'widgets library',
      );
      FlutterError.onError!(details);
      final error = ArgumentError('sip:1003@pbx.example.com');
      expect(
        PlatformDispatcher.instance.onError!(error, StackTrace.empty),
        isTrue,
        reason: 'ответ прежнего обработчика',
      );

      expect(toFlutter, [same(details)], reason: 'прежнее поведение (печать в отладке) сохраняется');
      expect(toPlatform, [same(error)]);
      expect(log.entries, hasLength(2));
      expect(log.entries.first.place, 'Flutter: widgets library');
      expect(log.entries.first.errorType, 'StateError');
      expect(log.entries.first.codeLine, 'package:sado/features/calls/ui/call_screen.dart:40');
      expect(log.entries.last.errorType, 'ArgumentError');
      _expectNothingPrivate(log.export());

      restore();
      expect(FlutterError.onError, same(flutterHandler));
      expect(PlatformDispatcher.instance.onError, same(platformHandler));
    });

    test('без прежнего обработчика ошибка Dart остаётся «не обработанной» — Flutter печатает её, как раньше', () {
      final originalFlutter = FlutterError.onError;
      final originalPlatform = PlatformDispatcher.instance.onError;
      addTearDown(() {
        FlutterError.onError = originalFlutter;
        PlatformDispatcher.instance.onError = originalPlatform;
      });
      PlatformDispatcher.instance.onError = null;

      final log = DiagnosticsLog();
      final restore = catchUnhandledErrors(log: log);
      expect(PlatformDispatcher.instance.onError!(StateError('сбой'), StackTrace.empty), isFalse);
      expect(log.entries.single.errorType, 'StateError');
      restore();
      expect(PlatformDispatcher.instance.onError, isNull);
    });
  });
}

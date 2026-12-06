// Адресная книга телефона на Android со стороны Dart: что уходит в канал, как разбирается ответ и что
// бывает при сбое. Что эти имена знает Kotlin, сверяет channel_contract_test.dart.
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sado/core/diagnostics/diagnostics_log.dart';
import 'package:sado/platform/android_phone_book.dart';

const _channel = MethodChannel('uz.sado.app/contacts');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  final book = AndroidPhoneBook();
  final calls = <MethodCall>[];
  Object? Function(MethodCall call) reply = (_) => null;
  final printed = <String>[];
  late DebugPrintCallback realPrint;

  setUp(() {
    calls.clear();
    printed.clear();
    diagnosticsLog.clear();
    reply = (_) => null;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add(call);
      return reply(call);
    });
    realPrint = debugPrint;
    debugPrint = (String? message, {int? wrapWidth}) => printed.add(message ?? '');
  });

  tearDown(() {
    debugPrint = realPrint;
    messenger.setMockMethodCallHandler(_channel, null);
  });

  test('в канал уходят granted, request и list — без аргументов', () async {
    await book.granted();
    await book.request();
    await book.list();
    expect([for (final call in calls) call.method], ['granted', 'request', 'list']);
    expect([for (final call in calls) call.arguments], [null, null, null]);
    expect(printed, isEmpty);
  });

  test('разрешение: ответ телефона доходит как есть, молчание — «нет»', () async {
    reply = (_) => true;
    expect(await book.granted(), isTrue);
    expect(await book.request(), isTrue);
    reply = (_) => false;
    expect(await book.granted(), isFalse);
    expect(await book.request(), isFalse);
    reply = (_) => null;
    expect(await book.granted(), isFalse);
    expect(await book.request(), isFalse);
  });

  test('список: имя и номер; записи без номера и мусор пропускаются', () async {
    reply = (_) => [
      {'name': 'Вера Пак', 'number': ' +998 90 123-45-67 '},
      {'name': null, 'number': '1021'},
      {'number': '1022'},
      {'name': 'Пустой номер', 'number': '   '},
      {'name': 'Без номера'},
      {'name': 'Номер не строка', 'number': 1023},
      'мусор',
      null,
    ];
    final contacts = await book.list();
    expect(
      [for (final contact in contacts) '${contact.name}|${contact.number}'],
      ['Вера Пак|+998 90 123-45-67', '|1021', '|1022'],
    );

    reply = (_) => null;
    expect(await book.list(), isEmpty);
    reply = (_) => <Object?>[];
    expect(await book.list(), isEmpty);
  });

  test('телефон ответил ошибкой: контактов нет, приложение не падает, в журнале — метод и код', () async {
    reply = (_) => throw PlatformException(code: 'security', message: 'нет разрешения');
    expect(await book.granted(), isFalse);
    expect(await book.request(), isFalse);
    expect(await book.list(), isEmpty);
    expect(printed, [
      allOf(contains('uz.sado.app/contacts'), contains('«granted»'), contains('security')),
      allOf(contains('«request»'), contains('нет разрешения')),
      contains('«list»'),
    ]);
    // В журнале сбоев — те же три отказа: метод, код и тип ошибки, но не текст от Kotlin.
    expect(
      [for (final entry in diagnosticsLog.entries) entry.text],
      [allOf(contains('«granted»'), contains('security')), contains('«request»'), contains('«list»')],
    );
    expect([for (final entry in diagnosticsLog.entries) entry.errorType], everyElement('PlatformException'));
    expect(diagnosticsLog.export(), isNot(contains('нет разрешения')));
  });

  test('Kotlin не знает метода (или канала нет): то же самое, и в журнале об этом сказано', () async {
    messenger.setMockMethodCallHandler(_channel, null);
    expect(await book.granted(), isFalse);
    expect(await book.request(), isFalse);
    expect(await book.list(), isEmpty);
    expect(printed, [
      allOf(contains('uz.sado.app/contacts'), contains('«granted»'), contains('Kotlin такого метода не знает')),
      allOf(contains('«request»'), contains('Kotlin такого метода не знает')),
      allOf(contains('«list»'), contains('Kotlin такого метода не знает')),
    ]);
    expect(
      [for (final entry in diagnosticsLog.entries) entry.errorType],
      ['MissingPluginException', 'MissingPluginException', 'MissingPluginException'],
    );
  });
}

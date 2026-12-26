// Связь с телефоном на Android со стороны Dart: что уходит в канал (имя метода и аргументы), как разбирается
// ответ и что бывает при сбое. Что эти имена и ключи знает Kotlin, сверяет channel_contract_test.dart;
// разбор сообщений системы звонков (systemCall, systemRoutes) — в test/calls/system_calls_test.dart.
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sado/core/diagnostics/diagnostics_log.dart';
import 'package:sado/core/models/push_info.dart';
import 'package:sado/platform/android_call_keeper.dart';
import 'package:sado/platform/phone_call_system.dart';
import 'package:sado/platform/phone_links.dart';
import 'package:sado/sip/models/audio_route.dart';

const _channel = MethodChannel('uz.sado.app/call');

/// Один вызов «телефона»: что зовём у [AndroidCallKeeper], какой метод и с чем должен уйти в канал.
typedef _Outgoing = ({String method, Object? arguments, Future<Object?> Function(AndroidCallKeeper keeper) call});

/// Все методы канала, по одному вызову на каждый (у «ring» — два: со звуком и без).
final _outgoing = <_Outgoing>[
  (
    method: 'standby',
    arguments: {'title': 'SADO', 'text': 'На связи'},
    call: (k) => k.standby(title: 'SADO', text: 'На связи'),
  ),
  (
    method: 'ring',
    arguments: {'title': 'Азиз', 'text': '1002', 'primary': 'Ответить', 'secondary': 'Отклонить', 'silent': false},
    call: (k) => k.ring(title: 'Азиз', text: '1002', acceptLabel: 'Ответить', declineLabel: 'Отклонить'),
  ),
  (
    method: 'ring',
    arguments: {'title': 'Азиз', 'text': '1002', 'primary': 'Ответить', 'secondary': 'Отклонить', 'silent': true},
    call: (k) => k.ring(title: 'Азиз', text: '1002', acceptLabel: 'Ответить', declineLabel: 'Отклонить', silent: true),
  ),
  (
    method: 'show',
    arguments: {'title': 'Азиз', 'text': '00:12', 'primary': 'Завершить'},
    call: (k) => k.show(title: 'Азиз', text: '00:12', hangUpLabel: 'Завершить'),
  ),
  (method: 'hide', arguments: null, call: (k) => k.hide()),
  (
    method: 'missed',
    arguments: {'title': 'Пропущенный', 'text': 'Азиз'},
    call: (k) => k.missed(title: 'Пропущенный', text: 'Азиз'),
  ),
  (method: 'clearMissed', arguments: null, call: (k) => k.clearMissed()),
  (method: 'proximity', arguments: true, call: (k) => k.setProximity(true)),
  (method: 'lockScreen', arguments: false, call: (k) => k.setOverLockScreen(false)),
  (method: 'unlock', arguments: null, call: (k) => k.unlock()),
  (method: 'hideFromCapture', arguments: true, call: (k) => k.hideFromCapture(true)),
  (method: 'guardTouches', arguments: true, call: (k) => k.guardTouches(true)),
  (method: 'takePendingDial', arguments: null, call: (k) => k.takePendingDial()),
  (method: 'takePendingHistory', arguments: null, call: (k) => k.takePendingHistory()),
  (method: 'takePendingSetup', arguments: null, call: (k) => k.takePendingSetup()),
  (method: 'ringSettings', arguments: null, call: (k) => k.ringSettings()),
  (method: 'pickRingtone', arguments: null, call: (k) => k.pickRingtone()),
  (method: 'setRingVibration', arguments: false, call: (k) => k.setRingVibration(false)),
  (method: 'pushAvailable', arguments: null, call: (k) => k.pushAvailable()),
  (method: 'pushStop', arguments: null, call: (k) => k.pushStop()),
  (method: 'pushInfo', arguments: null, call: (k) => k.pushInfo()),
  (method: 'takePushWake', arguments: null, call: (k) => k.takePushWake()),
  (
    method: 'scanQr',
    arguments: {'hint': 'Наведите на код', 'close': 'Закрыть'},
    call: (k) => k.scanQr(hint: 'Наведите на код', close: 'Закрыть'),
  ),
  (method: 'batteryUnrestricted', arguments: null, call: (k) => k.batteryUnrestricted()),
  (method: 'askBattery', arguments: null, call: (k) => k.askBatteryExemption()),
  (method: 'hasAutostart', arguments: null, call: (k) => k.hasAutostartSettings()),
  (method: 'openAutostart', arguments: null, call: (k) => k.openAutostartSettings()),
  (method: 'notificationsAllowed', arguments: null, call: (k) => k.notificationsAllowed()),
  (method: 'openNotifications', arguments: null, call: (k) => k.openNotificationSettings()),
  (method: 'canFullScreen', arguments: null, call: (k) => k.canFullScreenIntent()),
  (method: 'openFullScreen', arguments: null, call: (k) => k.openFullScreenSettings()),
  (method: 'systemCallsSupported', arguments: null, call: (k) => k.systemCallsSupported()),
  (
    method: 'systemCallStart',
    arguments: {'id': 7, 'number': '1002', 'name': 'Азиз', 'incoming': true},
    call: (k) => k.systemCallStart(id: 7, number: '1002', name: 'Азиз', incoming: true),
  ),
  (
    method: 'systemCallStart',
    arguments: {'id': 8, 'number': '1004', 'name': null, 'incoming': false},
    call: (k) => k.systemCallStart(id: 8, number: '1004', incoming: false),
  ),
  (method: 'systemCallState', arguments: {'id': 7, 'held': true}, call: (k) => k.systemCallState(7, held: true)),
  (
    method: 'systemCallEnd',
    arguments: {'id': 7, 'reason': 'missed'},
    call: (k) => k.systemCallEnd(7, SystemCallEnd.missed),
  ),
  (
    method: 'systemCallRoute',
    arguments: {'id': 7, 'kind': 'bluetooth'},
    call: (k) => k.systemCallRoute(7, AudioKind.bluetooth),
  ),
  (method: 'appIcon', arguments: null, call: (k) => k.appIcon()),
  (method: 'setAppIcon', arguments: 'night', call: (k) => k.setAppIcon('night')),
  (
    method: 'openUrl',
    arguments: 'https://github.com/dark-knight-soul/sado-softphone/releases',
    call: (k) => k.openUrl('https://github.com/dark-knight-soul/sado-softphone/releases'),
  ),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late AndroidCallKeeper keeper;

  /// Что ушло «телефону» и что он на это ответит.
  final calls = <MethodCall>[];
  Object? Function(MethodCall call) reply = (_) => null;

  /// Что попало в отладочный журнал.
  final printed = <String>[];
  late DebugPrintCallback realPrint;

  /// «Телефон» отвечает на вызовы (канал есть).
  void phoneAnswers() {
    messenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add(call);
      return reply(call);
    });
  }

  /// Сообщение от Kotlin в Dart.
  Future<void> fromPhone(String method, [Object? arguments]) => messenger.handlePlatformMessage(
    _channel.name,
    const StandardMethodCodec().encodeMethodCall(MethodCall(method, arguments)),
    (_) {},
  );

  setUp(() {
    calls.clear();
    printed.clear();
    diagnosticsLog.clear();
    reply = (_) => null;
    keeper = AndroidCallKeeper();
    phoneAnswers();
    realPrint = debugPrint;
    debugPrint = (String? message, {int? wrapWidth}) => printed.add(message ?? '');
  });

  tearDown(() {
    debugPrint = realPrint;
    messenger.setMockMethodCallHandler(_channel, null);
  });

  group('в канал уходит нужное имя метода и нужные аргументы', () {
    for (final item in _outgoing) {
      test('${item.method}${item.arguments == null ? '' : ' ${item.arguments}'}', () async {
        await item.call(keeper);
        expect(calls, hasLength(1));
        expect(calls.single.method, item.method);
        expect(calls.single.arguments, item.arguments);
        expect(printed, isEmpty, reason: 'обычный вызов в журнал ничего не пишет');
      });
    }

    test('в списке — каждый метод, который есть в файле', () {
      // Добавили метод в android_call_keeper.dart — добавьте и строку сюда: иначе его аргументы никто не проверит.
      final source = File('lib/platform/android_call_keeper.dart').readAsStringSync();
      final inFile = {for (final m in RegExp(r"_invoke<[^(]*>\('(\w+)'").allMatches(source)) m.group(1)!};
      expect(inFile, isNotEmpty);
      expect({for (final item in _outgoing) item.method}, inFile);
    });
  });

  group('ответ телефона разбирается', () {
    test('мелодия и вибрация: ringSettings, pickRingtone, setRingVibration', () async {
      reply = (_) => {'title': 'Marimba', 'vibrate': false};
      for (final ask in [keeper.ringSettings, keeper.pickRingtone, () => keeper.setRingVibration(false)]) {
        final ring = await ask();
        expect(ring.title, 'Marimba');
        expect(ring.vibrate, isFalse);
      }
      // «Как в телефоне»: названия нет.
      reply = (_) => {'title': null, 'vibrate': true};
      final system = await keeper.ringSettings();
      expect(system.title, isNull);
      expect(system.vibrate, isTrue);
      // Непонятный ответ — значения по умолчанию, а не падение.
      for (final garbage in <Object?>[
        null,
        'мусор',
        5,
        <Object?>[],
        {'title': 5, 'vibrate': 'да'},
      ]) {
        reply = (_) => garbage;
        final ring = await keeper.ringSettings();
        expect(ring.title, isNull, reason: 'ответ $garbage');
        expect(ring.vibrate, isTrue, reason: 'ответ $garbage');
      }
    });

    test('сведения о push: полный ответ — есть, неполный или пустой — push нет', () async {
      reply = (_) => {'provider': 'fcm', 'project': 'my-pbx', 'token': 'device-token-1'};
      expect(await keeper.pushInfo(), const PushInfo(provider: 'fcm', project: 'my-pbx', token: 'device-token-1'));
      for (final incomplete in <Object?>[
        null,
        'fcm',
        {'provider': 'fcm', 'project': 'my-pbx'},
        {'provider': 'fcm', 'project': 'my-pbx', 'token': ''},
        {'provider': 'fcm', 'project': 7, 'token': 'device-token-1'},
      ]) {
        reply = (_) => incomplete;
        expect(await keeper.pushInfo(), isNull, reason: 'ответ $incomplete');
      }
    });

    test('сканер QR-кода: прочитан, закрыт, нет доступа, сканера нет', () async {
      Future<QrScan> scan(Object? answer) {
        reply = (_) => answer;
        return keeper.scanQr(hint: 'Наведите на код', close: 'Закрыть');
      }

      final ok = await scan({'status': 'ok', 'text': 'sado://login?server=pbx.test'});
      expect(ok.status, QrScanStatus.ok);
      expect(ok.text, 'sado://login?server=pbx.test');
      expect((await scan({'status': 'cancelled', 'text': null})).status, QrScanStatus.cancelled);
      expect((await scan({'status': 'ok', 'text': ''})).status, QrScanStatus.cancelled, reason: 'код без текста');
      expect((await scan({'status': 'denied', 'text': null})).status, QrScanStatus.denied);
      expect((await scan({'status': 'unavailable', 'text': null})).status, QrScanStatus.unavailable);
      expect((await scan({'status': 'что-то новое'})).status, QrScanStatus.unavailable);
      expect((await scan(null)).status, QrScanStatus.unavailable);
    });

    test('ответы «да/нет» и строки доходят как есть', () async {
      reply = (_) => true;
      expect(await keeper.takePushWake(), isTrue);
      expect(await keeper.takePendingHistory(), isTrue);
      expect(await keeper.hasAutostartSettings(), isTrue);
      expect(await keeper.systemCallsSupported(), isTrue);
      reply = (_) => false;
      expect(await keeper.batteryUnrestricted(), isFalse);
      expect(await keeper.notificationsAllowed(), isFalse);
      expect(await keeper.canFullScreenIntent(), isFalse);

      reply = (call) => switch (call.method) {
        'takePendingDial' => '1004',
        'takePendingSetup' => 'sado://login?server=pbx.test',
        'appIcon' => 'night',
        _ => null,
      };
      expect(await keeper.takePendingDial(), '1004');
      expect(await keeper.takePendingSetup(), 'sado://login?server=pbx.test');
      expect(await keeper.appIcon(), 'night');
    });

    test('телефон промолчал (ответ null): у каждого вопроса свой безопасный ответ', () async {
      // Разрешения считаем данными (не пугаем человека зря), а возможности — отсутствующими.
      expect(await keeper.batteryUnrestricted(), isTrue);
      expect(await keeper.notificationsAllowed(), isTrue);
      expect(await keeper.canFullScreenIntent(), isTrue);
      expect(await keeper.hasAutostartSettings(), isFalse);
      expect(await keeper.systemCallsSupported(), isFalse);
      expect(await keeper.takePushWake(), isFalse);
      expect(await keeper.takePendingHistory(), isFalse);
      expect(await keeper.takePendingDial(), isNull);
      expect(await keeper.appIcon(), isNull);
    });
  });

  group('сбой на стороне телефона', () {
    test('телефон ответил ошибкой: вызов не падает, ответ — как при молчании, в журнале — метод и код', () async {
      reply = (_) => throw PlatformException(code: 'denied', message: 'служба запрещена');

      await keeper.standby(title: 'SADO', text: 'На связи');
      await keeper.ring(title: 'Секретный Абонент', text: '1002', acceptLabel: 'Ответить', declineLabel: 'Отклонить');
      await keeper.systemCallStart(id: 7, number: '998901234567', incoming: true);
      expect(await keeper.batteryUnrestricted(), isTrue);
      expect(await keeper.systemCallsSupported(), isFalse);
      expect(await keeper.takePushWake(), isFalse);
      expect(await keeper.pushInfo(), isNull);
      expect(await keeper.takePendingSetup(), isNull);
      expect((await keeper.ringSettings()).vibrate, isTrue);
      expect((await keeper.scanQr(hint: 'Наведите на код', close: 'Закрыть')).status, QrScanStatus.unavailable);

      expect(printed, hasLength(calls.length), reason: 'о каждом отказе — одна строка');
      expect(printed.first, allOf(contains('uz.sado.app/call'), contains('«standby»'), contains('denied')));
      expect(printed.first, contains('служба запрещена'));
      // Аргументы в журнал не попадают: среди них бывают имена, номера и ссылка настройки с паролем.
      expect(printed.join('\n'), isNot(contains('Секретный Абонент')));
      expect(printed.join('\n'), isNot(contains('998901234567')));

      // В журнал сбоев — тоже о каждом отказе, но без текста ошибки: его составляет Kotlin.
      expect(diagnosticsLog.entries, hasLength(calls.length));
      final first = diagnosticsLog.entries.first;
      expect(first.place, 'AndroidCallKeeper');
      expect(first.errorType, 'PlatformException');
      expect(first.text, allOf(contains('«standby»'), contains('denied')));
      final journal = diagnosticsLog.export();
      for (final secret in ['служба запрещена', 'Секретный Абонент', '998901234567', '1002']) {
        expect(journal, isNot(contains(secret)), reason: '«$secret» попало в журнал сбоев');
      }
    });

    test('Kotlin не знает метода (или канала нет): вызов не падает, а в журнале об этом сказано', () async {
      // Канала нет вовсе — то же, что `result.notImplemented()` в Kotlin на незнакомое имя.
      messenger.setMockMethodCallHandler(_channel, null);

      for (final item in _outgoing) {
        await item.call(keeper);
      }
      expect(await keeper.batteryUnrestricted(), isTrue);
      expect(await keeper.pushInfo(), isNull);
      expect((await keeper.ringSettings()).title, isNull);

      expect(printed, hasLength(_outgoing.length + 3), reason: 'о каждом ненайденном методе — одна строка');
      for (final item in _outgoing) {
        expect(
          printed,
          contains(allOf(contains('«${item.method}»'), contains('Kotlin такого метода не знает'))),
          reason: 'метод ${item.method}',
        );
      }
      expect(printed.join('\n'), isNot(contains('1002')), reason: 'аргументы в журнал не попадают');
      expect(
        [for (final entry in diagnosticsLog.entries) entry.errorType],
        everyElement('MissingPluginException'),
        reason: 'в журнале сбоев — тоже о каждом',
      );
      expect(diagnosticsLog.entries, hasLength(printed.length));
      expect(diagnosticsLog.export(), isNot(contains('1002')));
    });

    test('в ответ на «метод не найден» от самого Kotlin — то же самое', () async {
      // Канал есть, но на это имя Kotlin отвечает `result.notImplemented()` — так выглядит опечатка в имени.
      messenger.setMockMessageHandler(_channel.name, (message) async => null);
      addTearDown(() => messenger.setMockMessageHandler(_channel.name, null));

      await keeper.hide();
      expect(await keeper.canFullScreenIntent(), isTrue);
      expect(printed, [
        allOf(contains('«hide»'), contains('Kotlin такого метода не знает')),
        allOf(contains('«canFullScreen»'), contains('Kotlin такого метода не знает')),
      ]);
    });
  });

  group('сообщения от Kotlin', () {
    test('кнопки уведомления, пропущенные и push доходят до подписчиков', () async {
      final got = <String>[];
      keeper.onHangUp.listen((_) => got.add('hangUp'));
      keeper.onAccept.listen((_) => got.add('accept'));
      keeper.onMissedSeen.listen((_) => got.add('missedSeen'));
      keeper.onPushWake.listen((_) => got.add('pushWake'));
      keeper.onPushTokenChanged.listen((_) => got.add('pushToken'));

      for (final method in ['hangUp', 'accept', 'missedSeen', 'pushWake', 'pushToken']) {
        await fromPhone(method);
      }
      expect(got, ['hangUp', 'accept', 'missedSeen', 'pushWake', 'pushToken']);
      expect(calls, isEmpty);
      expect(printed, isEmpty);
    });

    test('просьба показать историю: доходит и сразу убирается из очереди на телефоне', () async {
      var asked = 0;
      keeper.onHistoryRequest.listen((_) => asked++);
      await fromPhone('historyRequest');
      await pumpEventQueue();
      expect(asked, 1);
      expect([for (final call in calls) call.method], ['takePendingHistory']);
    });

    test('номер и ссылка настройки: доходят и сразу убираются из очереди на телефоне', () async {
      final dialled = <String>[];
      final links = <String>[];
      keeper.onDialRequest.listen(dialled.add);
      keeper.onSetupRequest.listen(links.add);

      await fromPhone('dialRequest', '1004');
      await fromPhone('setupRequest', 'sado://login?server=pbx.test');
      await pumpEventQueue();
      expect(dialled, ['1004']);
      expect(links, ['sado://login?server=pbx.test']);
      expect([for (final call in calls) call.method], ['takePendingDial', 'takePendingSetup']);

      // Не строка — подписчикам нечего отдать.
      await fromPhone('dialRequest', 1004);
      await fromPhone('setupRequest');
      expect(dialled, hasLength(1));
      expect(links, hasLength(1));
    });

    test('незнакомое сообщение не роняет приложение, но в журнале о нём сказано', () async {
      await fromPhone('hangUpNow', {'id': 3});
      expect(printed, [allOf(contains('uz.sado.app/call'), contains('«hangUpNow»'), contains('не знает'))]);
      // В журнале сбоев — событие, а не ошибка: ничего не упало, просто имена разошлись.
      expect(diagnosticsLog.entries.single.errorType, isNull);
      expect(diagnosticsLog.entries.single.text, contains('«hangUpNow»'));
    });
  });
}

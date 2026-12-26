import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../core/diagnostics/diagnostics_log.dart';
import '../core/models/push_info.dart';
import '../sip/models/audio_route.dart';
import 'call_keeper.dart';
import 'phone_call_system.dart';
import 'phone_event.dart';
import 'phone_links.dart';
import 'phone_settings.dart';

/// Связь с телефоном на Android: один канал `uz.sado.app/call` на все договоры (см. [CallKeeper]).
/// Имена методов канала и их аргументы — общие с Kotlin (SadoEngine.kt); менять их можно только вместе.
/// Что имена и ключи аргументов с двух сторон совпадают, сверяет test/platform/channel_contract_test.dart.
class AndroidCallKeeper implements CallKeeper {
  AndroidCallKeeper() {
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'hangUp':
          onHangUp.emit(null);
        case 'accept':
          onAccept.emit(null);
        case 'missedSeen':
          onMissedSeen.emit(null);
        case 'coveredTouch':
          onCoveredTouch.emit(null);
        case 'dialRequest':
          final number = call.arguments;
          if (number is String) onDialRequest.emit(number);
          // Номер уже доставлен событием — убираем его из очереди, чтобы он не всплыл при следующем запуске.
          unawaited(takePendingDial());
        case 'historyRequest':
          onHistoryRequest.emit(null);
          // Так же: просьба доставлена — второй раз она не нужна.
          unawaited(takePendingHistory());
        case 'pushWake':
          onPushWake.emit(null);
        case 'systemCall':
          final args = call.arguments;
          if (args is Map && args['id'] is int) {
            final action = SystemCallAction.values.asNameMap()[args['action']];
            if (action != null) onSystemCall.emit((id: args['id'] as int, action: action));
          }
        case 'systemRoutes':
          final args = call.arguments;
          if (args is Map && args['id'] is int) {
            final kinds = AudioKind.values.asNameMap();
            final routes = <AudioRoute>[];
            for (final item in args['routes'] is List ? args['routes'] as List : const <Object?>[]) {
              if (item is! Map) continue;
              final kind = kinds[item['kind']];
              final name = item['name'];
              // Одно устройство каждого вида, как и в обычном списке; имя нужно только гарнитуре Bluetooth.
              if (kind == null || routes.any((r) => r.kind == kind)) continue;
              routes.add(
                AudioRoute(kind, kind == AudioKind.bluetooth && name is String && name.isNotEmpty ? name : null),
              );
            }
            routes.sort((a, b) => a.kind.index.compareTo(b.kind.index));
            onSystemRoutes.emit((id: args['id'] as int, routes: routes, current: kinds[args['current']]));
          }
        case 'systemCallGone':
          final id = call.arguments;
          if (id is int) onSystemCallGone.emit(id);
        case 'pushToken':
          onPushTokenChanged.emit(null);
        case 'setupRequest':
          final link = call.arguments;
          if (link is String) onSetupRequest.emit(link);
          // Так же: ссылка доставлена, в очереди её держать незачем (в ней может быть пароль).
          unawaited(takePendingSetup());
        default:
          // Kotlin прислал сообщение, которого здесь не разбирают: имя с двух сторон разошлось.
          _report('телефон прислал «${call.method}», а приложение такого сообщения не знает');
      }
    });
  }

  static const _channel = MethodChannel('uz.sado.app/call');

  @override
  final PhoneEvent<void> onHangUp = PhoneEvent();

  @override
  final PhoneEvent<void> onAccept = PhoneEvent();

  @override
  final PhoneEvent<void> onMissedSeen = PhoneEvent();

  @override
  final PhoneEvent<void> onCoveredTouch = PhoneEvent();

  @override
  final PhoneEvent<String> onDialRequest = PhoneEvent();

  @override
  final PhoneEvent<String> onSetupRequest = PhoneEvent();

  @override
  final PhoneEvent<void> onHistoryRequest = PhoneEvent();

  @override
  final PhoneEvent<void> onPushWake = PhoneEvent();

  @override
  final PhoneEvent<void> onPushTokenChanged = PhoneEvent();

  @override
  final PhoneEvent<SystemCallCommand> onSystemCall = PhoneEvent();

  @override
  final PhoneEvent<SystemCallRoutes> onSystemRoutes = PhoneEvent();

  @override
  final PhoneEvent<int> onSystemCallGone = PhoneEvent();

  /// Сбой на стороне телефона не должен ронять звонок: без сторожа он просто
  /// оборвётся при сворачивании, как раньше. Поэтому ошибку не пробрасываем — но и не молчим о ней.
  Future<T?> _invoke<T>(String method, [Object? arguments]) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on PlatformException catch (e, stack) {
      // Телефон отказал (например, служба запрещена настройками). Аргументы никуда не пишем: среди них бывают
      // номер и ссылка настройки с паролем. Текст ошибки (e.message) — только в отладочную консоль, не в журнал
      // сбоев: его составляет Kotlin, и что в нём окажется, отсюда не видно.
      _report('«$method»: телефон ответил ошибкой ${e.code}', error: e, stack: stack, debugDetails: e.message);
      return null;
    } on MissingPluginException catch (e, stack) {
      // Этот класс создаётся только на Android (phone_providers.dart), а там «метод не найден» — это всегда
      // ошибка договора с Kotlin: опечатка в имени метода или канала с одной из сторон.
      _report(
        '«$method»: Kotlin такого метода не знает — имя метода или канала разошлось с SadoEngine.kt',
        error: e,
        stack: stack,
      );
      return null;
    }
  }

  /// Сообщает о сбое на границе с Kotlin: всегда — в журнал сбоев (core/diagnostics), в отладке — ещё и
  /// в консоль, вместе с [debugDetails].
  ///
  /// Почему запись, а не `assert(false)`: в `flutter test` платформа по умолчанию — Android, и тесты,
  /// которые не подменяют телефон, работают без канала вовсе. Падение там было бы без причины, а строка
  /// в консоли заметна и на телефоне (logcat, консоль `flutter run`), и в выводе тестов.
  static void _report(String message, {Object? error, StackTrace? stack, String? debugDetails}) {
    // Место — по имени класса, а не канала: имя канала похоже на адрес сервера, и журнал его вычистил бы.
    const place = 'AndroidCallKeeper';
    if (error == null) {
      diagnosticsLog.note(place, message);
    } else {
      diagnosticsLog.error(place, error, stack: stack, text: message);
    }
    if (kDebugMode) {
      debugPrint('SADO, канал ${_channel.name}: $message${debugDetails == null ? '' : ' ($debugDetails)'}');
    }
  }

  @override
  Future<void> standby({required String title, required String text}) =>
      _invoke<void>('standby', {'title': title, 'text': text});

  @override
  Future<void> ring({
    required String title,
    required String text,
    required String acceptLabel,
    required String declineLabel,
    bool silent = false,
  }) => _invoke<void>('ring', {
    'title': title,
    'text': text,
    'primary': acceptLabel,
    'secondary': declineLabel,
    'silent': silent,
  });

  @override
  Future<void> show({required String title, required String text, required String hangUpLabel}) =>
      _invoke<void>('show', {'title': title, 'text': text, 'primary': hangUpLabel});

  @override
  Future<String?> takePendingDial() => _invoke<String>('takePendingDial');

  @override
  Future<String?> takePendingSetup() => _invoke<String>('takePendingSetup');

  @override
  Future<bool> takePendingHistory() async => await _invoke<bool>('takePendingHistory') ?? false;

  @override
  Future<void> hide() => _invoke<void>('hide');

  @override
  bool get tellsMissed => true;

  @override
  Future<void> missed({required String title, required String text}) =>
      _invoke<void>('missed', {'title': title, 'text': text});

  @override
  Future<void> clearMissed() => _invoke<void>('clearMissed');

  @override
  Future<void> setProximity(bool on) => _invoke<void>('proximity', on);

  @override
  Future<void> setOverLockScreen(bool on) => _invoke<void>('lockScreen', on);

  // Телефон не ответил — считаем, что он заблокирован: лучше не перевести звонок, чем дать это сделать чужому.
  @override
  Future<bool> unlock() async => await _invoke<bool>('unlock') ?? false;

  @override
  Future<void> hideFromCapture(bool on) => _invoke<void>('hideFromCapture', on);

  @override
  Future<void> guardTouches(bool on) => _invoke<void>('guardTouches', on);

  // На Android мелодию выбрать можно всегда; если телефон не ответил — показываем значения по умолчанию.
  @override
  Future<RingSettings> ringSettings() async => RingSettings.fromMap(await _invoke<Object?>('ringSettings'));

  @override
  Future<RingSettings> pickRingtone() async => RingSettings.fromMap(await _invoke<Object?>('pickRingtone'));

  @override
  Future<bool> pushAvailable() async => await _invoke<bool>('pushAvailable') ?? false;

  @override
  Future<void> pushStop() => _invoke<void>('pushStop');

  @override
  Future<PushInfo?> pushInfo() async => PushInfo.fromMap(await _invoke<Object?>('pushInfo'));

  @override
  Future<bool> takePushWake() async => await _invoke<bool>('takePushWake') ?? false;

  @override
  Future<QrScan> scanQr({required String hint, required String close}) async =>
      QrScan.fromMap(await _invoke<Object?>('scanQr', {'hint': hint, 'close': close}));

  @override
  Future<RingSettings> setRingVibration(bool on) async =>
      RingSettings.fromMap(await _invoke<Object?>('setRingVibration', on));

  @override
  Future<bool> batteryUnrestricted() async => await _invoke<bool>('batteryUnrestricted') ?? true;

  @override
  Future<void> askBatteryExemption() => _invoke<void>('askBattery');

  @override
  Future<bool> hasAutostartSettings() async => await _invoke<bool>('hasAutostart') ?? false;

  @override
  Future<void> openAutostartSettings() => _invoke<void>('openAutostart');

  @override
  Future<bool> notificationsAllowed() async => await _invoke<bool>('notificationsAllowed') ?? true;

  @override
  Future<void> openNotificationSettings() => _invoke<void>('openNotifications');

  @override
  Future<bool> canFullScreenIntent() async => await _invoke<bool>('canFullScreen') ?? true;

  @override
  Future<void> openFullScreenSettings() => _invoke<void>('openFullScreen');

  @override
  Future<bool> systemCallsSupported() async => await _invoke<bool>('systemCallsSupported') ?? false;

  @override
  Future<void> systemCallStart({required int id, required String number, String? name, required bool incoming}) =>
      _invoke<void>('systemCallStart', {'id': id, 'number': number, 'name': name, 'incoming': incoming});

  @override
  Future<void> systemCallState(int id, {required bool held}) =>
      _invoke<void>('systemCallState', {'id': id, 'held': held});

  @override
  Future<void> systemCallEnd(int id, SystemCallEnd reason) =>
      _invoke<void>('systemCallEnd', {'id': id, 'reason': reason.name});

  @override
  Future<void> systemCallRoute(int id, AudioKind kind) =>
      _invoke<void>('systemCallRoute', {'id': id, 'kind': kind.name});

  @override
  Future<String?> appIcon() => _invoke<String>('appIcon');

  @override
  Future<void> setAppIcon(String name) => _invoke<void>('setAppIcon', name);

  // Свой метод вместо пакета url_launcher: нужен один вызов, а адрес телефон ещё раз сверяет сам.
  @override
  Future<void> openUrl(String url) => _invoke<void>('openUrl', url);
}

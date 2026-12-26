import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/diagnostics/diagnostics_log.dart';
import '../core/storage/prefs_provider.dart';
import '../core/utils/quiet_console.dart';
import '../features/calls/state/call_log_bridge.dart';
import '../features/calls/state/call_notifications_bridge.dart';
import '../features/calls/state/system_calls_bridge.dart';
import '../features/calls/state/video_permission_bridge.dart';
import '../session/engine_provider.dart';
import '../session/push_sleep_controller.dart';
import 'links_bridge.dart';
import 'overrides.dart';
import 'touch_guard_bridge.dart';

/// Фоновая работа приложения: всё, что должно идти с самого запуска и независимо от экранов. На Android
/// код может работать и без окна — когда его разбудила фоновая служба, а приложение никто не открывал.
///
/// Список — здесь и только здесь, и он полный: всё, что должно работать само, названо в нём по имени.
/// Каждая строка — провайдер, который достаточно один раз начать слушать.
final backgroundWorkProvider = Provider<void>((ref) {
  // Движок звонков и связь с АТС: с этой строки приложение регистрируется на АТС, даже если окна нет.
  // Держим его здесь сами, а не надеемся, что его по цепочке разбудит одна из связок ниже: поменяй связки —
  // и приложение после запуска фоновой службой молча осталось бы без связи (это проверяет
  // test/app/background_work_test.dart: связки там выключены все, а связь есть). Запуск — единственное место
  // в app/, которому положено будить движок (это исключение записано в test/architecture_test.dart);
  // управлять им отсюда нельзя — только держать.
  ref.listen(engineProvider, (_, _) {});
  // Разрешила ли АТС видео — движку сразу, до первого входящего: звонок может прийти, когда окна ещё нет.
  ref.listen(videoPermissionProvider, (_, _) {});
  // Шторка и фоновая служба: «на связи», входящий, разговор; кнопки «Ответить» и «Завершить» в уведомлении.
  ref.listen(callNotificationsProvider, (_, _) {});
  // Сон в режиме «будить по звонку»: усыпляет и будит движок, сообщает АТС адрес для push. Держим его
  // здесь сами, а не надеемся, что его кто-то читает: связка уведомлений лишь смотрит, спит ли приложение.
  ref.listen(pushSleepProvider, (_, _) {});
  // История звонков и уведомление о пропущенных.
  ref.listen(callLogProvider, (_, _) {});
  // Пробный режим «Системные звонки»: пересказ звонков системе телефона.
  ref.listen(systemCallsProvider, (_, _) {});
  ref.listen(touchGuardProvider, (_, _) {});
  // Ссылки tel:, sip: и sado://, которыми приложение открыли снаружи.
  ref.listen(incomingLinksProvider, (_, _) {});
});

/// Собирает провайдеры приложения и запускает фоновую работу. [overrides] — подмены для тестов
/// (вместо телефона, АТС и защищённого хранилища).
ProviderContainer createAppContainer({required SharedPreferences prefs, List<Override> overrides = const []}) {
  final container = ProviderContainer(
    overrides: [prefsProvider.overrideWithValue(prefs), ...appOverrides, ...overrides],
  );
  container.listen(backgroundWorkProvider, (_, _) {});
  return container;
}

/// Общий перехват ошибок: всё, что никто не поймал, попадает в журнал сбоев ([diagnosticsLog]) — тип ошибки
/// и строка кода, без её текста (что можно писать в журнал — см. diagnostics_log.dart).
///
/// Прежнее поведение не меняется: после записи ошибка уходит прежнему обработчику. Для ошибок Flutter это
/// по умолчанию `FlutterError.presentError` — в отладке ошибка, как и раньше, печатается в консоль. Ошибки
/// вне Flutter (`PlatformDispatcher.onError`) остаются «не обработанными», если прежнего обработчика не было, —
/// и Flutter печатает их сам, как раньше. Но не в собранном приложении ([quiet]): Flutter напечатал бы в журнал
/// телефона полный текст ошибки, а в нём бывают номер и имя собеседника.
///
/// Возвращает функцию, которая ставит прежние обработчики на место: тестам нужно вернуть свои
/// (flutter_test проверяет, что `FlutterError.onError` после теста тот же). Приложение её не зовёт.
/// [log] — куда писать; по умолчанию — журнал приложения.
void Function() catchUnhandledErrors({DiagnosticsLog? log, bool quiet = quietConsole}) {
  final journal = log ?? diagnosticsLog;
  final previousFlutter = FlutterError.onError;
  final previousPlatform = PlatformDispatcher.instance.onError;
  FlutterError.onError = (details) {
    // details.library — постоянное имя части Flutter («widgets library»); текст ошибки и описание виджета
    // (details.context) не пишем: в них бывают номер и имя собеседника.
    journal.error('Flutter: ${details.library ?? 'без имени'}', details.exception, stack: details.stack);
    previousFlutter?.call(details);
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    journal.error('Dart: никем не пойманная ошибка', error, stack: stack);
    return (previousPlatform?.call(error, stack) ?? false) || quiet;
  };
  return () {
    FlutterError.onError = previousFlutter;
    PlatformDispatcher.instance.onError = previousPlatform;
  };
}

/// Всё, что нужно сделать до первого кадра. Возвращает готовые провайдеры приложения.
Future<ProviderContainer> bootstrap() async {
  // Первым делом — перехват ошибок: сбой при запуске тоже должен попасть в журнал.
  catchUnhandledErrors();
  // Ждать здесь можно только то, что отвечает и без окна: после перезагрузки телефона и обновления приложение
  // запускает фоновая служба. Просьбы к окну (SystemChrome) без него остаются без ответа навсегда — запуск завис бы.
  // Поэтому вертикальный экран закреплён не тут, а в AndroidManifest.xml (screenOrientation).
  // Настройки читаем до первого кадра, чтобы приложение сразу открылось в нужном стиле и на нужном языке.
  final prefs = await SharedPreferences.getInstance();
  return createAppContainer(prefs: prefs);
}

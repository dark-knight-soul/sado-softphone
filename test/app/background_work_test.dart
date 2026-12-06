// Список фоновой работы (app/bootstrap.dart): что приложение делает само, без единого окна — так бывает,
// когда его разбудила фоновая служба телефона. Тест про сон в режиме «будить по звонку», который тоже держит
// этот список, — в test/session/push_mode_test.dart («сон не зависит от связки уведомлений»).
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:sado/app/bootstrap.dart';
import 'package:sado/app/links_bridge.dart';
import 'package:sado/core/models/account.dart';
import 'package:sado/core/models/push_info.dart';
import 'package:sado/features/calls/state/call_log_bridge.dart';
import 'package:sado/features/calls/state/call_notifications_bridge.dart';
import 'package:sado/features/calls/state/system_calls_bridge.dart';
import 'package:sado/features/calls/state/video_permission_bridge.dart';
import 'package:sado/features/contacts/state/directory_client_provider.dart';
import 'package:sado/features/contacts/state/directory_data.dart';
import 'package:sado/platform/phone_providers.dart';
import 'package:sado/session/engine_factory_provider.dart';
import 'package:sado/session/password_store.dart';
import 'package:sado/session/push_sleep_controller.dart';
import 'package:sado/sip/models/link_status.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fakes.dart';
import '../support/pump_app.dart';
import '../support/spy_engine.dart';

/// Сон, который никогда не наступает и ни на что не смотрит: в этом тесте он только мешал бы.
class _NeverSleeps extends PushSleepController {
  @override
  bool build() => false;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('без окна и без единой связки приложение всё равно выходит на связь с АТС', () async {
    // Раньше движок поднимался лишь потому, что его по цепочке будили связки (уведомления читали
    // callProvider, тот — движок). Теперь движок назван в списке фоновой работы сам: связки здесь
    // выключены все до одной, а регистрация на АТС всё равно происходит.
    SharedPreferences.setMockInitialValues(realAccount);
    final prefs = await SharedPreferences.getInstance();
    final engine = SpyEngine();
    var created = 0;
    final container = createAppContainer(
      prefs: prefs,
      overrides: [
        passwordStoreProvider.overrideWithValue(MemoryPasswordStore('secret')),
        engineFactoryProvider.overrideWithValue((_) {
          created++;
          return engine;
        }),
        callKeeperProvider.overrideWithValue(RecordingKeeper()),
        directoryClientProvider.overrideWithValue(FakeDirectory()),
        // Все связки — пустышки: никто из них движок не читает.
        callNotificationsProvider.overrideWith((ref) {}),
        callLogProvider.overrideWith((ref) {}),
        systemCallsProvider.overrideWith((ref) {}),
        videoPermissionProvider.overrideWith((ref) {}),
        incomingLinksProvider.overrideWith((ref) {}),
        pushSleepProvider.overrideWith(_NeverSleeps.new),
      ],
    );
    addTearDown(container.dispose);

    // Подключение идёт в фоне: пароль читается из хранилища асинхронно.
    await pumpEventQueue();
    expect(created, 1, reason: 'движок создан, хотя его не читает ни один экран и ни одна связка');
    expect(engine.connectedWith, hasLength(1), reason: 'приложение подключилось к АТС');
    expect(engine.link.value.isOnline, isTrue);
  });

  test('без окна движок знает, разрешено ли видео, ещё до подключения к АТС и до первого входящего', () async {
    // Так бывает при запуске по push: окна нет, ни один экран не построен, а входящий вот-вот придёт.
    // Разрешение видео сообщает движку связка из списка фоновой работы (video_permission_bridge.dart);
    // возможности АТС — из справочника, сохранённого с прошлого запуска.
    SharedPreferences.setMockInitialValues({
      ...realAccount,
      'directory.known': 'sado.test',
      'directory.cache': jsonEncode({
        'for': 'sado.test|1003',
        'data': parseDirectory(
          jsonEncode({
            'self': '1003',
            'entries': const <Object>[],
            'features': {'video': 'vp8'},
          }),
          self: '1003',
        )!.toJson(),
      }),
    });
    final prefs = await SharedPreferences.getInstance();
    final engine = _VideoAtConnect();
    final container = createAppContainer(
      prefs: prefs,
      overrides: [
        passwordStoreProvider.overrideWithValue(MemoryPasswordStore('secret')),
        engineFactoryProvider.overrideWithValue((_) => engine),
        callKeeperProvider.overrideWithValue(RecordingKeeper()),
        directoryClientProvider.overrideWithValue(FakeDirectory()),
      ],
    );
    addTearDown(container.dispose);
    // Сразу, ещё до первой паузы: подключение к АТС идёт в фоне и звонок может прийти сразу за ним.
    expect(engine.videoAllowed, isTrue);

    await pumpEventQueue();
    expect(engine.videoAllowedAtConnect, [true], reason: 'к подключению к АТС разрешение уже было у движка');
    engine.simulateIncoming(number: '1002', video: true);
    expect(engine.call.value!.video, isTrue, reason: 'входящий с видео принят как видеозвонок');
  });
}

/// Имитация, которая запоминает, знала ли она о разрешении видео в момент подключения к АТС.
class _VideoAtConnect extends SpyEngine {
  final videoAllowedAtConnect = <bool>[];

  @override
  Future<LinkStatus> connect(Account account, String password, {bool keepTrying = false, PushInfo? push}) {
    videoAllowedAtConnect.add(videoAllowed);
    return super.connect(account, password, keepTrying: keepTrying, push: push);
  }
}

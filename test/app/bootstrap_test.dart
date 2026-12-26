// Запуск приложения без окна (app/bootstrap.dart): после перезагрузки телефона и после обновления приложение
// поднимает фоновая служба, а окна ещё нет.
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sado/app/bootstrap.dart';
import 'package:sado/core/storage/prefs_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  test('запуск не ждёт ответа окна: без окна Android на такие просьбы не отвечает никогда', () async {
    // Так ведёт себя Flutter на Android без окна: PlatformChannel.java получает просьбу (например, закрепить
    // поворот экрана) и молча выходит, не вызвав result. Стоит запуску дождаться такого ответа — приложение
    // не выйдет на связь, а открытое потом окно останется белым.
    final messenger = binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (_) => Completer<Object?>().future);
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    // bootstrap() ставит свой перехват ошибок — после теста возвращаем прежний.
    final flutterErrors = FlutterError.onError;
    final platformErrors = PlatformDispatcher.instance.onError;
    addTearDown(() {
      FlutterError.onError = flutterErrors;
      PlatformDispatcher.instance.onError = platformErrors;
    });
    SharedPreferences.setMockInitialValues({});

    final container = await bootstrap().timeout(
      const Duration(seconds: 5),
      onTimeout: () => fail('bootstrap() ждёт ответа, которого без окна не будет'),
    );
    addTearDown(container.dispose);
    // Запуск дошёл до конца: настройки прочитаны и подставлены (в пустом контейнере prefsProvider бросает ошибку).
    expect(container.read(prefsProvider), isNotNull);
  });

  group('AndroidManifest.xml', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    String tag(String kind, String name) =>
        RegExp('<$kind\\s[^>]*android:name="$name"[^>]*>').firstMatch(manifest)?.group(0) ?? '';

    test('окно закреплено вертикально здесь: из bootstrap() этого не сделать, пока окна нет', () {
      expect(tag('activity', '.MainActivity'), contains('android:screenOrientation="portrait"'));
    });

    test('автозапуск закрыт для чужих приложений: иначе они могли бы подделать включение телефона', () {
      expect(tag('receiver', '.BootReceiver'), contains('android:exported="false"'));
    });

    test('автозапуск срабатывает после включения телефона и после обновления приложения', () {
      final receiver = manifest.split(tag('receiver', '.BootReceiver')).last.split('</receiver>').first;
      expect(receiver, contains('android.intent.action.BOOT_COMPLETED'));
      expect(receiver, contains('android.intent.action.MY_PACKAGE_REPLACED'));
      expect(tag('uses-permission', 'android.permission.RECEIVE_BOOT_COMPLETED'), isNotEmpty);
    });
  });
}

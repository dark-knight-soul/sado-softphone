import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'android_call_keeper.dart';
import 'call_keeper.dart';
import 'noop_call_keeper.dart';

// Чем выполнена связь с телефоном: на Android — каналами к Kotlin, в остальных местах — «ничего нет».
// Решается только здесь, а для адресной книги, у которой свой канал, — в phone_book_provider.dart: только эти два
// файла подключают Android-реализации (test/architecture_test.dart).
//
// Узкие провайдеры — каждый в своём файле рядом с договором: callServiceProvider (call_service_provider.dart),
// phoneCallSystemProvider, phonePushProvider, phoneLinksProvider, phoneSettingsProvider, phoneWindowProvider. Так экран подключает
// только то, что ему нужно, и по строке `import` видно, зачем ему телефон.

/// Связь с телефоном целиком — одна на всё приложение. В тестах подменяется подделкой, которая записывает,
/// о чём её просили.
///
/// В коде приложения его не читают: каждому нужен один из узких провайдеров, чтобы по строке было
/// видно, зачем экрану или контроллеру телефон (за этим следит test/architecture_test.dart).
final callKeeperProvider = Provider<CallKeeper>(
  (ref) => !kIsWeb && defaultTargetPlatform == TargetPlatform.android ? AndroidCallKeeper() : NoopCallKeeper(),
);

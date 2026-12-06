import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'android_phone_book.dart';
import 'noop_phone_book.dart';
import 'phone_book.dart';

/// Адресная книга телефона: на Android — свой канал к Kotlin, в остальных местах (браузер) — «ничего нет»:
/// разрешения нет, список пуст. Связь со «сторожем» телефона (`callKeeperProvider`) ей не нужна, поэтому
/// провайдер лежит в своём файле рядом с договором и сам выбирает, чем договор выполнен. В тестах
/// подменяется подделкой.
final phoneBookProvider = Provider<PhoneBook>(
  (ref) => !kIsWeb && defaultTargetPlatform == TargetPlatform.android ? AndroidPhoneBook() : NoopPhoneBook(),
);

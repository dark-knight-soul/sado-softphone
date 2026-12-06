import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../core/diagnostics/diagnostics_log.dart';
import '../core/models/contact.dart';
import 'phone_book.dart';

/// Адресная книга на Android: свой канал `uz.sado.app/contacts`.
/// Имена методов — общие с Kotlin (PhoneContacts.kt); сверяет их test/platform/channel_contract_test.dart.
class AndroidPhoneBook extends PhoneBook {
  static const _channel = MethodChannel('uz.sado.app/contacts');

  /// Сбой телефона не должен ронять приложение: просто считаем, что контактов нет. Но и не молчим о нём.
  Future<T?> _invoke<T>(String method) async {
    try {
      return await _channel.invokeMethod<T>(method);
    } on PlatformException catch (e, stack) {
      // Текст ошибки (e.message) — только в отладочную консоль: его составляет Kotlin, и в журнал сбоев он не идёт.
      _report('«$method»: телефон ответил ошибкой ${e.code}', error: e, stack: stack, debugDetails: e.message);
      return null;
    } on MissingPluginException catch (e, stack) {
      // Класс создаётся только на Android (phone_book_provider.dart), а там «метод не найден» — это всегда
      // ошибка договора с Kotlin: опечатка в имени метода или канала с одной из сторон.
      _report(
        '«$method»: Kotlin такого метода не знает — имя метода или канала разошлось с PhoneContacts.kt',
        error: e,
        stack: stack,
      );
      return null;
    }
  }

  /// Сообщает о сбое на границе с Kotlin: всегда — в журнал сбоев (core/diagnostics), в отладке — ещё и
  /// в консоль, вместе с [debugDetails]. Запись, а не `assert(false)`: в `flutter test` платформа по умолчанию —
  /// Android, и тесты, которые не подменяют адресную книгу, работают без канала вовсе — падать им не из-за
  /// чего (так же в android_call_keeper.dart).
  static void _report(String message, {required Object error, StackTrace? stack, String? debugDetails}) {
    // Место — по имени класса: имя канала похоже на адрес сервера, и журнал его вычистил бы.
    diagnosticsLog.error('AndroidPhoneBook', error, stack: stack, text: message);
    if (kDebugMode) {
      debugPrint('SADO, канал ${_channel.name}: $message${debugDetails == null ? '' : ' ($debugDetails)'}');
    }
  }

  @override
  Future<bool> granted() async => await _invoke<bool>('granted') ?? false;

  @override
  Future<bool> request() async => await _invoke<bool>('request') ?? false;

  @override
  Future<List<Contact>> list() async {
    final raw = await _invoke<List<Object?>>('list') ?? const [];
    return [
      for (final item in raw)
        if (item is Map && item['number'] is String && (item['number'] as String).trim().isNotEmpty)
          Contact(name: (item['name'] as String?) ?? '', number: (item['number'] as String).trim()),
    ];
  }
}

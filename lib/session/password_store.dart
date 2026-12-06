import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Где лежит пароль от номера. Отдельный класс, чтобы в тестах подменять хранилище на память.
abstract class PasswordStore {
  Future<String?> read();

  Future<void> write(String password);

  Future<void> clear();
}

/// Защищённое хранилище телефона: на Android пароль шифруется ключом из Keystore,
/// который не покидает устройство. В обычные настройки приложения пароль не попадает.
class SecurePasswordStore implements PasswordStore {
  const SecurePasswordStore();

  static const _key = 'account.password';
  static const _storage = FlutterSecureStorage();

  @override
  Future<String?> read() => _storage.read(key: _key);

  @override
  Future<void> write(String password) => _storage.write(key: _key, value: password);

  @override
  Future<void> clear() => _storage.delete(key: _key);
}

/// Пароль демонстрации (учётная запись без АТС): его нет. Читается пустой, а записать и стереть нечего —
/// на телефон ничего не пишется. Подставляет его session/account_phone.dart, по учётной записи.
class DemoPasswordStore implements PasswordStore {
  const DemoPasswordStore();

  @override
  Future<String?> read() async => '';

  @override
  Future<void> write(String password) async {}

  @override
  Future<void> clear() async {}
}

/// Защищённое хранилище телефона. Какое хранилище у учётной записи (у демонстрации — [DemoPasswordStore]),
/// решает `passwordStoreForProvider` в account_phone.dart; напрямую это хранилище нужно только выходу —
/// стереть пароль с телефона — и тестам, которые подменяют его памятью.
final passwordStoreProvider = Provider<PasswordStore>((ref) => const SecurePasswordStore());

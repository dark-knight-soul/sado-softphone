import 'package:shared_preferences/shared_preferences.dart';

/// Хранилище настроек, которое не даёт записать ключ [brokenWrite] или стереть ключ [brokenRemove] (как сбой
/// записи на телефоне), а всё остальное передаёт настоящему. Для тестов входа и выхода.
class BrokenPrefs implements SharedPreferences {
  BrokenPrefs(this._real, {this.brokenWrite, this.brokenRemove});

  final SharedPreferences _real;
  final String? brokenWrite;
  final String? brokenRemove;

  Future<bool> _write(String key, Future<bool> Function() write) =>
      key == brokenWrite ? Future.error(StateError('настройки не записались')) : write();

  @override
  Set<String> getKeys() => _real.getKeys();
  @override
  Object? get(String key) => _real.get(key);
  @override
  bool? getBool(String key) => _real.getBool(key);
  @override
  int? getInt(String key) => _real.getInt(key);
  @override
  double? getDouble(String key) => _real.getDouble(key);
  @override
  String? getString(String key) => _real.getString(key);
  @override
  bool containsKey(String key) => _real.containsKey(key);
  @override
  List<String>? getStringList(String key) => _real.getStringList(key);
  @override
  Future<bool> setBool(String key, bool value) => _write(key, () => _real.setBool(key, value));
  @override
  Future<bool> setInt(String key, int value) => _write(key, () => _real.setInt(key, value));
  @override
  Future<bool> setDouble(String key, double value) => _write(key, () => _real.setDouble(key, value));
  @override
  Future<bool> setString(String key, String value) => _write(key, () => _real.setString(key, value));
  @override
  Future<bool> setStringList(String key, List<String> value) => _write(key, () => _real.setStringList(key, value));
  @override
  Future<bool> remove(String key) =>
      key == brokenRemove ? Future.error(StateError('настройки не стёрлись')) : _real.remove(key);
  // Устаревший и пустой у самой библиотеки: всегда «да».
  @override
  @Deprecated('как у SharedPreferences')
  Future<bool> commit() async => true;
  @override
  Future<bool> clear() => _real.clear();
  @override
  Future<void> reload() => _real.reload();
}

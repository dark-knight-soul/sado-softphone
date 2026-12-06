import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Стирает с телефона личные данные одной возможности приложения (например, историю звонков).
typedef AccountDataEraser = Future<void> Function(SharedPreferences prefs);

/// Что стереть с телефона при выходе из учётной записи, по порядку.
///
/// Этот слой не знает, какие возможности есть в приложении и что они хранят, поэтому список собирает
/// сборка приложения (`appOverrides` в `app/overrides.dart`), а контейнеру провайдеров его передаёт
/// `createAppContainer` — так же, как хранилище настроек.
/// Забыть его нельзя: без подмены выход из учётной записи завершится ошибкой, а не оставит данные молча.
final accountDataErasersProvider = Provider<List<AccountDataEraser>>(
  (ref) => throw UnimplementedError(
    'accountDataErasersProvider не задан: контейнеру провайдеров нужно передать appOverrides (см. app/overrides.dart)',
  ),
);

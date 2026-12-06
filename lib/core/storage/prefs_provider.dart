import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Хранилище настроек на телефоне. Настоящее подставляет `createAppContainer` (`app/bootstrap.dart`):
/// оно читается с диска до первого кадра, поэтому готовым значением провайдера быть не может.
final prefsProvider = Provider<SharedPreferences>(
  (ref) => throw UnimplementedError(
    'prefsProvider не задан: контейнер провайдеров нужно создавать через createAppContainer (app/bootstrap.dart)',
  ),
);

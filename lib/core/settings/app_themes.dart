import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/sado_icons.dart';
import '../theme/styles.dart';
import 'settings_controller.dart';

/// Готовые темы приложения: светлая и тёмная. Какая из них сейчас на экране, решает `MaterialApp`
/// по настройке «Тема» и теме телефона.
@immutable
class AppThemes {
  const AppThemes({required this.light, required this.dark});

  final ThemeData light;
  final ThemeData dark;
}

/// Темы для выбранных в настройках стиля оформления и набора значков.
///
/// Собираются заново, только когда меняется стиль или набор значков — больше тема ни от чего не зависит.
/// Остальные настройки («Не беспокоить», язык, способ ответа…) отдают те же самые объекты тем, поэтому
/// приложение из-за них не перекрашивается и не запускает плавную смену темы.
final appThemesProvider = Provider<AppThemes>((ref) {
  final spec = styleSpecOf(ref.watch(settingsProvider.select((v) => v.styleId)));
  final icons = SadoIcons.byId(ref.watch(settingsProvider.select((v) => v.iconSet)));
  return AppThemes(light: buildTheme(spec, Brightness.light, icons), dark: buildTheme(spec, Brightness.dark, icons));
});

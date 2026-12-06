// Тема приложения: её пересобирают только стиль и набор значков; остальные настройки приложение не трогают.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sado/app/app.dart';
import 'package:sado/core/settings/app_themes.dart';
import 'package:sado/core/settings/settings_controller.dart';
import 'package:sado/core/theme/sado_style.dart';
import 'package:sado/core/theme/style_ids.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/pump_app.dart';

MaterialApp _app(WidgetTester tester) => tester.widget<MaterialApp>(find.byType(MaterialApp));

/// Сколько раз перестроился корень приложения, пока выполнялось [action].
Future<int> _appRebuildsDuring(WidgetTester tester, Future<void> Function() action) async {
  var count = 0;
  debugOnRebuildDirtyWidget = (element, builtOnce) {
    if (element.widget is SadoApp) count++;
  };
  try {
    await action();
  } finally {
    debugOnRebuildDirtyWidget = null;
  }
  return count;
}

void main() {
  testWidgets('«Не беспокоить» и способ ответа не создают новую тему и не перестраивают приложение', (tester) async {
    await pumpApp(tester, saved: demoAccount);
    final settings = containerOf(tester).read(settingsProvider.notifier);
    final before = _app(tester);
    final themes = containerOf(tester).read(appThemesProvider);

    final rebuilds = await _appRebuildsDuring(tester, () async {
      settings.setDnd(true);
      await tester.pump();
      settings.setAnswerMode(AnswerMode.swipe);
      await tester.pump();
      settings.setPhoneContacts(true);
      await tester.pumpAndSettle();
    });

    expect(containerOf(tester).read(settingsProvider).dnd, isTrue);
    expect(rebuilds, 0, reason: 'корень приложения не перестраивался');
    final after = _app(tester);
    expect(identical(after, before), isTrue, reason: 'MaterialApp тот же самый');
    expect(identical(after.theme, before.theme), isTrue);
    expect(identical(after.darkTheme, before.darkTheme), isTrue);
    expect(identical(containerOf(tester).read(appThemesProvider), themes), isTrue);
    expect(identical(before.theme, themes.light), isTrue);
    expect(identical(before.darkTheme, themes.dark), isTrue);
  });

  testWidgets('светлая / тёмная и язык перестраивают приложение, но темы остаются теми же объектами', (tester) async {
    await pumpApp(tester, saved: demoAccount);
    final settings = containerOf(tester).read(settingsProvider.notifier);
    final before = _app(tester);

    settings.setThemeMode(AppThemeMode.dark);
    await tester.pumpAndSettle();
    expect(_app(tester).themeMode, ThemeMode.dark);
    expect(identical(_app(tester).theme, before.theme), isTrue);
    expect(identical(_app(tester).darkTheme, before.darkTheme), isTrue);

    settings.setLang('en');
    await tester.pumpAndSettle();
    expect(_app(tester).locale, const Locale('en'));
    expect(identical(_app(tester).theme, before.theme), isTrue);
  });

  testWidgets('тема, сохранённая до замены ThemeMode на AppThemeMode, читается и сохраняется как раньше', (
    tester,
  ) async {
    // В настройках лежит имя значения. Имена у AppThemeMode те же, что у ThemeMode из Material, — иначе выбор,
    // сохранённый прежней версией приложения, потерялся бы.
    expect([for (final mode in AppThemeMode.values) mode.name], [for (final mode in ThemeMode.values) mode.name]);
    await pumpApp(tester, saved: {...demoAccount, 'themeMode': 'dark'});
    expect(containerOf(tester).read(settingsProvider).themeMode, AppThemeMode.dark);
    expect(_app(tester).themeMode, ThemeMode.dark);

    containerOf(tester).read(settingsProvider.notifier).setThemeMode(AppThemeMode.light);
    await tester.pumpAndSettle();
    expect(_app(tester).themeMode, ThemeMode.light);
    expect((await SharedPreferences.getInstance()).getString('themeMode'), 'light');
  });

  testWidgets('стиль и набор значков дают новые темы', (tester) async {
    await pumpApp(tester, saved: demoAccount);
    final settings = containerOf(tester).read(settingsProvider.notifier);
    final emerald = _app(tester).theme!;

    settings.setStyle(SadoStyleId.night);
    await tester.pumpAndSettle();
    final night = _app(tester).theme!;
    expect(identical(night, emerald), isFalse);
    expect(night.extension<SadoStyle>()!.spec.id, SadoStyleId.night);

    settings.setIconSet(IconSetId.filled);
    await tester.pumpAndSettle();
    expect(identical(_app(tester).theme, night), isFalse);
  });
}

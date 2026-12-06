// Помощник для тестов отдельных виджетов: ставит виджет на экран с темой стиля и русскими надписями,
// без всего приложения.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sado/core/l10n/strings.dart';
import 'package:sado/core/theme/style_ids.dart';
import 'package:sado/core/theme/styles.dart';

/// Показывает [child] посередине пустого экрана в заданном стиле оформления.
Future<void> pumpWidgetIn(WidgetTester tester, Widget child, {SadoStyleId style = SadoStyleId.emerald}) {
  return tester.pumpWidget(
    MaterialApp(
      // Свой ключ на каждый стиль: иначе при смене стиля тема менялась бы плавно, и тест видел бы старую.
      key: ValueKey(style),
      theme: buildTheme(styleSpecOf(style), Brightness.light),
      locale: const Locale('ru'),
      supportedLocales: S.supportedLocales,
      localizationsDelegates: const [S.delegate, ...GlobalMaterialLocalizations.delegates],
      home: Scaffold(body: Center(child: child)),
    ),
  );
}

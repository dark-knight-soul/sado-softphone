// Строка связи над набором номера («1003 · нет связи», «ошибка входа», «не беспокоить»): на узком экране,
// на любом из языков и с крупным шрифтом она помещается — обрезается многоточием, а не вылезает за край.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sado/core/l10n/strings.dart';
import 'package:sado/core/models/account.dart';
import 'package:sado/core/storage/prefs_provider.dart';
import 'package:sado/core/theme/style_ids.dart';
import 'package:sado/core/theme/styles.dart';
import 'package:sado/features/dialer/ui/widgets/link_status_line.dart';
import 'package:sado/session/link_controller.dart';
import 'package:sado/session/session_controller.dart';
import 'package:sado/sip/models/link_status.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Длинный номер — самый тесный случай.
const _account = Account(server: 'sado.test', number: '+998901234567');

class _SignedIn extends SessionController {
  @override
  Account? build() => _account;
}

class _FixedLink extends LinkController {
  _FixedLink(this.status);

  final LinkStatus status;

  @override
  LinkStatus build() => status;
}

/// Строка связи в состоянии [status] (с «не беспокоить», если [dnd]) — отдельно от остального приложения.
Future<void> _pumpLine(WidgetTester tester, LinkStatus status, {bool dnd = false, Key? key}) async {
  SharedPreferences.setMockInitialValues({'dnd': dnd});
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      key: key,
      overrides: [
        prefsProvider.overrideWithValue(prefs),
        sessionProvider.overrideWith(_SignedIn.new),
        linkProvider.overrideWith(() => _FixedLink(status)),
      ],
      child: MaterialApp(
        theme: buildTheme(styleSpecOf(SadoStyleId.emerald), Brightness.light),
        locale: const Locale('ru'),
        supportedLocales: S.supportedLocales,
        localizationsDelegates: const [S.delegate, ...GlobalMaterialLocalizations.delegates],
        home: const Scaffold(body: Center(child: LinkStatusLine())),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('состояние связи озвучка сообщает сама (liveRegion), и только текст состояния', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pumpLine(tester, LinkStatus.online, key: const ValueKey('на связи'));
    final online = tester.widget<Text>(find.byKey(const Key('dialer.link'))).data!;
    expect(tester.getSemantics(find.byKey(const Key('dialer.link'))), isSemantics(label: online, isLiveRegion: true));

    // Связь пропала: в элементе новый текст — его озвучка и прочтёт. Ни секунд, ни счётчика попыток в нём нет
    // (только номер и состояние): пока связи нет, текст не меняется, и озвучка не повторяет его снова и снова.
    await _pumpLine(tester, const LinkStatus(LinkState.failed, LinkError.network), key: const ValueKey('нет связи'));
    final offline = tester.widget<Text>(find.byKey(const Key('dialer.link'))).data!;
    expect(offline, isNot(online));
    expect(offline, S.of(tester.element(find.byType(LinkStatusLine))).linkOffline(_account.number));
    expect(tester.getSemantics(find.byKey(const Key('dialer.link'))), isSemantics(label: offline, isLiveRegion: true));
    semantics.dispose();
  });

  const cases = {
    'нет связи': (LinkStatus(LinkState.failed, LinkError.network), false),
    'ошибка входа': (LinkStatus(LinkState.failed, LinkError.auth), false),
    'не беспокоить': (LinkStatus.online, true),
  };

  for (final code in S.languageNames.keys) {
    testWidgets('язык $code: строки связи помещаются на узком экране с крупным шрифтом', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      for (final MapEntry(key: name, value: (status, dnd)) in cases.entries) {
        SharedPreferences.setMockInitialValues({'dnd': dnd});
        final prefs = await SharedPreferences.getInstance();
        await tester.pumpWidget(
          ProviderScope(
            // Свой ключ на каждый случай: иначе провайдеры остались бы от прошлого.
            key: ValueKey('$code $name'),
            overrides: [
              prefsProvider.overrideWithValue(prefs),
              sessionProvider.overrideWith(_SignedIn.new),
              linkProvider.overrideWith(() => _FixedLink(status)),
            ],
            child: MaterialApp(
              theme: buildTheme(styleSpecOf(SadoStyleId.emerald), Brightness.light),
              locale: Locale(code),
              supportedLocales: S.supportedLocales,
              localizationsDelegates: const [S.delegate, ...GlobalMaterialLocalizations.delegates],
              // Ширина строки на экране 320 точек за вычетом полей набора — и с запасом.
              home: const Scaffold(
                body: Center(child: SizedBox(width: 240, child: LinkStatusLine())),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull, reason: '$code, $name');
        final text = tester.widget<Text>(find.byKey(const Key('dialer.link'))).data!;
        expect(text, contains(_account.number), reason: '$code, $name: номер в строке есть');
        expect(tester.getRect(find.byKey(const Key('dialer.link'))).width, lessThanOrEqualTo(240));
      }
    });
  }
}

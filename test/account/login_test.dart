// Вход и выход: экран входа, сохранённая учётная запись, что остаётся на телефоне после выхода.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sado/core/l10n/strings.dart';
import 'package:sado/sip/models/link_status.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/actions.dart';
import '../support/fakes.dart';
import '../support/pump_app.dart';

void main() {
  testWidgets('экран входа предупреждает о незашифрованном адресе ws://', (tester) async {
    await pumpApp(tester, saved: {'lang': 'ru'});
    expect(find.byKey(const Key('login.insecure')), findsNothing);
    await tester.enterText(find.byKey(const Key('login.server')), 'ws://192.0.2.10:5066');
    await tester.pump();
    expect(find.byKey(const Key('login.insecure')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('login.server')), 'wss://pbx.example.com/ws');
    await tester.pump();
    expect(find.byKey(const Key('login.insecure')), findsNothing);
    await tester.enterText(find.byKey(const Key('login.server')), 'pbx.example.com');
    await tester.pump();
    expect(find.byKey(const Key('login.insecure')), findsNothing);
  });

  testWidgets('вход: пустые поля не пускают; успешный вход прячет пароль в защищённое хранилище', (tester) async {
    final app = await pumpApp(tester, saved: {'lang': 'ru'});
    expect(find.text('Телефон вашей компании'), findsOneWidget);

    await tester.tap(find.byKey(const Key('login.submit')));
    await tester.pumpAndSettle();
    expect(find.text('Заполните поле'), findsNWidgets(3));

    await tester.enterText(find.byKey(const Key('login.server')), 'sado.test');
    await tester.enterText(find.byKey(const Key('login.number')), '1003');
    await tester.enterText(find.byKey(const Key('login.password')), 'secret');
    await tester.tap(find.byKey(const Key('login.submit')));
    await tester.pumpAndSettle();

    expect(find.text('1003 · на связи'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('account.number'), '1003');
    expect(app.passwords.value, 'secret');
    // В обычные настройки пароль не пишется.
    expect(prefs.getKeys().any((k) => prefs.get(k) == 'secret'), isFalse);
  });

  testWidgets('вход: при неверном пароле остаёмся на экране входа и видим причину', (tester) async {
    final app = await pumpApp(
      tester,
      saved: {'lang': 'ru'},
      engine: (_) => FixedLinkEngine(const LinkStatus(LinkState.failed, LinkError.auth)),
    );
    await tester.enterText(find.byKey(const Key('login.server')), 'sado.test');
    await tester.enterText(find.byKey(const Key('login.number')), '1003');
    await tester.enterText(find.byKey(const Key('login.password')), 'wrong');
    await tester.tap(find.byKey(const Key('login.submit')));
    await tester.pumpAndSettle();

    expect(find.text('Неверный номер или пароль'), findsOneWidget);
    expect(find.byKey(const Key('login.submit')), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('account.number'), isNull);
    expect(app.passwords.value, isNull);
  });

  testWidgets('вход: причину отказа программа чтения с экрана произносит сама («живая область»)', (tester) async {
    await pumpApp(
      tester,
      saved: {'lang': 'ru'},
      engine: (_) => FixedLinkEngine(const LinkStatus(LinkState.failed, LinkError.network)),
    );
    await tester.enterText(find.byKey(const Key('login.server')), 'sado.test');
    await tester.enterText(find.byKey(const Key('login.number')), '1003');
    await tester.enterText(find.byKey(const Key('login.password')), 'secret');
    await tester.tap(find.byKey(const Key('login.submit')));
    await tester.pumpAndSettle();

    final error = tester.widget<Text>(find.byKey(const Key('login.error'))).data!;
    // Своя ячейка озвучки только с причиной: соседние надписи не зачитываются заново вместе с ней.
    expect(tester.getSemantics(find.byKey(const Key('login.error'))), isSemantics(label: error, isLiveRegion: true));
    expect(tester.getSemantics(find.text('Телефон вашей компании')), isSemantics(isLiveRegion: false));
  });

  testWidgets('вход: кнопка «Посмотреть без сервера» открывает демонстрацию', (tester) async {
    await pumpApp(tester, saved: {'lang': 'ru'});
    await tester.ensureVisible(find.byKey(const Key('login.demo')));
    await tester.tap(find.byKey(const Key('login.demo')));
    await tester.pumpAndSettle();
    expect(find.text('1003 · на связи'), findsOneWidget);
    await tester.tap(find.byKey(tabKey(AppTab.contacts)));
    await tester.pumpAndSettle();
    expect(find.text('Азиз Каримов'), findsOneWidget);
  });

  testWidgets('сохранённая учётная запись: при запуске подключается сама; без пароля — просит войти', (tester) async {
    await pumpApp(tester, saved: realAccount, savedPassword: 'secret');
    expect(find.text('1003 · на связи'), findsOneWidget);

    await pumpApp(tester, saved: realAccount);
    expect(find.byKey(const Key('login.submit')), findsOneWidget);
  });

  testWidgets('выход стирает учётную запись, пароль и историю', (tester) async {
    final app = await pumpApp(
      tester,
      saved: {...realAccount, 'history': '[{"number":"1002","kind":"outgoing","seconds":5,"at":1}]'},
      savedPassword: 'secret',
    );
    await tester.tap(find.byKey(tabKey(AppTab.more)));
    await tester.pumpAndSettle();
    // Кнопка выхода ниже по списку — сначала докручиваем до неё.
    await revealSetting(tester, find.byKey(const Key('settings.signOut')));
    await tester.tap(find.byKey(const Key('settings.signOut')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('login.submit')), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('account.number'), isNull);
    expect(prefs.getString('history'), isNull);
    expect(app.passwords.value, isNull);
  });

  testWidgets('экран входа помещается на маленьком телефоне на всех языках', (tester) async {
    for (final lang in S.languageNames.keys) {
      await pumpApp(tester, saved: {'lang': lang}, size: const Size(320, 568));
      expect(tester.takeException(), isNull, reason: 'язык $lang');
      expect(find.byKey(const Key('login.demo')), findsOneWidget);
    }
  });
}

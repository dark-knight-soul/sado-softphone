// Работа в фоне: что приложение просит у телефона (служба, уведомления, экран у уха) и как выполняет кнопки уведомления.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sado/core/l10n/strings.dart';
import 'package:sado/core/settings/settings_controller.dart';
import 'package:sado/session/session_controller.dart';
import 'package:sado/sip/models/link_status.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/actions.dart';
import '../support/fakes.dart';
import '../support/pump_app.dart';

void main() {
  testWidgets('в фоне: режим ожидания «на связи», уведомление о разговоре и возврат в ожидание', (tester) async {
    final app = await pumpApp(tester, saved: realAccount, savedPassword: 'secret');
    // Вошли — приложение сразу встаёт в режим ожидания и остаётся на связи в фоне.
    expect(app.keeper.log.last, 'standby: 1003 · на связи');

    for (final d in '1002'.split('')) {
      await tester.tap(find.byKey(Key('key.$d')));
    }
    await tester.tap(find.byKey(const Key('dialer.call')));
    await tester.pump(const Duration(milliseconds: 300));
    // Пошёл вызов: уведомление с «Завершить», экран у уха гаснет, окно разрешено поверх блокировки.
    expect(app.keeper.log.sublist(app.keeper.log.length - 3), [
      'show: 1002 | Вызов… | Завершить',
      'proximity: true',
      'lock: true',
    ]);

    await waitForDemoAnswer(tester);
    expect(app.keeper.log.last, 'show: 1002 | Идёт разговор | Завершить');

    // Громкая связь: телефон лежит на столе, экран гасить не нужно.
    await tester.tap(find.byKey(const Key('call.speaker')));
    await tester.pump();
    expect(app.keeper.log.last, 'proximity: false');
    await tester.tap(find.byKey(const Key('call.speaker')));
    await tester.pump();
    expect(app.keeper.log.last, 'proximity: true');

    await tester.tap(find.byKey(const Key('call.hold')));
    await tester.pump();
    expect(app.keeper.log.last, 'show: 1002 | На удержании | Завершить');

    // Отключение микрофона уведомление не трогает — лишний раз телефон не дёргаем.
    final before = app.keeper.log.length;
    await tester.tap(find.byKey(const Key('call.mute')));
    await tester.pump();
    expect(app.keeper.log.length, before);

    // «Завершить» в уведомлении завершает звонок так же, как красная кнопка; служба возвращается в ожидание.
    app.keeper.onHangUp.emit(null);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('call.hangup')), findsNothing);
    expect(app.keeper.log.sublist(app.keeper.log.length - 3), [
      'standby: 1003 · на связи',
      'proximity: false',
      'lock: false',
    ]);
    expect(app.keeper.log.contains('hide'), isFalse);
  });

  testWidgets('в фоне: входящий звонит на весь экран, «Ответить» в уведомлении начинает разговор', (tester) async {
    final app = await pumpApp(tester, saved: realAccount, savedPassword: 'secret');

    await ringIn(tester);
    expect(app.keeper.log.contains('ring: 1002 · Азиз Каримов | Входящий звонок | Принять | Отклонить'), isTrue);
    // При входящем экран у уха не гасим — на него нужно смотреть.
    expect(app.keeper.log.contains('proximity: true'), isFalse);
    expect(app.keeper.log.last, 'lock: true');

    app.keeper.onAccept.emit(null);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('call.hangup')), findsOneWidget);
    expect(app.keeper.log.contains('show: 1002 · Азиз Каримов | Идёт разговор | Завершить'), isTrue);

    await tester.tap(find.byKey(const Key('call.hangup')));
    await tester.pumpAndSettle();
    expect(app.keeper.log.contains('standby: 1003 · на связи'), isTrue);
  });

  testWidgets('сменили язык в настройках, пока звонит входящий, — уведомление переписывается на новом языке', (
    tester,
  ) async {
    final app = await pumpApp(tester, saved: realAccount, savedPassword: 'secret');
    await ringIn(tester);
    expect(app.keeper.log.last, isNot(startsWith('ring:')), reason: 'после уведомления — ещё «поверх блокировки»');
    expect(app.keeper.log, contains('ring: 1002 · Азиз Каримов | Входящий звонок | Принять | Отклонить'));

    containerOf(tester).read(settingsProvider.notifier).setLang('en');
    await tester.pump();
    final en = S.byCode('en');
    expect(app.keeper.log.last, 'ring: 1002 · Азиз Каримов | ${en.incomingCall} | ${en.accept} | ${en.decline}');
  });

  testWidgets('язык не выбран, в телефоне его сменили — уведомление переходит на новый язык', (tester) async {
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    tester.platformDispatcher.localeTestValue = const Locale('en');
    tester.platformDispatcher.localesTestValue = const [Locale('en')];
    final app = await pumpApp(tester, saved: {...realAccount}..remove('lang'), savedPassword: 'secret');
    expect(app.keeper.log.last, 'standby: ${S.byCode('en').online('1003')}');

    tester.platformDispatcher.localeTestValue = const Locale('ru');
    tester.platformDispatcher.localesTestValue = const [Locale('ru')];
    await tester.pump();
    expect(app.keeper.log.last, 'standby: 1003 · на связи');

    // Во время входящего — так же.
    await ringIn(tester);
    tester.platformDispatcher.localeTestValue = const Locale('uz');
    tester.platformDispatcher.localesTestValue = const [Locale('uz')];
    await tester.pump();
    final uz = S.byCode('uz');
    expect(app.keeper.log, contains('ring: 1002 · Азиз Каримов | ${uz.incomingCall} | ${uz.accept} | ${uz.decline}'));
  });

  testWidgets('в фоне: настройку можно выключить — служба останавливается; ограничение батареи снимается кнопкой', (
    tester,
  ) async {
    final app = await pumpApp(tester, saved: realAccount, savedPassword: 'secret');
    await tester.tap(find.byKey(tabKey(AppTab.more)));
    await tester.pumpAndSettle();

    await revealSetting(tester, find.byKey(const Key('settings.battery')));
    await tester.tap(find.byKey(const Key('settings.battery')));
    await tester.pump();
    expect(app.keeper.log.last, 'askBattery');

    await tester.tap(find.text('Не принимать'));
    await tester.pumpAndSettle();
    expect(app.keeper.log.last, 'hide');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('backgroundLink'), isFalse);
    // Кнопка про батарею без фоновой работы не нужна.
    expect(find.byKey(const Key('settings.battery')), findsNothing);

    await tester.tap(find.text('Принимать'));
    await tester.pumpAndSettle();
    expect(app.keeper.log.last, 'standby: 1003 · на связи');
  });

  testWidgets('в фоне: нет связи — уведомление говорит об этом; в демонстрации служба не запускается', (tester) async {
    var app = await pumpApp(
      tester,
      saved: realAccount,
      savedPassword: 'secret',
      engine: (_) => FixedLinkEngine(const LinkStatus(LinkState.failed, LinkError.network)),
    );
    expect(app.keeper.log.last, 'standby: 1003 · нет связи');

    app = await pumpApp(tester, saved: demoAccount);
    // Служба не запускается; единственное, что делает приложение, — останавливает её на случай,
    // если её подняла перезагрузка телефона.
    expect(app.keeper.log, ['hide']);
    await callAndAnswer(tester, '5');
    expect(app.keeper.log.any((e) => e.startsWith('show:')), isTrue);
    await tester.tap(find.byKey(const Key('call.hangup')));
    await tester.pumpAndSettle();
    // В демонстрации после звонка служба останавливается совсем (первая остановка — при запуске, см. выше).
    expect(app.keeper.log.where((e) => e == 'hide').length, 2);
  });

  testWidgets('выход посреди звонка убирает уведомление', (tester) async {
    final app = await pumpApp(tester, saved: realAccount, savedPassword: 'secret');
    await callAndAnswer(tester, '5');
    expect(app.keeper.log.any((e) => e.startsWith('show:')), isTrue);
    expect(app.keeper.log.contains('hide'), isFalse);

    final container = containerOf(tester);
    await container.read(sessionProvider.notifier).signOut();
    await tester.pumpAndSettle();
    expect(app.keeper.log.contains('hide'), isTrue);
    // При выходе убирается ещё и уведомление о пропущенных (clearMissed) — порядок с ним не важен.
    expect(app.keeper.log.lastWhere((e) => e != 'clearMissed'), 'lock: false');
    expect(find.byKey(const Key('login.submit')), findsOneWidget);
  });
}

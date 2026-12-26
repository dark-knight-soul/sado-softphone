// Кнопка «Выйти»: пока выход идёт, она выключена и показывает ожидание; второе нажатие второй выход
// не запускает; если выйти не получилось — кнопка возвращается и человек видит сообщение.
//
// Тесты идут на настоящем сеансе (SessionController): повторный выход не допускает он сам, а кнопка только
// показывает, что выход идёт. Стирание пароля в подделке «задерживается», пока тест его не отпустит.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sado/core/models/contact.dart';
import 'package:sado/session/session_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/actions.dart';
import '../support/pump_app.dart';

const _button = Key('settings.signOut');
const _busy = Key('settings.signOut.busy');

/// Запускает приложение с обычной учётной записью и открывает настройки у кнопки «Выйти».
Future<PumpedApp> _openSettings(WidgetTester tester, {Map<String, Object> saved = realAccount}) async {
  final app = await pumpApp(tester, saved: saved, savedPassword: 'secret');
  await tester.tap(find.byKey(tabKey(AppTab.more)));
  await tester.pumpAndSettle();
  await revealSetting(tester, find.byKey(_button));
  return app;
}

void main() {
  testWidgets('двойное нажатие «Выйти» запускает один выход; пока он идёт, кнопка выключена', (tester) async {
    final app = await _openSettings(tester);
    expect(tester.widget<TextButton>(find.byKey(_button)).onPressed, isNotNull);
    expect(find.byKey(_busy), findsNothing);
    final width = tester.getSize(find.byKey(_button)).width;
    final gate = app.passwords.clearGate = Completer<void>();

    // Два нажатия подряд, без кадра между ними — как при дребезге пальца.
    await tester.tap(find.byKey(_button));
    await tester.tap(find.byKey(_button), warnIfMissed: false);
    await tester.pump();
    expect(app.passwords.clears, 1);
    expect(containerOf(tester).read(sessionProvider.notifier).signingOut, isTrue);
    expect(tester.widget<TextButton>(find.byKey(_button)).onPressed, isNull, reason: 'кнопка выключена');
    expect(find.byKey(_busy), findsOneWidget, reason: 'виден признак работы');
    expect(tester.getSize(find.byKey(_button)).width, width, reason: 'кнопка не меняет ширину');

    // И ещё раз — уже по выключенной.
    await tester.tap(find.byKey(_button), warnIfMissed: false);
    await tester.pump(const Duration(seconds: 1));
    expect(app.passwords.clears, 1);

    gate.complete();
    await tester.pumpAndSettle();
    expect(app.passwords.clears, 1, reason: 'выход был один');
    expect(find.byKey(const Key('login.submit')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('пока идёт выход, программа чтения с экрана говорит «Выйти» один раз, а не два', (tester) async {
    final app = await _openSettings(tester);
    // Сколько раз слово звучит во всём дереве озвучки (в одной ячейке подписи складываются через перевод строки).
    int spoken() => find.semantics
        .byLabel(RegExp('Выйти'))
        .evaluate()
        .fold(0, (n, node) => n + 'Выйти'.allMatches(node.label).length);
    expect(spoken(), 1);

    final gate = app.passwords.clearGate = Completer<void>();
    await tester.tap(find.byKey(_button));
    await tester.pump();
    expect(find.byKey(_busy), findsOneWidget);
    expect(spoken(), 1, reason: 'невидимое слово не озвучивается, звучит только кружок ожидания');
    expect(tester.getSemantics(find.byKey(_button)), isSemantics(label: 'Выйти', isButton: true, isEnabled: false));

    gate.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('выйти не получилось: кнопка возвращается, человек видит сообщение и может попробовать снова', (
    tester,
  ) async {
    final app = await _openSettings(tester);
    final gate = app.passwords.clearGate = Completer<void>();
    await tester.tap(find.byKey(_button));
    await tester.pump();
    expect(find.byKey(_busy), findsOneWidget);

    gate.completeError(StateError('телефон не дал стереть пароль'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    expect(find.byKey(_busy), findsNothing);
    expect(tester.widget<TextButton>(find.byKey(_button)).onPressed, isNotNull);
    expect(find.text('Не удалось выйти. Попробуйте ещё раз'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'ошибка выхода не ушла наружу необработанной');

    app.passwords.clearGate = null;
    await tester.tap(find.byKey(_button));
    await tester.pumpAndSettle();
    expect(app.passwords.clears, 2, reason: 'повторное нажатие — новый выход');
    expect(find.byKey(const Key('login.submit')), findsOneWidget);
  });

  group('свои контакты при выходе', () {
    final saved = {
      ...realAccount,
      'phoneContacts': true,
      'contacts': jsonEncode([const Contact(name: 'Анна', number: '1009').toJson()]),
    };

    testWidgets('«Отмена» и закрытие листа — не выходим', (tester) async {
      final app = await _openSettings(tester, saved: saved);
      await tester.tap(find.byKey(_button));
      await tester.pumpAndSettle();
      expect(find.text('Удалить контакты?'), findsOneWidget);
      await tester.tap(find.byKey(const Key('signOut.cancel')));
      await tester.pumpAndSettle();
      expect(app.passwords.clears, 0);
      expect(containerOf(tester).read(sessionProvider), isNotNull);

      await tester.tap(find.byKey(_button));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(app.passwords.clears, 0);
    });

    testWidgets('«Удалить и выйти» стирает их с телефона', (tester) async {
      await _openSettings(tester, saved: saved);
      await tester.tap(find.byKey(_button));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('signOut.eraseContacts')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('login.submit')), findsOneWidget);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('contacts'), isNull);
      expect(prefs.getBool('phoneContacts'), isFalse);
    });

    testWidgets('«Оставить и выйти» их не трогает', (tester) async {
      await _openSettings(tester, saved: saved);
      await tester.tap(find.byKey(_button));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('signOut.keepContacts')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('login.submit')), findsOneWidget);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('contacts'), contains('Анна'));
      expect(prefs.getBool('phoneContacts'), isTrue);
    });
  });

  testWidgets('демонстрация: «Выйти» ведёт на экран входа', (tester) async {
    await _openSettings(tester, saved: demoAccount);
    await tester.tap(find.byKey(_button));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('login.submit')), findsOneWidget);
    expect(containerOf(tester).read(sessionProvider), isNull);
  });
}

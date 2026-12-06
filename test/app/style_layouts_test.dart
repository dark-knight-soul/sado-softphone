// Стили оформления целиком: всё помещается на маленьких экранах, у «Купертино» и «Материала» — свои раскладки.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sado/core/theme/style_ids.dart';
import 'package:sado/core/widgets/avatar.dart';
import 'package:sado/features/calls/state/call_controller.dart';

import '../support/actions.dart';
import '../support/pump_app.dart';

void main() {
  testWidgets('клавиши в разговоре помещаются на коротком экране с полосами системы', (tester) async {
    for (final id in SadoStyleId.values) {
      await pumpApp(tester, saved: {...demoAccount, 'style': id.name}, size: const Size(320, 568));
      // Строка состояния сверху и три кнопки навигации снизу — как на недорогом телефоне.
      tester.view.padding = const FakeViewPadding(top: 24, bottom: 48);
      tester.view.viewPadding = const FakeViewPadding(top: 24, bottom: 48);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(tabKey(AppTab.dial)));
      await tester.pumpAndSettle();
      // Звонок сохранённому контакту: под именем добавляется строка с номером — самый высокий вариант шапки.
      await callAndAnswer(tester, '1002');
      await tester.tap(find.byKey(const Key('call.keypad')));
      await tester.pump();
      expect(tester.takeException(), isNull, reason: id.name);
      final hangup = tester.getRect(find.byKey(const Key('call.hangup')));
      expect(hangup.bottom, lessThanOrEqualTo(568 - 48), reason: '${id.name}: «Завершить» над полосой навигации');
      await tester.tap(find.byKey(const Key('call.hangup')));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('все стили помещаются на маленьком телефоне в обеих темах', (tester) async {
    for (final id in SadoStyleId.values) {
      for (final mode in ['light', 'dark']) {
        await pumpApp(tester, saved: {...demoAccount, 'style': id.name, 'themeMode': mode}, size: const Size(320, 568));
        for (final tab in AppTab.values) {
          await tester.tap(find.byKey(tabKey(tab)));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '${id.name}/$mode, вкладка ${tab.name}');
        }
        // Экран разговора и клавиши донабора.
        await tester.tap(find.byKey(tabKey(AppTab.dial)));
        await tester.pumpAndSettle();
        await callAndAnswer(tester, '5');
        expect(tester.takeException(), isNull, reason: '${id.name}/$mode, экран разговора');
        await tester.tap(find.byKey(const Key('call.keypad')));
        await tester.pump();
        expect(tester.takeException(), isNull, reason: '${id.name}/$mode, клавиши донабора');
        await tester.tap(find.byKey(const Key('call.keypadClose')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('call.hangup')));
        await tester.pumpAndSettle();
      }
    }
  });

  testWidgets('клавиши в разговоре помещаются по ширине на обычном телефоне, «Назад» их закрывает', (tester) async {
    // Размер настоящего телефона, на котором нашлась ошибка: широкие клавиши «Материала» вылезали за края.
    const size = Size(394, 853);
    for (final id in SadoStyleId.values) {
      await pumpApp(tester, saved: {...demoAccount, 'style': id.name}, size: size);
      await tester.tap(find.byKey(tabKey(AppTab.dial)));
      await tester.pumpAndSettle();
      await callAndAnswer(tester, '5');
      await tester.tap(find.byKey(const Key('call.keypad')));
      await tester.pump();
      expect(tester.takeException(), isNull, reason: id.name);
      expect(tester.getRect(find.byKey(const Key('dtmf.1'))).left, greaterThanOrEqualTo(0), reason: id.name);
      expect(tester.getRect(find.byKey(const Key('dtmf.3'))).right, lessThanOrEqualTo(size.width), reason: id.name);

      // Системная кнопка «Назад» закрывает клавиши, разговор продолжается.
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.byKey(const Key('call.keypadClose')), findsNothing, reason: id.name);
      expect(find.byKey(const Key('call.hangup')), findsOneWidget, reason: id.name);
      await tester.tap(find.byKey(const Key('call.hangup')));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('входящий звонок помещается на маленьком телефоне во всех стилях и при любом способе ответа', (
    tester,
  ) async {
    for (final id in SadoStyleId.values) {
      for (final mode in ['buttons', 'swipe', 'slider', 'pill']) {
        await pumpApp(
          tester,
          saved: {...demoAccount, 'style': id.name, 'answerMode': mode},
          size: const Size(320, 568),
        );
        await ringIn(tester);
        expect(tester.takeException(), isNull, reason: '${id.name}, ответ: $mode');
        expect(find.text('Азиз Каримов'), findsWidgets);
        final container = containerOf(tester);
        container.read(callProvider.notifier).hangUp();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
      }
    }
  });

  testWidgets('стили «Купертино» и «Материал»: буквы на клавишах и свой порядок вкладок', (tester) async {
    await pumpApp(tester, saved: {...demoAccount, 'style': 'cupertino', 'themeMode': 'light'});
    expect(find.text('ABC'), findsOneWidget);
    expect(find.text('WXYZ'), findsOneWidget);
    // Порядок стиля «Купертино»: недавние, контакты, клавиши.
    double x(AppTab tab) => tester.getCenter(find.byKey(tabKey(tab))).dx;
    expect(x(AppTab.history) < x(AppTab.contacts), isTrue);
    expect(x(AppTab.contacts) < x(AppTab.dial), isTrue);
    expect(x(AppTab.dial) < x(AppTab.more), isTrue);

    // В духе Material Design: внизу только «Главная» и «Клавиатура».
    await pumpApp(tester, saved: {...demoAccount, 'style': 'material', 'themeMode': 'light'});
    expect(find.text('ABC'), findsOneWidget);
    // «Главная» (она же история) слева от «Клавиатуры».
    expect(x(AppTab.history) < x(AppTab.dial), isTrue);
    expect(find.text('Главная'), findsOneWidget);
    expect(find.text('Клавиатура'), findsOneWidget);
    expect(find.byKey(tabKey(AppTab.contacts)), findsNothing);
    expect(find.byKey(tabKey(AppTab.more)), findsNothing);

    await pumpApp(tester, saved: {...demoAccount, 'style': 'emerald'});
    expect(find.text('ABC'), findsNothing);
    // Обычный порядок: клавиши, недавние, контакты, «Ещё».
    expect(x(AppTab.dial) < x(AppTab.history), isTrue);
    expect(x(AppTab.history) < x(AppTab.contacts), isTrue);
    expect(x(AppTab.contacts) < x(AppTab.more), isTrue);
  });

  testWidgets('«Материал»: главный экран с поиском и фильтрами, история по дням, настройки из меню', (tester) async {
    await pumpApp(tester, saved: {...demoAccount, 'style': 'material', 'themeMode': 'light'});
    await tester.tap(find.byKey(tabKey(AppTab.history)));
    await tester.pumpAndSettle();
    // История разбита по дням, своего заголовка и переключателя у неё нет.
    expect(find.byKey(const Key('home.search')), findsOneWidget);
    expect(find.text('Сегодня'), findsOneWidget);
    expect(find.text('История'), findsNothing);

    // Фильтр «Пропущенные» оставляет только пропущенные.
    final before = tester.widgetList(find.byType(Avatar)).length;
    await tester.tap(find.byKey(const Key('home.missed')));
    await tester.pumpAndSettle();
    expect(tester.widgetList(find.byType(Avatar)).length, lessThan(before));

    // «Контакты» — тоже фильтр; поиск в верхней строке ищет по контактам.
    await tester.tap(find.byKey(tabKey(AppTab.contacts)));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('contacts.add')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('home.search')), 'zzz');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('contacts.notFound')), findsOneWidget);

    // Настройки открываются значком меню в строке поиска; «Главная» возвращает назад.
    await tester.tap(find.byKey(tabKey(AppTab.more)));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('settings.answer')), findsOneWidget);
    expect(find.byKey(const Key('home.search')), findsNothing);
    await tester.tap(find.byKey(tabKey(AppTab.history)));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('home.search')), findsOneWidget);
  });

  testWidgets('«Материал»: в разговоре четыре кнопки, «Ещё» открывает удержание и перевод', (tester) async {
    await pumpApp(tester, saved: {...demoAccount, 'style': 'material'}, size: const Size(394, 853));
    await callAndAnswer(tester, '5');
    for (final key in ['call.keypad', 'call.mute', 'call.speaker', 'call.more', 'call.hangup']) {
      expect(find.byKey(Key(key)), findsOneWidget, reason: key);
    }
    expect(find.byKey(const Key('call.hold')), findsNothing);
    await tester.tap(find.byKey(const Key('call.more')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('call.hold')), findsOneWidget);
    expect(find.byKey(const Key('call.transfer')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(const Key('call.hangup')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('call.hangup')), findsNothing);
  });
}

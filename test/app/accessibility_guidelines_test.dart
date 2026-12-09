// Правила доступности Flutter на основных экранах во всех стилях: вход, набор, история, контакты и окно
// контакта, настройки, входящий, разговор (и он же на удержании) с клавишами донабора, «Ещё», листами перевода
// и выбора звука, второй звонок, два разговора (строка удержания) и видеозвонок.
//
//  - androidTapTargetGuideline — всё, что нажимается, не меньше 48×48 точек;
//  - labeledTapTargetGuideline — у всего, что нажимается, есть название для озвучки;
//  - textContrastGuideline — текст отличим от фона (WCAG: 4,5:1, крупный — 3:1), в светлой и тёмной теме.
//
// Первые два правила выполняются везде, без исключений. Контраст — нет: часть цветов стилей не дотягивает.
// Цвета тем здесь не меняются — решение по цветам за владельцем; известные места перечислены явно в
// [_knownLowContrast] с найденными числами. Новое место с плохим контрастом (или исчезновение известного)
// тест заметит.
//
// Контраст считается по снимку экрана, а буквы на Windows и Linux сглаживаются по-разному: числа и даже
// набор мест расходятся. Список [_knownLowContrast] снят на Windows (там работает разработчик), поэтому
// проверка контраста идёт только на Windows; на сервере сборки (Linux) она пропускается с этой причиной.
// Два других правила от отрисовки букв не зависят и проверяются везде.
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sado/core/models/pbx_features.dart';
import 'package:sado/core/settings/settings_controller.dart';
import 'package:sado/core/theme/style_ids.dart';
import 'package:sado/core/theme/styles.dart';
import 'package:sado/features/calls/state/call_controller.dart';
import 'package:sado/features/calls/state/pbx_features_controller.dart';
import 'package:sado/sip/models/audio_route.dart';

import '../support/actions.dart';
import '../support/pump_app.dart';
import '../support/real_font.dart';
import '../support/spy_engine.dart';

/// Одна проверка: какое правило, где (стиль, тема, экран) и что нашлось.
typedef _Finding = ({String rule, String where, String reason});

/// Прогоняет [rules] на том, что сейчас на экране, и складывает нарушения в [out].
Future<void> _check(
  WidgetTester tester,
  String where,
  Map<String, AccessibilityGuideline> rules,
  List<_Finding> out,
) async {
  for (final rule in rules.entries) {
    final result = await rule.value.evaluate(tester);
    if (result.passed) continue;
    out.add((rule: rule.key, where: where, reason: result.reason ?? ''));
  }
}

const _tapRules = {'размер': androidTapTargetGuideline, 'название': labeledTapTargetGuideline};
const _contrastRules = {'контраст': textContrastGuideline};

/// Проходит все экраны в стиле [id] и теме [mode], на каждом прогоняя [rules].
Future<void> _walk(
  WidgetTester tester,
  SadoStyleId id,
  AppThemeMode mode,
  Map<String, AccessibilityGuideline> rules,
  List<_Finding> out,
) async {
  String at(String screen) => '${id.name}/${mode.name}: $screen';

  // Экран входа: никто не вошёл.
  await pumpApp(tester, saved: {'lang': 'ru', 'style': id.name});
  containerOf(tester).read(settingsProvider.notifier)
    ..setStyle(id)
    ..setThemeMode(mode);
  await tester.pumpAndSettle();
  await _check(tester, at('вход'), rules, out);

  // Главная в демонстрации. Имитации «подключена» Bluetooth-гарнитура — чтобы открылся и выбор звука; звук при
  // этом идёт в трубку, как без гарнитуры, и остальные экраны выглядят как обычно.
  final engine = SpyEngine(extraRoutes: const [AudioRoute(AudioKind.bluetooth, 'Buds')]);
  await pumpApp(tester, saved: {...demoAccount, 'style': id.name}, engine: (_) => engine);
  containerOf(tester).read(settingsProvider.notifier)
    ..setStyle(id)
    ..setThemeMode(mode);
  await tester.pumpAndSettle();
  final unified = styleOf(tester).unifiedHome;
  Future<void> open(AppTab tab) async {
    // В «Материале» внизу две вкладки; контакты и настройки открываются с главной.
    if (unified && (tab == AppTab.contacts || tab == AppTab.more)) {
      await tester.tap(find.byKey(tabKey(AppTab.history)));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.byKey(tabKey(tab)));
    await tester.pumpAndSettle();
  }

  /// Закрывает окно или лист, внутри которого виден [inside], — как «Назад».
  Future<void> close(Finder inside) async {
    Navigator.of(tester.element(inside.first)).pop();
    await tester.pumpAndSettle();
  }

  await open(AppTab.dial);
  await _check(tester, at('набор'), rules, out);
  await open(AppTab.history);
  await _check(tester, at('история'), rules, out);
  await open(AppTab.contacts);
  await _check(tester, at('контакты'), rules, out);

  // Окно нового контакта.
  await tester.tap(find.byKey(const Key('contacts.add')));
  await tester.pumpAndSettle();
  await _check(tester, at('форма контакта'), rules, out);
  await close(find.byKey(const Key('contact.name')));

  // Настройки длинные: проверяем по экрану, прокручивая до конца.
  await open(AppTab.more);
  final list = tester.state<ScrollableState>(scrollableOf('settings.list'));
  for (var part = 1; ; part++) {
    await _check(tester, at('настройки, экран $part'), rules, out);
    final position = list.position;
    if (position.pixels >= position.maxScrollExtent) break;
    position.jumpTo((position.pixels + position.viewportDimension * 0.8).clamp(0, position.maxScrollExtent));
    await tester.pumpAndSettle();
  }

  // Входящий: ручка ответа качается постоянно — ждём не «полной остановки», а пары кадров.
  engine.simulateIncoming(number: '1002', name: 'Азиз Каримов');
  await settleFrames(tester);
  await _check(tester, at('входящий'), rules, out);

  engine.accept();
  await settleFrames(tester);
  await _check(tester, at('разговор'), rules, out);
  // «Ещё» есть только в раскладке «Материал»: там под ним удержание и перевод.
  final hasMore = find.byKey(const Key('call.more')).evaluate().isNotEmpty;

  // Удержание: под именем вместо таймера — «На удержании», тем же цветом и размером. Таймер правило не находит
  // (для озвучки он «Идёт разговор», а на экране цифры), эту надпись находит — по ней и замеряется строка под именем.
  if (hasMore) await tapAndSettle(tester, 'call.more');
  await tapAndSettle(tester, 'call.hold');
  expect(containerOf(tester).read(callProvider)!.held, isTrue, reason: at('удержание'));
  await _check(tester, at('удержание'), rules, out);
  await tapAndSettle(tester, 'call.hold');
  if (hasMore) await tapAndSettle(tester, 'call.more');

  // Клавиши донабора.
  await tapAndSettle(tester, 'call.keypad');
  await _check(tester, at('клавиши'), rules, out);
  await tapAndSettle(tester, 'call.keypadClose');

  if (hasMore) {
    await tapAndSettle(tester, 'call.more');
    await _check(tester, at('ещё'), rules, out);
  }

  // Лист перевода.
  await tapAndSettle(tester, 'call.transfer');
  await _check(tester, at('перевод'), rules, out);
  await close(find.byKey(const Key('transfer.key.1')));
  if (hasMore) await tapAndSettle(tester, 'call.more');

  // Лист «Куда выводить звук»: он открывается, когда подключена гарнитура (у имитации — Bluetooth).
  await tapAndSettle(tester, 'call.speaker');
  await _check(tester, at('выбор звука'), rules, out);
  await close(find.byKey(const Key('output.bluetooth')));

  engine.simulateIncoming(number: '1020', name: 'Вера Пак');
  await settleFrames(tester);
  await _check(tester, at('второй звонок'), rules, out);

  // Два разговора: первый на удержании — строка удержания с «Поменять», «Соединить» и «Объединить»; заодно
  // кнопка записи (АТС сообщила коды конференции и записи).
  containerOf(tester)
      .read(pbxFeaturesProvider.notifier)
      .set(const PbxFeatures(conferencePrefix: '*3', recordCode: '*1'));
  await tapAndSettle(tester, 'call.waiting.accept');
  await _check(tester, at('два разговора'), rules, out);
  for (var i = 0; i < 3 && containerOf(tester).read(callProvider) != null; i++) {
    engine.hangUp();
    await settleFrames(tester);
  }
  containerOf(tester).read(pbxFeaturesProvider.notifier).set(PbxFeatures.none);
  await tester.pumpAndSettle();

  // Видеозвонок.
  engine
    ..videoAllowed = true
    ..simulateIncoming(number: '1002', name: 'Азиз Каримов', video: true);
  await settleFrames(tester);
  engine.accept();
  await settleFrames(tester);
  expect(find.byKey(const Key('call.video')), findsOneWidget, reason: at('видеозвонок'));
  await _check(tester, at('видеозвонок'), rules, out);
  engine.hangUp();
  await tester.pumpAndSettle();
}

/// Известные места с недостаточным контрастом: «стиль/тема: экран» → найденные отношения контраста
/// по порядку появления на экране (нужно 4,5, для крупного текста — 3).
///
/// Решение по цветам за владельцем: цвета тем в этих тестах не меняются. Что это за надписи (снято 05.12.2026):
///  - «Изумруд» и «Воздух», светлая: подписи невыбранных вкладок (2,89 и 2,84), таймер разговора, слово
///    «Второй звонок» на карточке (1,85 и 1,82), подпись карточки стиля «Ночь» (2,2);
///  - «Ночь»: «Отклонить» и «Завершить» на красной кнопке (3,93), «Второй звонок» (3,33);
///  - «Закат» (обе темы одинаковы на звонке): номер, «Входящий звонок», «Защищённый звонок · HD» и подписи
///    кнопок разговора (2,48), таймер (2,19), «Без звука» (3,36); в светлой ещё зелёные кнопки «Войти»,
///    «Позвонить», выбранный вариант переключателя (3,87), вкладки (2,81 и 3,36);
///  - «Купертино», светлая: подзаголовки разделов, строка связи, пояснения (2,92), вкладки (2,45, 3,26 и 4,02),
///    ссылки входа (3,6); тёмная: вкладки (3,77), «Войти» (3,65); обе — «Входящий звонок» (4,11), номер (4,39);
///  - «Материал»: невыбранная вкладка «Главная» (1,87 светлая, 3,72 тёмная), таймер (3,0), «Второй звонок».
///
/// Надпись «Второй звонок» на карточке второго входящего с 06.12.2026 — часть одного элемента озвучки
/// («Второй звонок: имя»). Правило ищет на экране текст по названию элемента и её больше не замеряет: цвет прежний.
///
/// Экраны, добавленные в обход 06.12.2026 (цвета те же, новых нет):
///  - таймер разговора на клавишах донабора, под «Ещё» и при двух разговорах — те же числа, что на «разговоре»
///    своего стиля (2,89; 2,84; 2,19; 3,0); в «Закате» там же номер, подписи кнопок и «Защищённый звонок» (2,48);
///    в «Ночи» — «Завершить» на красной кнопке (3,93);
///  - «Купертино», «второй звонок»: таймер (2,93). Цвет прежний, но обход стал дольше и на таймере теперь «00:05»,
///    а не «00:01»: замер идёт по снимку экрана и зависит от цифр;
///  - видеозвонок, все стили: таймер — полупрозрачные белые цифры поверх картинки собеседника (4,26);
///  - лист перевода: подсказка «Номер, на который перевести» (4,21 «Изумруд», 4,1 «Воздух», 2,95 «Купертино»);
///  - окно контакта: подпись поля «Имя» и зелёная «Сохранить» («Закат» 2,48 и 3,87; «Купертино» 4,02, в тёмной —
///    «Сохранить» 3,65).
/// Строка удержания (два разговора) и лист выбора звука по контрасту проходят во всех стилях.
///
/// Добавлено 06.12.2026: кнопка «Скопировать журнал» внизу настроек — цвета акцента, как и «Проверить
/// обновления» над ней: «Закат», светлая — 3,36, «Купертино», светлая — 4,02 (те же числа, что у других надписей
/// цвета акцента в этих стилях). «Проверить обновления» в замер не попадает: у её строки нет своего элемента
/// для озвучки, а у кнопки журнала он есть (MinTapTarget). Список настроек стал на строку длиннее, поэтому
/// второй экран «Заката» сдвинулся и одно 3,87 ушло за верхний край (проверено: с кнопкой цвета обычного
/// текста на этом экране остаётся [3.87, 2.81, 2.81, 3.36]).
///
/// Изменено 06.12.2026 (цвета те же, новых нет):
///  - «Проверить обновления» стала отдельным элементом для озвучки — и попала в замер: «Закат», светлая —
///    3,36 на втором экране настроек, «Купертино», светлая — 4,02 там же (цвет акцента, те же числа, что
///    у «Скопировать журнал»);
///  - варианты переключателей настроек («Не беспокоить», «Звонки в фоне», «Тема» и др.) озвучка теперь
///    называет вместе с настройкой («Не беспокоить: Выключено»). Правило контраста ищет на экране надпись
///    по названию элемента, а надписи «Не беспокоить: Выключено» на экране нет — поэтому выбранный вариант
///    этих переключателей в замер больше не попадает (в «Закате» — 3,87). Тот же цвет по-прежнему
///    замеряется у переключателя «Все / Пропущенные» в истории и у кнопки «Войти» («Закат»: 3,87).
///
/// 09.12.2026: таймер для озвучки — «Идёт разговор» (время в значении), правило его не находит и не замеряет.
/// Поэтому в обходе есть экран «удержание»: «На удержании» под именем — тот же цвет и размер, а подпись для
/// озвучки совпадает с надписью. Замер: «Закат» — 2,48 (седьмое число); проходят «Изумруд» 4,66 и «Воздух» 4,53
/// (светлые; числа выше 4,5 сняты строгим правилом AAA), остальные — не ниже 5,9. Таймер давал меньше (2,89;
/// 2,84; 2,19; 3,0): у тонких цифр на снимке больше полутонов. Без снимка — отдельный тест, [_statusLineContrast].
const _knownLowContrast = <String, List<double>>{
  'emerald/light: набор': [2.89],
  'emerald/light: история': [2.89, 2.89],
  'emerald/light: контакты': [2.89],
  'emerald/light: настройки, экран 1': [2.21, 2.89, 2.89],
  'emerald/light: настройки, экран 2': [2.89, 2.89],
  'emerald/light: перевод': [4.21],
  'emerald/light: видеозвонок': [4.26],
  'emerald/dark: видеозвонок': [4.26],
  'night/dark: входящий': [3.93],
  'night/dark: разговор': [3.93],
  'night/dark: удержание': [3.93],
  'night/dark: клавиши': [3.93],
  'night/dark: второй звонок': [3.93],
  'night/dark: два разговора': [3.93],
  'night/dark: видеозвонок': [4.26],
  'air/light: набор': [2.84],
  'air/light: история': [2.84, 2.84],
  'air/light: контакты': [2.84],
  'air/light: настройки, экран 1': [3.93, 2.22, 2.84, 2.84],
  'air/light: настройки, экран 2': [3.93, 2.84, 2.84],
  'air/light: перевод': [4.1],
  'air/light: видеозвонок': [4.26],
  'air/dark: видеозвонок': [4.26],
  'sunset/light: вход': [3.87, 3.36, 3.36, 3.36],
  'sunset/light: набор': [3.87, 3.36, 2.81],
  'sunset/light: история': [3.87, 2.81, 3.36, 2.81],
  'sunset/light: контакты': [2.81, 3.36],
  'sunset/light: форма контакта': [2.48, 3.87],
  'sunset/light: настройки, экран 1': [2.1, 3.36, 2.81, 2.81, 3.36],
  'sunset/light: настройки, экран 2': [3.36, 3.36, 2.81, 2.81, 3.36],
  'sunset/light: входящий': [2.48, 2.48, 3.36],
  'sunset/light: разговор': [2.48, 2.48, 2.48, 2.48, 2.48, 2.48],
  'sunset/light: удержание': [2.48, 2.48, 2.48, 2.48, 2.48, 2.48, 2.48],
  'sunset/light: клавиши': [2.48, 2.48],
  'sunset/light: второй звонок': [2.48, 2.48, 2.48, 2.48, 2.48, 2.48],
  'sunset/light: два разговора': [2.48, 2.48, 2.48, 2.48, 2.48, 2.48],
  'sunset/light: видеозвонок': [4.26],
  'sunset/dark: входящий': [2.48, 2.48, 3.36],
  'sunset/dark: разговор': [2.48, 2.48, 2.48, 2.48, 2.48, 2.48],
  'sunset/dark: удержание': [2.48, 2.48, 2.48, 2.48, 2.48, 2.48, 2.48],
  'sunset/dark: клавиши': [2.48, 2.48],
  'sunset/dark: второй звонок': [2.48, 2.48, 2.48, 2.48, 2.48, 2.48],
  'sunset/dark: два разговора': [2.48, 2.48, 2.48, 2.48, 2.48, 2.48],
  'sunset/dark: видеозвонок': [4.26],
  'cupertino/light: вход': [2.92, 4.02, 3.6, 3.6, 3.6],
  'cupertino/light: набор': [2.92, 2.45, 3.26, 4.02, 3.26],
  'cupertino/light: история': [4.02, 3.26, 2.45, 3.26],
  'cupertino/light: контакты': [2.92, 2.92, 2.45, 4.02, 2.45, 3.26],
  'cupertino/light: форма контакта': [4.02, 4.02],
  'cupertino/light: настройки, экран 1': [2.92, 3.55, 2.92, 2.92, 2.92, 2.45, 2.92, 2.92, 2.45, 3.26, 2.45, 4.02],
  'cupertino/light: настройки, экран 2': [
    2.92,
    4.02,
    4.02,
    2.92,
    2.92,
    2.92,
    2.92,
    3.55,
    2.92,
    2.92,
    2.45,
    3.26,
    2.45,
    4.02,
  ],
  'cupertino/light: входящий': [4.11, 4.39],
  'cupertino/light: перевод': [2.95],
  'cupertino/light: видеозвонок': [4.26],
  'cupertino/dark: вход': [3.65],
  'cupertino/dark: набор': [3.77],
  'cupertino/dark: история': [3.77],
  'cupertino/dark: контакты': [3.77, 3.77],
  'cupertino/dark: форма контакта': [3.65],
  'cupertino/dark: настройки, экран 1': [3.77, 3.77],
  'cupertino/dark: настройки, экран 2': [3.77, 3.77],
  'cupertino/dark: входящий': [4.11, 4.39],
  'cupertino/dark: видеозвонок': [4.26],
  'material/light: набор': [1.87],
  'material/light: настройки, экран 1': [2.22],
  'material/light: видеозвонок': [4.26],
  'material/dark: набор': [3.72],
  'material/dark: видеозвонок': [4.26],
};

/// Контраст строки под именем на экране звонка («Вызов…», «На удержании», таймер) по самим цветам палитры:
/// приглушённый текст звонка на фоне звонка, «стиль/тема» → отношение. Нужно 4,5: надпись в 16–17 точек —
/// обычный текст. У фона с переходом цвета берём худший из его цветов. Цвета здесь не меняются, числа закреплены
/// (снято 09.12.2026): поменяется цвет — тест покажет новое число. Не дотягивает только «Закат».
const _statusLineContrast = <String, double>{
  'emerald/light': 4.66,
  'emerald/dark': 6.84,
  'night/dark': 7.18,
  'air/light': 4.53,
  'air/dark': 7.09,
  'sunset/light': 2.48,
  'sunset/dark': 2.48,
  'cupertino/light': 5.89,
  'cupertino/dark': 5.89,
  'material/light': 6.00,
  'material/dark': 7.56,
};

/// Контраст двух непрозрачных цветов по WCAG: (светлее + 0,05) / (темнее + 0,05).
double _contrast(Color a, Color b) {
  final (la, lb) = (a.computeLuminance(), b.computeLuminance());
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

/// Маленький телефон (как в small_screen_test.dart): 320×568, строка состояния сверху и три кнопки снизу.
const _smallSize = Size(320, 568);
const _smallBars = FakeViewPadding(top: 24, bottom: 48);

/// Набор номера, лист перевода и клавиши донабора на маленьком экране в стиле [id]: там клавиши мельче всего.
Future<void> _walkSmall(WidgetTester tester, SadoStyleId id, List<_Finding> out) async {
  String at(String screen) => '${id.name} 320×568: $screen';
  const rules = {'размер': androidTapTargetGuideline};
  final engine = SpyEngine();
  await pumpApp(tester, saved: {...demoAccount, 'style': id.name}, engine: (_) => engine, size: _smallSize);
  tester.view.padding = _smallBars;
  tester.view.viewPadding = _smallBars;
  await settleFrames(tester);
  await tapAndSettle(tester, 'tab.${AppTab.dial.index}');
  await _check(tester, at('набор'), rules, out);
  // С набранным незнакомым номером: появляются «стереть», а в «Материале» — ещё и «Новый контакт».
  for (final d in '905550122'.split('')) {
    await tester.tap(find.byKey(Key('key.$d')));
  }
  await settleFrames(tester);
  if (styleOf(tester).numberInSheet) expect(find.byKey(const Key('dialer.saveContact')), findsOneWidget);
  await _check(tester, at('набор с номером'), rules, out);

  await tester.tap(find.byKey(const Key('dialer.call')));
  await tester.pump(untilDemoAnswers);
  await settleFrames(tester);
  // В «Материале» перевод спрятан под «Ещё».
  if (find.byKey(const Key('call.more')).evaluate().isNotEmpty) await tapAndSettle(tester, 'call.more');
  await tapAndSettle(tester, 'call.transfer');
  await _check(tester, at('перевод'), rules, out);
  await tapAndSettle(tester, 'transfer.key.5');
  await _check(tester, at('перевод с номером'), rules, out);
  Navigator.of(tester.element(find.byKey(const Key('transfer.key.1')))).pop();
  await settleFrames(tester);

  // Клавиши донабора, когда места меньше всего: под именем кнопка записи, потом ещё и строка второго звонка. Раньше
  // клавиши и «Скрыть клавиши» здесь уменьшались целиком (до 28 точек); теперь уступают просветы, строка тонов и имя.
  containerOf(tester).read(pbxFeaturesProvider.notifier).set(const PbxFeatures(recordCode: '*1'));
  await settleFrames(tester);
  expect(find.byKey(const Key('call.record')), findsOneWidget, reason: at('кнопка записи'));
  await tapAndSettle(tester, 'call.keypad');
  await _check(tester, at('клавиши донабора с записью'), rules, out);
  await tapAndSettle(tester, 'call.keypadClose');
  engine.simulateIncoming(number: '1020', name: 'Вера Пак');
  await settleFrames(tester);
  await tapAndSettle(tester, 'call.waiting.accept');
  expect(find.byKey(const Key('call.other')), findsOneWidget, reason: at('два звонка'));
  await tapAndSettle(tester, 'call.keypad');
  await _check(tester, at('клавиши донабора, запись и два звонка'), rules, out);
  await tapAndSettle(tester, 'call.keypadClose');
  for (var i = 0; i < 3 && containerOf(tester).read(callProvider) != null; i++) {
    engine.hangUp();
    await settleFrames(tester);
  }
  containerOf(tester).read(pbxFeaturesProvider.notifier).set(PbxFeatures.none);
  await settleFrames(tester);
}

void main() {
  // Без снимка экрана, только по цветам — поэтому идёт на любой системе, и на сервере сборки (Linux) тоже.
  test('строка под именем на экране звонка: контраст приглушённого текста к фону, все стили и темы', () {
    final ratios = <String, double>{};
    for (final id in SadoStyleId.values) {
      final spec = styleSpecOf(id);
      for (final (mode, palette) in [(AppThemeMode.light, spec.light), (AppThemeMode.dark, spec.dark)]) {
        // У «Ночи» светлая и тёмная палитры — одна и та же: как и в замере по снимку, только тёмная.
        if (mode == AppThemeMode.light && identical(spec.light, spec.dark)) continue;
        final c = palette.call;
        // Полупрозрачный цвет текста (у «Купертино») сначала смешиваем с фоном под ним.
        ratios['${id.name}/${mode.name}'] = [
          for (final back in c.gradient ?? [c.bg]) _contrast(Color.alphaBlend(c.muted, back), back),
        ].reduce(math.min);
      }
    }
    final text = [for (final e in ratios.entries) "  '${e.key}': ${e.value.toStringAsFixed(2)},"].join('\n');
    expect(ratios.keys, _statusLineContrast.keys, reason: 'сейчас:\n$text');
    for (final e in _statusLineContrast.entries) {
      expect(ratios[e.key], closeTo(e.value, 0.005), reason: '${e.key}\nсейчас:\n$text');
    }
  });

  testWidgets('маленький экран 320×568: клавиши набора, перевода и донабора нажимаются не меньше чем на 48×48', (
    tester,
  ) async {
    // С настоящим шрифтом, как в small_screen_test.dart: от высоты строк зависит, сколько места достаётся клавишам.
    if (!await requireRoboto(tester)) return;
    final semantics = tester.ensureSemantics();
    final found = <_Finding>[];
    for (final id in SadoStyleId.values) {
      await _walkSmall(tester, id, found);
    }
    expect([for (final f in found) '${f.where} [${f.rule}] ${f.reason.split('\n').first}'], isEmpty);
    semantics.dispose();
  });

  testWidgets('нажимаемое — не меньше 48×48 точек и с названием: все экраны, все стили', (tester) async {
    final semantics = tester.ensureSemantics();
    final found = <_Finding>[];
    for (final id in SadoStyleId.values) {
      await _walk(tester, id, AppThemeMode.light, _tapRules, found);
    }
    expect([for (final f in found) '${f.where} [${f.rule}] ${f.reason.split('\n').first}'], isEmpty);
    semantics.dispose();
  });

  testWidgets('контраст текста: все экраны, все стили, светлая и тёмная тема', (tester) async {
    // Список известных мест снят на Windows: на других системах буквы сглаживаются иначе (см. начало файла).
    if (!Platform.isWindows) {
      markTestSkipped('замеры контраста зависят от сглаживания букв системой; список снят на Windows');
      return;
    }
    // С настоящим шрифтом: у шрифта-заглушки буквы — сплошные квадраты, контраст по ним считается иначе.
    if (!await requireRoboto(tester)) return;
    final semantics = tester.ensureSemantics();
    final found = <_Finding>[];
    for (final id in SadoStyleId.values) {
      // У «Ночи» светлая и тёмная палитры — одна и та же: проверять её дважды незачем.
      final spec = styleSpecOf(id);
      final modes = identical(spec.light, spec.dark)
          ? const [AppThemeMode.dark]
          : const [AppThemeMode.light, AppThemeMode.dark];
      for (final mode in modes) {
        await _walk(tester, id, mode, _contrastRules, found);
      }
    }
    // Все найденные отношения по экранам, по порядку.
    final ratios = <String, List<double>>{};
    for (final f in found) {
      for (final m in RegExp(r'but found ([\d.]+)').allMatches(f.reason)) {
        (ratios[f.where] ??= []).add(double.parse(m.group(1)!));
      }
    }
    final text = [for (final e in ratios.entries) "  '${e.key}': [${e.value.join(', ')}],"].join('\n');
    expect(ratios.keys, _knownLowContrast.keys, reason: 'места с плохим контрастом изменились:\n$text');
    for (final e in _knownLowContrast.entries) {
      // Числа считаются по снимку экрана, сглаживание букв может чуть отличаться — допуск 0,05.
      expect(
        ratios[e.key],
        pairwiseCompare(e.value, (double a, double b) => (a - b).abs() <= 0.05, '≈'),
        reason: '${e.key}\nсейчас:\n$text',
      );
    }
    semantics.dispose();
  });
}

// Строка «На удержании» и её кнопки «Переключить», «Соединить», «Объединить»: кнопки никогда не уменьшаются —
// область нажатия каждой не меньше 48×48 на любом экране и языке. Не помещаются с подписями — на высоком экране
// встают в два ряда, на невысоком остаются одни значки (подпись остаётся для озвучки и в подсказке).
//
// Размеры проверяются через getRect: он учитывает уменьшение (FittedBox, ShrinkToFit), в отличие от размера
// самого виджета. Тесты идут с настоящим шрифтом приложения: поместятся ли подписи, зависит от ширины букв.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sado/core/l10n/strings.dart';
import 'package:sado/core/models/pbx_features.dart';
import 'package:sado/core/theme/style_ids.dart';
import 'package:sado/core/widgets/labels_or_icons_row.dart';
import 'package:sado/core/widgets/min_tap_target.dart';
import 'package:sado/features/calls/state/pbx_features_controller.dart';
import 'package:sado/features/contacts/state/directory_data.dart';
import 'package:sado/sip/demo_engine.dart';

import '../support/actions.dart';
import '../support/pump_app.dart';
import '../support/real_font.dart';

const _small = Size(320, 568);

/// Строка состояния сверху и три кнопки навигации снизу — как на недорогом телефоне.
const _bars = FakeViewPadding(top: 24, bottom: 48);

/// Обычная учётная запись, у которой с прошлого запуска сохранён справочник АТС: в нём есть конференция
/// (третья кнопка «Объединить») и код записи (под именем ещё и кнопка записи) — самый тесный экран.
Map<String, Object> _crowdedAccount(String lang, SadoStyleId style) => {
  ...realAccount,
  'lang': lang,
  'style': style.name,
  'directory.known': 'sado.test',
  'directory.cache': jsonEncode({
    'for': 'sado.test|1003',
    'data': parseDirectory(
      jsonEncode({
        'self': '1003',
        'entries': [
          {'number': '1002', 'name': 'Борис Ли', 'department': 'Продажи', 'webrtc': true},
        ],
        'features': {'conference': '*3', 'conference_digits': 6, 'record': '*1'},
      }),
      self: '1003',
      etag: '"v1"',
    )!.toJson(),
  }),
};

const _buttons = ['call.swap', 'call.connect', 'call.merge'];

/// Как расставлены кнопки строки удержания.
LabelsArrangement _arrangement(WidgetTester tester) =>
    tester.renderObject<RenderLabelsOrIconsRow>(find.byType(LabelsOrIconsRow)).arrangement;

/// Каждая кнопка строки удержания на месте, внутри строки и не меньше 48×48 — с учётом уменьшения.
void _expectFullSize(WidgetTester tester, String where) {
  final strip = tester.getRect(find.byKey(const Key('call.other')));
  for (final key in _buttons) {
    final rect = tester.getRect(find.byKey(Key(key)));
    expect(rect.width, greaterThanOrEqualTo(48), reason: '$where: $key, ширина');
    expect(rect.height, greaterThanOrEqualTo(48), reason: '$where: $key, высота');
    expect(
      rect.left >= strip.left - 0.5 &&
          rect.right <= strip.right + 0.5 &&
          rect.top >= strip.top - 0.5 &&
          rect.bottom <= strip.bottom + 0.5,
      isTrue,
      reason: '$where: $key вылезла за строку ($rect, строка $strip)',
    );
  }
  // Кнопка записи под именем — тоже нажимается и тоже не должна уменьшаться.
  final record = find.byKey(const Key('call.record'));
  if (record.evaluate().isNotEmpty) {
    final tap = tester.getRect(find.ancestor(of: record, matching: find.byType(MinTapTarget)).first);
    expect(tap.height, greaterThanOrEqualTo(48), reason: '$where: кнопка записи');
    expect(tap.width, greaterThanOrEqualTo(48), reason: '$where: кнопка записи');
  }
}

void main() {
  testWidgets('320×568: кнопки строки удержания не меньше 48×48 — все языки, стили и режимы, без переполнений', (
    tester,
  ) async {
    if (!await requireRoboto(tester)) return;
    final problems = LayoutProblems();
    try {
      for (final lang in S.languageNames.keys) {
        for (final id in SadoStyleId.values) {
          final engine = DemoEngine();
          await pumpApp(
            tester,
            saved: _crowdedAccount(lang, id),
            savedPassword: 'secret',
            engine: (_) => engine,
            size: _small,
          );
          tester.view.padding = _bars;
          tester.view.viewPadding = _bars;
          await settleFrames(tester);
          final tag = '$lang/${id.name}';

          // Два разговора, первый на удержании; под именем — кнопка записи.
          problems.where = '$tag, два разговора';
          await startTwoCalls(tester, engine);
          await settleFrames(tester);
          expect(find.byKey(const Key('call.record')), findsOneWidget, reason: tag);
          _expectFullSize(tester, problems.where);
          // На невысоком экране второй ряд не разрешён: подписи не поместились — одни значки.
          expect(_arrangement(tester), LabelsArrangement.iconsOnly, reason: tag);

          // «Материал»: раскрытое «Ещё» — второй ряд кнопок на нижнем листе отнимает место у верха.
          if (find.byKey(const Key('call.more')).evaluate().isNotEmpty) {
            problems.where = '$tag, раскрыто «Ещё»';
            await tapAndSettle(tester, 'call.more');
            _expectFullSize(tester, problems.where);
            await tapAndSettle(tester, 'call.more');
          }

          problems.where = '$tag, клавиши донабора';
          await tapAndSettle(tester, 'call.keypad');
          _expectFullSize(tester, problems.where);
          await tapAndSettle(tester, 'call.keypadClose');

          // Оба на удержании (там, где кнопка удержания на виду).
          if (find.byKey(const Key('call.hold')).hitTestable().evaluate().isNotEmpty) {
            problems.where = '$tag, оба на удержании';
            await tapAndSettle(tester, 'call.hold');
            _expectFullSize(tester, problems.where);
            await tapAndSettle(tester, 'call.hold');
          }
          engine
            ..hangUp()
            ..hangUp();
          await settleFrames(tester);

          // «Сначала поговорить»: второй вызов ещё звонит — кнопки на месте, но неактивны.
          problems.where = '$tag, «Сначала поговорить»';
          await callAndAnswer(tester, '1002');
          engine.consult('1005');
          await settleFrames(tester);
          expect(tester.widget<ButtonStyleButton>(find.byKey(const Key('call.swap'))).onPressed, isNull, reason: tag);
          _expectFullSize(tester, problems.where);
          engine
            ..hangUp()
            ..hangUp();
          await settleFrames(tester);
        }
      }
    } finally {
      expect(problems.finish(), isEmpty);
    }
  });

  testWidgets('на одних значках кнопка по-прежнему названа для озвучки, а подпись видна в подсказке', (tester) async {
    if (!await requireRoboto(tester)) return;
    final semantics = tester.ensureSemantics();
    final engine = DemoEngine();
    await pumpApp(tester, saved: demoAccount, engine: (_) => engine, size: _small);
    containerOf(tester).read(pbxFeaturesProvider.notifier).set(const PbxFeatures(conferencePrefix: '*3'));
    await startTwoCalls(tester, engine);
    expect(_arrangement(tester), LabelsArrangement.iconsOnly);
    // Подписей не видно (их не нажать и не увидеть), но озвучка называет каждую кнопку.
    expect(find.text('Переключить').hitTestable(), findsNothing);
    for (final (key, label) in [
      ('call.swap', 'Переключить'),
      ('call.connect', 'Соединить'),
      ('call.merge', 'Объединить'),
    ]) {
      expect(
        tester.getSemantics(find.byKey(Key(key))),
        isSemantics(label: label, isButton: true, hasTapAction: true),
        reason: key,
      );
    }
    // Долгое нажатие показывает подсказку: подпись появляется второй раз — поверх экрана.
    expect(find.text('Соединить'), findsOneWidget);
    await tester.longPress(find.byKey(const Key('call.connect')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Соединить'), findsNWidgets(2), reason: 'подсказка с подписью');
    semantics.dispose();
  });

  testWidgets('390×844 по-русски: две кнопки — в один ряд с подписями, как прежде; три — в два ряда, с подписями', (
    tester,
  ) async {
    if (!await requireRoboto(tester)) return;
    for (final features in [PbxFeatures.none, const PbxFeatures(conferencePrefix: '*3')]) {
      final engine = DemoEngine();
      await pumpApp(tester, saved: demoAccount, engine: (_) => engine);
      containerOf(tester).read(pbxFeaturesProvider.notifier).set(features);
      await startTwoCalls(tester, engine);
      final three = features.canConference;
      expect(_arrangement(tester), three ? LabelsArrangement.rows : LabelsArrangement.oneRow);
      final labels = ['Переключить', 'Соединить', if (three) 'Объединить'];
      for (final label in labels) {
        expect(find.text(label).hitTestable(), findsOneWidget, reason: 'подпись «$label» видна');
      }
      final keys = ['call.swap', 'call.connect', if (three) 'call.merge'];
      for (final key in keys) {
        final rect = tester.getRect(find.byKey(Key(key)));
        expect(rect.height, 48, reason: key);
        expect(rect.width, greaterThanOrEqualTo(48), reason: key);
      }
      final swap = tester.getRect(find.byKey(const Key('call.swap')));
      final connect = tester.getRect(find.byKey(const Key('call.connect')));
      expect(connect.top, swap.top, reason: '«Переключить» и «Соединить» в одном ряду');
      if (three) {
        final merge = tester.getRect(find.byKey(const Key('call.merge')));
        expect(merge.top, swap.bottom, reason: '«Объединить» — во втором ряду');
        expect(merge.right, connect.right, reason: 'ряды прижаты к правому краю');
      }
      expect(tester.takeException(), isNull);
      engine
        ..hangUp()
        ..hangUp();
      await tester.pumpAndSettle();
    }
  });
}

// История по дням: «Сегодня», «Вчера», «Раньше» — и то, что «Сегодня» само сменяется после полуночи.
import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sado/core/models/history_entry.dart';
import 'package:sado/core/settings/settings_controller.dart';
import 'package:sado/core/theme/style_ids.dart';
import 'package:sado/core/utils/formatting.dart';
import 'package:sado/features/history/state/history_list.dart';
import 'package:sado/features/history/state/today_provider.dart';

import '../support/actions.dart';
import '../support/pump_app.dart';

HistoryEntry _entry(String number, DateTime at, {String? name, CallKind kind = CallKind.outgoing}) =>
    HistoryEntry(number: number, kind: kind, at: at, name: name);

String _show(HistoryListItem item) => switch (item) {
  HistoryDayItem(:final day) => '[${day.name}]',
  HistoryEntryItem(:final entry, :final name, :final day, :final first, :final last) =>
    '${name ?? entry.number}/${day.name}${first ? '^' : ''}${last ? r'$' : ''}',
};

void main() {
  final today = DateTime(2026, 3, 10);
  final entries = [
    _entry('1002', DateTime(2026, 3, 10, 14, 5), name: 'Азиз'),
    _entry('1004', DateTime(2026, 3, 10, 0, 1)),
    _entry('1005', DateTime(2026, 3, 9, 23, 59)),
    _entry('1006', DateTime(2026, 3, 1, 12)),
    _entry('1007', DateTime(2025, 12, 31, 12)),
  ];
  String? nameOf(String number, {bool dialed = false}) => number == '1005' ? 'Склад' : null;

  test('по дням: заголовки и отметки «первая / последняя» внутри каждого дня', () {
    final items = historyListOf(entries, today: today, byDay: true, nameOf: nameOf);
    expect(items.map(_show).toList(), [
      '[today]',
      'Азиз/today^',
      r'1004/today$',
      '[yesterday]',
      r'Склад/yesterday^$',
      '[earlier]',
      '1006/earlier^',
      r'1007/earlier$',
    ]);
  });

  test('одной группой: без заголовков, но день у каждой строки свой (от него зависит, как написать время)', () {
    final items = historyListOf(entries, today: today, byDay: false, nameOf: nameOf);
    expect(items.map(_show).toList(), [
      'Азиз/today^',
      '1004/today',
      'Склад/yesterday',
      '1006/earlier',
      r'1007/earlier$',
    ]);
  });

  test('наступил следующий день — те же звонки переезжают из «Сегодня» во «Вчера»', () {
    final next = historyListOf(entries, today: DateTime(2026, 3, 11), byDay: true, nameOf: nameOf);
    expect(next.map(_show).toList(), [
      '[yesterday]',
      'Азиз/yesterday^',
      r'1004/yesterday$',
      '[earlier]',
      'Склад/earlier^',
      '1006/earlier',
      r'1007/earlier$',
    ]);
    expect(historyListOf(const [], today: today, byDay: true, nameOf: nameOf), isEmpty);
  });

  // Таймеры внутри testWidgets ненастоящие: tester.pump(время) «проматывает» их мгновенно. Часы подставляем
  // свои (withClock): в этих тестах они нарочно идут не в ногу с таймерами.
  testWidgets('«сегодня» само обновляется в полночь, пока приложение открыто', (tester) {
    var now = DateTime(2026, 3, 10, 23, 59, 30);
    return withClock(Clock(() => now), () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final seen = <DateTime>[];
      container.listen(todayProvider, (_, day) => seen.add(day), fireImmediately: true);
      expect(seen, [DateTime(2026, 3, 10)]);

      // За секунду до полуночи ничего не меняется.
      now = DateTime(2026, 3, 10, 23, 59, 59);
      await tester.pump(const Duration(seconds: 29));
      expect(container.read(todayProvider), DateTime(2026, 3, 10));

      // Полночь прошла — день сменился без чьей-либо помощи.
      now = DateTime(2026, 3, 11, 0, 0, 1);
      await tester.pump(const Duration(seconds: 2));
      expect(container.read(todayProvider), DateTime(2026, 3, 11));
      expect(seen, [DateTime(2026, 3, 10), DateTime(2026, 3, 11)]);

      // И так каждую ночь: таймер заведён заново.
      now = DateTime(2026, 3, 12, 0, 0, 1);
      await tester.pump(const Duration(hours: 24));
      expect(container.read(todayProvider), DateTime(2026, 3, 12));
    });
  });

  testWidgets('таймер сработал чуть раньше полуночи — день не «убегает», а таймер заводится снова', (tester) {
    var now = DateTime(2026, 3, 10, 23, 59, 30);
    return withClock(Clock(() => now), () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container.listen(todayProvider, (_, _) {});

      // Таймер отработал, а часы телефона всё ещё показывают прежний день (часы и таймер идут не в ногу).
      now = DateTime(2026, 3, 10, 23, 59, 59, 900);
      await tester.pump(const Duration(seconds: 31));
      expect(container.read(todayProvider), DateTime(2026, 3, 10));

      now = DateTime(2026, 3, 11, 0, 0, 0, 500);
      await tester.pump(const Duration(seconds: 1));
      expect(container.read(todayProvider), DateTime(2026, 3, 11));
    });
  });

  testWidgets('приложение было свёрнуто через полночь — день пересчитывается при возврате', (tester) {
    var now = DateTime(2026, 3, 10, 18);
    return withClock(Clock(() => now), () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container.listen(todayProvider, (_, _) {});
      expect(container.read(todayProvider), DateTime(2026, 3, 10));

      // Телефон спал: таймер не сработал (время в тесте не проматываем), а на часах уже послезавтра.
      now = DateTime(2026, 3, 12, 9);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      expect(container.read(todayProvider), DateTime(2026, 3, 10), reason: 'свёрнутое приложение не пересчитывает');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      expect(container.read(todayProvider), DateTime(2026, 3, 12));

      // Вернулись в тот же день — ничего не пересчитывается.
      final same = container.read(todayProvider);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      expect(identical(container.read(todayProvider), same), isTrue);
    });
  });

  testWidgets('на экране: в «Материале» история разбита на «Сегодня», «Вчера» и «Раньше»', (tester) async {
    final now = DateTime.now();
    DateTime noon(int daysAgo) => DateTime(now.year, now.month, now.day - daysAgo, 12);
    await pumpApp(
      tester,
      saved: {
        ...realAccount,
        'history': jsonEncode([
          _entry('1002', noon(0), name: 'Азиз Каримов').toJson(),
          _entry('1004', noon(1), name: 'Дильноза').toJson(),
          _entry('1005', noon(5), name: 'Шерзод').toJson(),
        ]),
      },
      savedPassword: 'secret',
    );
    containerOf(tester).read(settingsProvider.notifier).setStyle(SadoStyleId.material);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(tabKey(AppTab.history)));
    await tester.pumpAndSettle();

    expect(find.text('Сегодня'), findsOneWidget);
    expect(find.text('Вчера'), findsOneWidget);
    expect(find.text('Раньше'), findsOneWidget);
    // Заголовки стоят над своими звонками.
    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(top('Сегодня'), lessThan(top('Азиз Каримов')));
    expect(top('Азиз Каримов'), lessThan(top('Вчера')));
    expect(top('Вчера'), lessThan(top('Дильноза')));
    expect(top('Дильноза'), lessThan(top('Раньше')));
    expect(top('Раньше'), lessThan(top('Шерзод')));
    expect(containerOf(tester).read(historyListProvider(true)).whereType<HistoryDayItem>().map((d) => d.day), [
      DayLabel.today,
      DayLabel.yesterday,
      DayLabel.earlier,
    ]);
  });
}

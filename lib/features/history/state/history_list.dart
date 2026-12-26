import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/history_entry.dart';
import '../../../core/utils/formatting.dart';
import '../../contacts/state/contact_names.dart';
import 'history_controller.dart';
import 'missed_only_controller.dart';
import 'today_provider.dart';

/// Одна строка списка истории на экране: заголовок дня или звонок.
///
/// Список «плоский» — заголовок, звонок, звонок, заголовок… — чтобы экран строил только видимые строки
/// (`ListView.builder`).
@immutable
sealed class HistoryListItem {
  const HistoryListItem();
}

/// Заголовок дня: «Сегодня», «Вчера» или «Раньше» (слова подставляет экран: они зависят от языка).
class HistoryDayItem extends HistoryListItem {
  const HistoryDayItem(this.day);

  final DayLabel day;
}

/// Звонок в списке.
class HistoryEntryItem extends HistoryListItem {
  const HistoryEntryItem(this.entry, {required this.name, required this.day, required this.first, required this.last});

  final HistoryEntry entry;

  /// Имя для показа: из самой записи, а если его там нет — из контактов; null — номер никому не известен.
  final String? name;

  /// К какому дню относится звонок: от этого зависит, как написать время («12:40», «вчера» или дата).
  final DayLabel day;

  /// Первая и последняя ли это строка своей группы: по ним экран рисует разделители и углы карточки.
  final bool first;
  final bool last;
}

/// Раскладывает историю в список строк. [byDay] — с заголовками дней (так в стиле «Материал»), иначе все
/// звонки идут одной группой. [today] — полночь, с которой начался сегодняшний день.
List<HistoryListItem> historyListOf(
  List<HistoryEntry> entries, {
  required DateTime today,
  required bool byDay,
  required String? Function(String number, {bool dialed}) nameOf,
}) {
  HistoryEntryItem row(HistoryEntry e, DayLabel day, {required bool first, required bool last}) => HistoryEntryItem(
    e,
    name: e.name ?? nameOf(e.number, dialed: e.kind == CallKind.outgoing),
    day: day,
    first: first,
    last: last,
  );

  if (!byDay) {
    return [
      for (var i = 0; i < entries.length; i++)
        row(entries[i], dayLabelOf(entries[i].at, today), first: i == 0, last: i == entries.length - 1),
    ];
  }
  final days = <DayLabel, List<HistoryEntry>>{};
  for (final e in entries) {
    (days[dayLabelOf(e.at, today)] ??= []).add(e);
  }
  return [
    for (final day in DayLabel.values)
      if (days[day] case final group?) ...[
        HistoryDayItem(day),
        for (var i = 0; i < group.length; i++) row(group[i], day, first: i == 0, last: i == group.length - 1),
      ],
  ];
}

/// Строки экрана истории: с учётом фильтра «Пропущенные» и, если [byDay], с разбивкой по дням.
///
/// Пересчитывается, когда появляется новый звонок, переключают фильтр, меняются имена в контактах (сохранили
/// контакт — имя в истории появилось) или наступает следующий день (`todayProvider`): вчерашние звонки
/// сами переезжают из «Сегодня» во «Вчера».
final historyListProvider = Provider.family<List<HistoryListItem>, bool>((ref, byDay) {
  final all = ref.watch(historyProvider);
  final missedOnly = ref.watch(missedOnlyProvider);
  return historyListOf(
    missedOnly
        ? [
            for (final e in all)
              if (e.kind == CallKind.missed) e,
          ]
        : all,
    today: ref.watch(todayProvider),
    byDay: byDay,
    nameOf: ref.watch(contactNamesProvider).nameOf,
  );
});

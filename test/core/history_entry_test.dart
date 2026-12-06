import 'package:flutter_test/flutter_test.dart';
import 'package:sado/core/models/history_entry.dart';
import 'package:sado/core/utils/formatting.dart';

void main() {
  test('история: запись переживает сохранение и чтение', () {
    final e = HistoryEntry(name: 'Склад', number: '1010', kind: CallKind.missed, at: DateTime(2026, 11, 14, 12, 40));
    final back = HistoryEntry.fromJson(e.toJson());
    expect((back.name, back.number, back.kind, back.seconds, back.at), (e.name, e.number, e.kind, 0, e.at));
    expect(dayLabelOf(DateTime(2026, 11, 14, 0, 5), DateTime(2026, 11, 14, 23)), DayLabel.today);
    expect(dayLabelOf(DateTime(2026, 11, 13, 23, 59), DateTime(2026, 11, 14, 0, 1)), DayLabel.yesterday);
    expect(dayLabelOf(DateTime(2026, 11, 10), DateTime(2026, 11, 14)), DayLabel.earlier);
    expect(splitDuration(42), (value: 42, minutes: false));
    expect(splitDuration(240), (value: 4, minutes: true));
  });
}

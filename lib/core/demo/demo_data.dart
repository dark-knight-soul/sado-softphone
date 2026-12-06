// Демонстрационные контакты и история для учётной записи `demo`.

import 'package:clock/clock.dart';

import '../models/contact.dart';
import '../models/history_entry.dart';

const demoContacts = <Contact>[
  Contact(name: 'Азиз Каримов', number: '1002', presence: Presence.free),
  Contact(name: 'Дилноза Юсупова', number: '1004', presence: Presence.busy),
  Contact(name: 'Малика Тошева', number: '1006', presence: Presence.free),
  Contact(name: 'Шерзод Рахимов', number: '1005', presence: Presence.offline),
  Contact(name: 'Склад', number: '1010', isGroup: true),
  Contact(name: 'Бухгалтерия', number: '1020', isGroup: true),
  Contact(name: 'Касса', number: '1030', isGroup: true),
];

/// Кто «звонит», когда в демонстрации нажимают «Показать входящий звонок» (первый из образца контактов).
const demoCallerNumber = '1002';
const demoCallerName = 'Азиз Каримов';

/// Образец истории: времена считаются от текущего момента, чтобы список всегда выглядел свежим.
List<HistoryEntry> demoHistory() {
  final now = clock.now();
  DateTime ago({int minutes = 0, int days = 0}) => now.subtract(Duration(minutes: minutes, days: days));
  return [
    HistoryEntry(name: 'Азиз Каримов', number: '1002', kind: CallKind.outgoing, seconds: 240, at: ago(minutes: 1)),
    HistoryEntry(name: 'Дилноза Юсупова', number: '1004', kind: CallKind.missed, at: ago(minutes: 2)),
    HistoryEntry(name: 'Склад', number: '1010', kind: CallKind.incoming, seconds: 75, at: ago(minutes: 3)),
    HistoryEntry(number: '905550122', kind: CallKind.incoming, seconds: 720, at: ago(days: 1)),
    HistoryEntry(name: 'Бухгалтерия', number: '1020', kind: CallKind.outgoing, seconds: 130, at: ago(days: 1)),
    HistoryEntry(name: 'Шерзод Рахимов', number: '1005', kind: CallKind.missed, at: ago(days: 3)),
  ];
}

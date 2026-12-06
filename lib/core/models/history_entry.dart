enum CallKind { outgoing, incoming, missed }

class HistoryEntry {
  const HistoryEntry({required this.number, required this.kind, required this.at, this.name, this.seconds = 0});

  factory HistoryEntry.fromJson(Map<String, dynamic> json) => HistoryEntry(
    name: json['name'] as String?,
    number: json['number'] as String,
    kind: CallKind.values.asNameMap()[json['kind']] ?? CallKind.outgoing,
    seconds: (json['seconds'] as num?)?.toInt() ?? 0,
    at: DateTime.fromMillisecondsSinceEpoch((json['at'] as num).toInt()),
  );

  final String? name;
  final String number;
  final CallKind kind;

  /// Длительность разговора в секундах (0 — разговора не было).
  final int seconds;

  /// Когда звонок закончился.
  final DateTime at;

  Map<String, dynamic> toJson() => {
    if (name != null) 'name': name,
    'number': number,
    'kind': kind.name,
    'seconds': seconds,
    'at': at.millisecondsSinceEpoch,
  };
}

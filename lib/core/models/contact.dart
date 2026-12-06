enum Presence { free, busy, offline }

class Contact {
  const Contact({required this.name, required this.number, this.presence, this.isGroup = false});

  factory Contact.fromJson(Map<String, dynamic> json) =>
      Contact(name: json['name'] as String, number: json['number'] as String);

  final String name;
  final String number;

  /// Статус сотрудника; у отделов его нет.
  final Presence? presence;
  final bool isGroup;

  Map<String, dynamic> toJson() => {'name': name, 'number': number};
}

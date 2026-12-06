// Как показывать номера, длительность разговора и время.

final _nineDigits = RegExp(r'^\d{9}$');

/// Делает номер читаемым: девять цифр (номер в Узбекистане без кода страны)
/// показывает как «90 123 45 67», остальное не трогает.
String formatNumber(String raw) {
  if (!_nineDigits.hasMatch(raw)) return raw;
  return '${raw.substring(0, 2)} ${raw.substring(2, 5)} ${raw.substring(5, 7)} ${raw.substring(7)}';
}

/// Сколько длился разговор: «42 сек» или «4 мин» — слова подставляет вызывающий.
({int value, bool minutes}) splitDuration(int seconds) =>
    seconds < 60 ? (value: seconds, minutes: false) : (value: (seconds / 60).round(), minutes: true);

enum DayLabel { today, yesterday, earlier }

/// К какому дню относится время относительно [now] — чтобы показать «12:40», «вчера» или дату.
///
/// Дни считаем по календарю, а не по часам между местными полуночами: в день перевода часов в сутках 23 или
/// 25 часов, и «вчера» оказалось бы «сегодня» (23 часа — это ноль полных суток). Поэтому обе даты
/// переносим в UTC — там часы не переводят, и между полуночами всегда ровно 24 часа.
DayLabel dayLabelOf(DateTime at, DateTime now) {
  final days = DateTime.utc(now.year, now.month, now.day).difference(DateTime.utc(at.year, at.month, at.day)).inDays;
  if (days <= 0) return DayLabel.today;
  return days == 1 ? DayLabel.yesterday : DayLabel.earlier;
}

String twoDigits(int n) => n.toString().padLeft(2, '0');

/// Длиннее имя или номер звонящего не показываем и не храним.
const maxRemoteText = 80;

/// Управляющие знаки и переводы строки — на их место ставим пробел.
final _control = RegExp('[\\u0000-\\u001F\\u007F-\\u009F\\u2028\\u2029]');

/// Невидимые знаки и знаки, меняющие направление письма, — убираем: с ними имя на экране читалось бы не так,
/// как прислано.
final _hidden = RegExp('[\\u00AD\\u061C\\u200B\\u200E\\u200F\\u202A-\\u202E\\u2060-\\u2069\\uFEFF]');

/// Имя или номер, присланные звонящим. Что в них — решает он сам, поэтому перед показом текст чистим и обрезаем:
/// мегабайтное имя подвесило бы экран, уведомление и историю.
String cleanRemoteText(String? raw) {
  if (raw == null) return '';
  // Сначала грубо обрезаем: чистить мегабайты незачем.
  final head = raw.length > maxRemoteText * 8 ? raw.substring(0, maxRemoteText * 8) : raw;
  final clean = head.replaceAll(_control, ' ').replaceAll(_hidden, '').trim();
  // Режем по знакам, а не по половинкам: иначе от смайлика в конце осталась бы испорченная половина.
  return clean.length <= maxRemoteText ? clean : String.fromCharCodes(clean.runes.take(maxRemoteText)).trim();
}

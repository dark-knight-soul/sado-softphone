import '../models/account.dart';

/// Адрес АТС, как его вводят или присылают ссылкой: имя, IPv4 или IPv6 в скобках, порт и путь; перед ними может
/// стоять `ws://` или `wss://`. Больше ничего: «@», «\», «?» и «#» позволяют показать человеку одно имя сервера,
/// а подключиться к другому (`wss://pbx.example.com@чужой.сервер/ws`).
final _address = RegExp(
  r'^(wss?://)?((?:[A-Za-z0-9_][A-Za-z0-9._-]*|\[[0-9A-Fa-f:.]+\])(?::[0-9]{1,5})?(?:/[A-Za-z0-9._~/%+=:,-]*)?)$',
  caseSensitive: false,
);

/// Проверяет адрес сервера и возвращает его в том виде, в каком он идёт дальше (схема строчными буквами);
/// null — это не адрес АТС.
String? cleanServerAddress(String raw) {
  final match = _address.firstMatch(raw.trim());
  if (match == null) return null;
  final clean = '${(match[1] ?? '').toLowerCase()}${match[2]}';
  // Последнее слово — за тем же разбором, которым пользуется само подключение.
  return serverHost(clean) == null ? null : clean;
}

/// Куда на самом деле подключится приложение по адресу [server]: имя сервера и порт, если он задан.
/// null — по такому адресу подключиться нельзя.
String? serverHost(String server) {
  final uri = Uri.tryParse(Account(server: server, number: '').wsUrl);
  if (uri == null || uri.host.isEmpty || uri.userInfo.isNotEmpty) return null;
  return uri.authority;
}

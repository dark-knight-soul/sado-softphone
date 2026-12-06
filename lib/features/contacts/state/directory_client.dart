/// Представился ли сервер справочником SADO: в заголовке `WWW-Authenticate` — способ входа Basic
/// и область (realm) «sado». Остальные параметры заголовка (например, кодировка) значения не имеют.
bool isSadoChallenge(String? header) {
  if (header == null) return false;
  final value = header.trim();
  if (!RegExp(r'^basic(\s|$)', caseSensitive: false).hasMatch(value)) return false;
  final realm = RegExp(r'realm\s*=\s*("([^"]*)"|[^,\s]+)', caseSensitive: false).firstMatch(value);
  if (realm == null) return false;
  return (realm.group(2) ?? realm.group(1))!.toLowerCase() == 'sado';
}

/// Что ответил сервер на запрос справочника.
sealed class DirectoryReply {
  const DirectoryReply();
}

class DirectoryLoaded extends DirectoryReply {
  const DirectoryLoaded(this.body, this.etag);

  final String body;
  final String? etag;
}

/// С прошлого раза ничего не изменилось.
class DirectoryNotModified extends DirectoryReply {
  const DirectoryNotModified();
}

/// Сервер не принял номер и пароль. Повторять нельзя: за несколько отказов он блокирует адрес.
class DirectoryDenied extends DirectoryReply {
  const DirectoryDenied();
}

/// Сервер временно заблокировал адрес за частые отказы во входе.
class DirectoryBlocked extends DirectoryReply {
  const DirectoryBlocked();
}

/// Справочника на этом сервере нет (или там совсем другой сервер).
class DirectoryAbsent extends DirectoryReply {
  const DirectoryAbsent();
}

/// До сервера не достучались: нет сети, не тот сертификат, таймаут.
class DirectoryUnreachable extends DirectoryReply {
  const DirectoryUnreachable();
}

/// Запросы к справочнику. В тестах подменяется.
abstract class DirectoryClient {
  /// Проба БЕЗ номера и пароля: отвечает ли сервер как справочник SADO (отказом с пометкой «sado»).
  /// true — да, false — нет, null — узнать не удалось (сеть). Пароль отправляется только после «да»:
  /// на том же адресе может стоять посторонний сайт, и ему пароль от телефонии знать незачем.
  Future<bool?> probe(Uri url);

  Future<DirectoryReply> fetch(Uri url, {required String number, required String password, String? etag});
}

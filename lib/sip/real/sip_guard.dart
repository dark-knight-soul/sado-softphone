import 'package:sip_ua/sip_ua.dart' as sip;
// Разбор сообщений АТС и сокет sip_ua наружу не отдаёт. Версия пакета закреплена.
// ignore: implementation_imports
import 'package:sip_ua/src/constants.dart' show SipMethod;
// ignore: implementation_imports
import 'package:sip_ua/src/parser.dart' as parser;
// ignore: implementation_imports
import 'package:sip_ua/src/sip_message.dart' show IncomingMessage, IncomingResponse;

import '../../core/diagnostics/diagnostics_log.dart';

// Сообщения АТС, на которых библиотека звонков ломается, исправляем или не пропускаем раньше, чем она их увидит.

/// Самый долгий срок сеанса (Session-Expires), который принимаем от АТС, в секундах. Обычно это 90–1800.
const _maxSessionExpires = 86400;

/// Соединения, на которых проверка уже стоит.
final _guarded = Expando<bool>();

/// Ставит [saferSipText] на приём сообщений соединения, по которому идёт звонок [sipCall]. До сокета иначе не
/// добраться: библиотека отдаёт его только через звонок. Ответов на наш вызов в этот миг ещё нет, а вот первый
/// входящий уже разобран — у него срок сеанса поправляем на месте. [isLive] — идёт ли сейчас звонок с таким id.
void guardIncoming(sip.Call sipCall, {required bool Function(String id) isLive}) {
  try {
    final session = sipCall.session;
    final Object? request = session.request;
    if (request is sip.IncomingRequest && (request.session_expires ?? 0) > _maxSessionExpires) {
      request.session_expires = _maxSessionExpires;
    }
    final transport = session.ua.socketTransport;
    if (transport == null || _guarded[transport] == true) return;
    _guarded[transport] = true;
    final deliver = transport.ondata;
    transport.ondata = (from, text) {
      final safe = saferSipText(text, isLive: isLive);
      if (safe != null) deliver(from, safe);
    };
  } catch (e, stack) {
    diagnosticsLog.error('guardIncoming', e, stack: stack, text: 'проверка сообщений АТС не поставлена');
  }
}

/// Сообщение АТС [text], с которым библиотека справится; null — не показывать его ей вовсе.
///  - Срок сеанса не больше суток: на огромном числе её таймер переполнялся бы и срабатывал без остановки
///    (rtc_session.dart, _runSessionTimer()).
///  - Из ответа на вызов убрано описание, которое ей не разобрать, или где нет ни одной строки «m=». Иначе она падает,
///    уже считая вызов отвеченным (там же, _receiveInviteResponse(): `sdp['media'][0]`), и вызов не завершить. Ответ
///    без описания она обрабатывает как надо: кладёт трубку и сообщает о сбое.
///  - Новый вызов с номером звонка, который уже идёт, не пропускаем: библиотека записала бы его поверх прежнего
///    (ua.dart, newRTCSession()), и конец нового убрал бы с экрана прежний — а микрофон прежнего остался бы включён.
///
/// Читает сообщение тот же разбор, что у самой библиотеки: свой видел бы заголовки иначе (перенос строки, лишние
/// пробелы), и негодное значение прошло бы мимо. Годное сообщение остаётся буква в букву.
String? saferSipText(String text, {bool Function(String id)? isLive}) {
  // Проверка связи: пустые строки.
  if (text.trim().isEmpty) return text;
  try {
    final message = parser.parseMessage(text, null);
    // Такое библиотека отбросит сама.
    if (message == null) return text;
    if (message is! IncomingResponse && message.method == SipMethod.INVITE && message.to_tag == null) {
      if (isLive?.call('${message.call_id}${message.from_tag}') ?? false) {
        diagnosticsLog.note('SipGuard', 'повторный вызов с номером идущего звонка не принят');
        return null;
      }
    }
    if (_fits(message)) return text;
    final fixed = _repair(text, dropBody: !_bodyFits(message));
    final again = parser.parseMessage(fixed, null);
    if (again != null && _fits(again)) return fixed;
    diagnosticsLog.note('SipGuard', 'негодное сообщение АТС не принято');
  } catch (e, stack) {
    // На нём споткнулась бы и библиотека.
    diagnosticsLog.error('SipGuard', e, stack: stack, text: 'сообщение АТС не разобрать');
  }
  return null;
}

bool _fits(IncomingMessage message) => (message.session_expires ?? 0) <= _maxSessionExpires && _bodyFits(message);

/// Описание в ответе на вызов библиотека разберёт (или его там нет).
bool _bodyFits(IncomingMessage message) {
  if (message is! IncomingResponse || message.method != SipMethod.INVITE) return true;
  if ((message.body ?? '').isEmpty) return true;
  try {
    final Object? media = message.parseSDP()?['media'];
    return media is List && media.isNotEmpty;
  } catch (_) {
    // без журнала: описание уберём, и о несостоявшемся вызове сообщит сама библиотека — это попадёт в журнал.
    return false;
  }
}

String _repair(String text, {required bool dropBody}) {
  final cut = text.indexOf('\r\n\r\n');
  final head = text
      .substring(0, cut)
      // Значение могли перенести на новую строку.
      .replaceAll(RegExp(r'\r\n[ \t]+'), ' ')
      .replaceAllMapped(_sessionExpires, (m) => '${m[1]}$_maxSessionExpires');
  if (!dropBody) return '$head${text.substring(cut)}';
  // Длину тоже поправляем: сообщение короче заявленного библиотека выбрасывает целиком (sanity_check.dart).
  return '${head.replaceAllMapped(_contentLength, (m) => '${m[1]}0')}\r\n\r\n';
}

/// «x» — короткое имя того же заголовка (RFC 4028).
final _sessionExpires = RegExp(r'^((?:session-expires|x)[ \t]*:\s*)\d{5,}', caseSensitive: false, multiLine: true);
final _contentLength = RegExp(r'^((?:content-length|l)[ \t]*:\s*)\d+', caseSensitive: false, multiLine: true);

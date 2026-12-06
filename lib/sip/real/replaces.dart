import 'package:flutter/foundation.dart';
import 'package:sip_ua/sip_ua.dart' as sip;

import '../../core/diagnostics/diagnostics_log.dart';

/// Какие метки поставить в заголовок Replaces при переводе с консультацией.
///
/// [fromTag] и [toTag] — метки из заголовков From и To исходного INVITE этого звонка (так их хранит sip_ua).
/// В Replaces to-tag должен быть меткой АТС, а from-tag — нашей: АТС ищет разговор именно так
/// (RFC 3891; в Asterisk — `pjsip_ua_find_dialog(call_id, свой тег, чужой тег)`).
/// Когда звонили мы, наша метка стоит в From; когда звонили нам — в To, поэтому для входящего метки
/// меняются местами. Вынесено в отдельную функцию, чтобы это правило было закреплено тестом:
/// ошибка здесь проявляется только на живой АТС — «Соединить» молча не срабатывает.
@visibleForTesting
({String toTag, String fromTag}) replacesTags({
  required bool incoming,
  required String fromTag,
  required String toTag,
}) => incoming ? (toTag: fromTag, fromTag: toTag) : (toTag: toTag, fromTag: fromTag);

/// Что нужно sip_ua, чтобы собрать заголовок Replaces (refer_subscriber.dart, sendRefer: читает у объекта
/// call_id, to_tag и from_tag). Саму сессию передать нельзя: у RTCSession нет поля call_id.
///
/// По RFC 3891 to-tag — метка той стороны, которая получит Replaces (у нас это АТС), from-tag — наша.
/// У RTCSession from_tag/to_tag — метки из заголовков From/To исходного INVITE, поэтому для звонка,
/// который пришёл к нам, их нужно поменять местами.
class ReplacesOf {
  ReplacesOf(this.call_id, this.to_tag, this.from_tag);

  // Имена полей — как их читает sip_ua, поэтому не в принятом в Dart стиле.
  // ignore: non_constant_identifier_names
  final String call_id;
  // ignore: non_constant_identifier_names
  final String to_tag;
  // ignore: non_constant_identifier_names
  final String from_tag;

  /// Собирает метки из сессии sip_ua; null — у сессии их ещё нет.
  ///
  /// [session] — без типа: класс сессии (RTCSession) sip_ua наружу не отдаёт, а её поле `request` — dynamic
  /// и в самой библиотеке. Поэтому обращения к полям ниже анализатор не проверяет (правило avoid_dynamic_calls
  /// выключено построчно): поля не окажется — ошибку поймает try/catch и запишет в журнал. Сборку меток
  /// проверяют test/sip/sip_transfer_test.dart и replaces_test.dart с подделкой сессии.
  static ReplacesOf? from(dynamic session) {
    try {
      // ignore: avoid_dynamic_calls
      final callId = session.request?.call_id as String?;
      // ignore: avoid_dynamic_calls
      final fromTag = session.from_tag as String?;
      // ignore: avoid_dynamic_calls
      final toTag = session.to_tag as String?;
      if (callId == null || fromTag == null || toTag == null) return null;
      // ignore: avoid_dynamic_calls
      final incoming = session.direction == sip.Direction.incoming;
      final tags = replacesTags(incoming: incoming, fromTag: fromTag, toTag: toTag);
      return ReplacesOf(callId, tags.toTag, tags.fromTag);
    } catch (e, stack) {
      diagnosticsLog.error('ReplacesOf.from', e, stack: stack, text: 'метки звонка для перевода не прочитаны');
      return null;
    }
  }
}

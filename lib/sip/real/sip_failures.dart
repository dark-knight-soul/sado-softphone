import 'package:sip_ua/sip_ua.dart' as sip;

import '../models/call_failure.dart';

/// Переводит причину, по которой звонок не состоялся (событие FAILED от sip_ua), в понятную человеку.
/// null — сбоя «для показа» нет (например, мы сами отменили вызов или собеседник не дождался ответа).
///
/// [wasIncoming] — сорвавшийся звонок был входящим.
CallFailure? callFailureOf(sip.CallState state, {required bool wasIncoming}) {
  final code = state.cause?.status_code;
  final cause = state.cause?.cause;
  if (cause == 'Canceled') {
    // Так библиотека называет любое завершение исходящего вызова до ответа — в том числе своё собственное,
    // когда во время вызова пропала сеть: оборвалось соединение с сервером (rtc_session.dart, onTransportError():
    // terminate() с кодом 500) или сервер так и не ответил на вызов за 32 секунды (onRequestTimeout(): код 408).
    // До ответа terminate() превращает это в «Canceled» от нашего имени с тем же кодом. Без этой проверки экран
    // вызова при пропаже сети молча исчезал.
    // Нашу отмену («Завершить») и остановку библиотеки (ua.dart, stop()) отличает код: там terminate() зовут
    // без кода, и он становится 100. Отмена звонящим входящего звонка приходит «от собеседника» (код 487).
    final lostNetwork = state.originator == sip.Originator.local && (code == 408 || code == 500);
    return lostNetwork ? CallFailure.offline : null;
  }
  // Сбой на самом телефоне: библиотека не смогла составить или принять описание звонка (rtc_session.dart:
  // «Can't create local SDP», «SetRemoteDescription(offer) failed»). Приходит он «от нашего имени» или «от системы»,
  // а у входящего — только после нажатия «Ответить», поэтому проверяем его раньше общих правил ниже: иначе экран
  // звонка просто гас бы без объяснения. Отдельной причины для такого сбоя нет — показываем общую.
  if (cause == 'WebRTC Error') return CallFailure.other;
  // Мы нажали «Ответить», а ответ до АТС не дошёл: соединение с сервером оборвалось (rtc_session.dart, answer():
  // «Transport Error» от имени системы). Других случаев у этой причины в несостоявшемся звонке нет: при пропаже
  // сети во время исходящего вызова библиотека присылает «Canceled» (см. выше).
  if (cause == 'Connection Error') return CallFailure.offline;
  if (state.originator == sip.Originator.local && cause != 'User Denied Media Access') return null;
  if (wasIncoming && cause != 'User Denied Media Access') return null;
  if (cause == 'User Denied Media Access') return CallFailure.micDenied;
  // Дальше — отказы другой стороны на наш вызов. Причину библиотека выводит из кода ответа (utils.dart,
  // sipErrorCause(); таблица — constants.dart, SIP_ERROR_CAUSES), поэтому название и код приходят парой.
  if (cause == 'Busy' || code == 486 || code == 600) return CallFailure.busy;
  if (cause == 'Rejected' || code == 603 || code == 403) return CallFailure.rejected;
  // «Не отвечает» (408) библиотека относит к «Unavailable» — различаем по коду, поэтому он проверяется раньше.
  if (code == 408) return CallFailure.noAnswer;
  if (cause == 'Unavailable' || cause == 'Not Found' || code == 480 || code == 404) return CallFailure.unavailable;
  return CallFailure.other;
}

/// Почему оборвался уже соединённый разговор (событие ENDED от sip_ua). null — разговор закончился обычным
/// путём: трубку положили мы или собеседник.
///
/// Обычный конец библиотека всегда называет «Terminated»: и наше «Завершить», и остановку библиотеки, и «конец
/// связи» (BYE) от собеседника (rtc_session.dart, terminate(): причина по умолчанию; _receiveRequest(): BYE).
/// Любая другая причина — это разговор, который библиотека завершила сама из-за сбоя (в terminate() причина тогда
/// передана явно):
///  - «RTP Timeout» — звук перестал доходить (ICE Connection Failed);
///  - «Connection Error», «Request Timeout» — соединение с сервером оборвалось или сервер не ответил, пока шёл
///    обмен с АТС (удержание, обновление сессии); «Request Timeout» ещё и когда АТС вовремя не обновила сессию;
///  - «No ACK» — АТС не подтвердила наш ответ на звонок;
///  - «WebRTC Error» — не удалось удержать или снять с удержания («Hold Failed»), «Dialog Error», «Missing SDP»,
///    «Bad Media Description» — сбой согласования.
/// Без сообщения экран разговора в таких случаях просто исчезал.
CallFailure? callEndFailureOf(sip.CallState state) {
  final cause = state.cause?.cause;
  if (cause == null || cause == 'Terminated') return null;
  const network = {'RTP Timeout', 'Connection Error', 'Request Timeout', 'No ACK'};
  return network.contains(cause) ? CallFailure.offline : CallFailure.other;
}

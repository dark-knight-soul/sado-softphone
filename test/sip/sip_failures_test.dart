// Перевод причины сбоя из языка библиотеки звонков в причину, которую видит человек.
//
// Таблицы составлены по тому, что sip_ua 1.1.0 действительно присылает (rtc_session.dart): у каждой строки —
// откуда в библиотеке берётся такое событие. Названия причин — constants.dart (Causes), а у отказов другой стороны
// название выводится из кода ответа (utils.dart, sipErrorCause(); таблица SIP_ERROR_CAUSES).
import 'package:flutter_test/flutter_test.dart';
import 'package:sado/sip/models/call_failure.dart';
import 'package:sado/sip/real/sip_failures.dart';
import 'package:sip_ua/sip_ua.dart' as sip;
// ignore: implementation_imports
import 'package:sip_ua/src/event_manager/events.dart' show ErrorCause;

const _local = sip.Originator.local;
const _remote = sip.Originator.remote;
const _system = sip.Originator.system;

sip.CallState _failed(String? cause, int? code, sip.Originator? originator) => sip.CallState(
  sip.CallStateEnum.FAILED,
  originator: originator,
  cause: cause == null && code == null ? null : ErrorCause(cause: cause, status_code: code),
);

sip.CallState _ended(String? cause, int? code, sip.Originator originator) => sip.CallState(
  sip.CallStateEnum.ENDED,
  originator: originator,
  cause: cause == null && code == null ? null : ErrorCause(cause: cause, status_code: code),
);

String _name(sip.Originator? o) => switch (o) {
  _local => 'мы',
  _remote => 'собеседник',
  _system => 'система',
  _ => '—',
};

void main() {
  group('исходящий вызов не состоялся (FAILED)', () {
    for (final (cause, code, originator, expected, where) in <(String, int, sip.Originator, CallFailure?, String)>[
      // Ответ другой стороны: _receiveInviteResponse() → sipErrorCause(код).
      ('Busy', 486, _remote, CallFailure.busy, 'занято'),
      ('Busy', 600, _remote, CallFailure.busy, 'занято везде'),
      ('Rejected', 603, _remote, CallFailure.rejected, 'отклонено'),
      ('Rejected', 403, _remote, CallFailure.rejected, 'запрещено'),
      ('Unavailable', 408, _remote, CallFailure.noAnswer, 'не ответил вовремя (408 входит в «Unavailable»)'),
      ('Unavailable', 480, _remote, CallFailure.unavailable, 'временно недоступен'),
      ('Unavailable', 410, _remote, CallFailure.unavailable, 'номера больше нет'),
      ('Not Found', 404, _remote, CallFailure.unavailable, 'номер не найден'),
      ('Not Found', 604, _remote, CallFailure.unavailable, 'номер не найден нигде'),
      ('Address Incomplete', 484, _remote, CallFailure.other, 'номер набран не полностью'),
      ('Incompatible SDP', 488, _remote, CallFailure.other, 'не договорились о звуке'),
      ('Authentication Error', 407, _remote, CallFailure.other, 'АТС не приняла пароль на вызов'),
      ('Redirected', 302, _remote, CallFailure.other, 'переадресация'),
      ('SIP Failure Code', 500, _remote, CallFailure.other, 'ошибка АТС'),
      ('SIP Failure Code', 503, _remote, CallFailure.other, 'АТС перегружена'),
      // Ответ 2xx без описания звонка: _acceptAndTerminate() + _failed(remote, 400, «Bad Media Description»).
      ('Bad Media Description', 400, _remote, CallFailure.other, 'ответ без описания звонка'),
      ('Bad Media Description', 488, _remote, CallFailure.other, 'описание из ответа не применилось'),
      // Сбой на нашей стороне: _sendInitialRequest().
      ('WebRTC Error', 500, _local, CallFailure.other, 'не удалось составить описание звонка'),
      ('User Denied Media Access', 500, _local, CallFailure.micDenied, 'нет доступа к микрофону'),
      // terminate() до ответа — всегда «Canceled» от нашего имени; различает код.
      ('Canceled', 100, _local, null, 'мы нажали «Завершить» или остановили библиотеку (кода нет → 100)'),
      ('Canceled', 500, _local, CallFailure.offline, 'оборвалось соединение с сервером (onTransportError)'),
      ('Canceled', 408, _local, CallFailure.offline, 'сервер не ответил на вызов за 32 с (onRequestTimeout)'),
    ]) {
      test('$where: «$cause» $code от «${_name(originator)}» → ${expected?.name ?? 'не сбой'}', () {
        expect(callFailureOf(_failed(cause, code, originator), wasIncoming: false), expected);
      });
    }

    test('мы сами отменили вызов с кодом (снятие лишнего вызова — «занято»/«отклонено») — не сбой', () {
      for (final code in [486, 603]) {
        expect(callFailureOf(_failed('Canceled', code, _local), wasIncoming: false), isNull, reason: '$code');
      }
    });

    test('причина не названа вовсе → «другое»', () {
      expect(callFailureOf(_failed(null, null, _remote), wasIncoming: false), CallFailure.other);
      expect(callFailureOf(_failed(null, null, null), wasIncoming: false), CallFailure.other);
    });

    test('название причины главнее кода', () {
      expect(callFailureOf(_failed('Busy', 603, _remote), wasIncoming: false), CallFailure.busy);
    });
  });

  group('входящий звонок не состоялся (FAILED)', () {
    for (final (cause, code, originator, expected, where) in <(String, int, sip.Originator, CallFailure?, String)>[
      // Звонящий передумал: _receiveRequest(): CANCEL → _failed(remote, 487, «Canceled»).
      ('Canceled', 487, _remote, null, 'звонящий передумал'),
      // Не ответили вовремя / истёк срок приглашения: таймеры init_incoming().
      ('No Answer', 408, _local, null, 'не ответили вовремя'),
      ('Expires', 487, _local, null, 'истёк срок приглашения'),
      // Мы отклонили: terminate() в состоянии «ждём ответа» → «Rejected» от нашего имени.
      ('Rejected', 603, _local, null, 'мы нажали «Отклонить»'),
      ('Rejected', 486, _local, null, 'мы ответили «занято»'),
      // После нажатия «Ответить»: answer().
      ('User Denied Media Access', 480, _local, CallFailure.micDenied, 'нет доступа к микрофону'),
      ('WebRTC Error', 488, _system, CallFailure.other, 'описание звонка не применилось'),
      ('Connection Error', 500, _system, CallFailure.offline, 'ответ не ушёл: соединение с сервером оборвалось'),
    ]) {
      test('$where: «$cause» $code от «${_name(originator)}» → ${expected?.name ?? 'не сбой'}', () {
        expect(callFailureOf(_failed(cause, code, originator), wasIncoming: true), expected);
      });
    }
  });

  group('соединённый разговор оборвался (ENDED)', () {
    for (final (cause, code, originator, expected, where) in <(String, int, sip.Originator, CallFailure?, String)>[
      // Обычный конец: terminate() без причины и BYE собеседника — «Terminated».
      ('Terminated', 200, _local, null, 'мы нажали «Завершить» (или библиотеку остановили)'),
      ('Terminated', 200, _remote, null, 'собеседник положил трубку (BYE)'),
      // Сбои: terminate() с явной причиной.
      ('RTP Timeout', 408, _local, CallFailure.offline, 'звук перестал доходить (ICE Connection Failed)'),
      ('Connection Error', 500, _local, CallFailure.offline, 'соединение оборвалось посреди обмена с АТС'),
      ('Request Timeout', 408, _local, CallFailure.offline, 'АТС не ответила или не продлила сессию'),
      ('No ACK', 408, _remote, CallFailure.offline, 'АТС не подтвердила наш ответ (_setACKTimer)'),
      ('WebRTC Error', 500, _local, CallFailure.other, 'не удалось удержать или снять с удержания'),
      ('WebRTC Error', 487, _local, CallFailure.other, 'соединение для звука закрылось само'),
      ('Dialog Error', 500, _local, CallFailure.other, 'АТС потеряла разговор (408/481 на запрос в нём)'),
      ('Missing SDP', 400, _local, CallFailure.other, 'подтверждение без описания звонка'),
      ('Bad Media Description', 488, _local, CallFailure.other, 'описание из подтверждения не применилось'),
    ]) {
      test('$where: «$cause» $code от «${_name(originator)}» → ${expected?.name ?? 'не сбой'}', () {
        expect(callEndFailureOf(_ended(cause, code, originator)), expected);
      });
    }

    test('причина не названа — считаем обычным концом', () {
      expect(callEndFailureOf(sip.CallState(sip.CallStateEnum.ENDED)), isNull);
    });
  });
}

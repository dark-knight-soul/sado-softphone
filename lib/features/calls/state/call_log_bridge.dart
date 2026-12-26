import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/l10n/current_strings.dart';
import '../../../core/models/history_entry.dart';
import '../../../platform/call_service.dart';
import '../../../session/account_phone.dart';
import '../../../session/engine_provider.dart';
import '../../../session/session_controller.dart';
import '../../../sip/models/call_info.dart';
import '../../contacts/state/contact_names.dart';
import '../../history/state/history_controller.dart';
import 'caller_title.dart';
import 'declined_calls_controller.dart';
import 'dnd_rejected_controller.dart';
import 'live_calls.dart';
import 'live_calls_controller.dart';
import 'missed_calls_controller.dart';

/// Что нужно помнить о звонке, чтобы после его конца записать строку в историю.
class _Tracked {
  _Tracked(this.first);

  /// Каким звонок появился (имя, номер, входящий или нет).
  final CallInfo first;

  /// Когда начался разговор; null — не ответили.
  DateTime? answeredAt;
}

/// Журнал звонков: следит за живыми звонками ([liveCallsProvider]) и, когда звонок закончился, пишет
/// строку в историю. О пропущенном, который человек не отклонял сам, ещё и просит телефон показать
/// уведомление.
///
/// Работает и без окна приложения: его запускает `app/bootstrap.dart`, а не экраны.
class _CallLogBridge {
  _CallLogBridge(this._ref, this._phone);

  final Ref _ref;

  /// Фоновая служба звонка учётной записи: в демонстрации она о пропущенных не уведомляет (account_phone.dart).
  final CallService _phone;

  // Каждый живой звонок (текущий и второй) по его номеру CallInfo.id — у каждого своя строка в истории.
  final _tracked = <int, _Tracked>{};

  /// Пришёл новый снимок живых звонков: запоминаем новые звонки и когда на них ответили,
  /// а тех, кого в снимке больше нет, записываем в историю.
  void observe(LiveCalls live) {
    for (final call in live.all) {
      final t = _tracked.putIfAbsent(call.id, () => _Tracked(call));
      if (call.phase == CallPhase.active) t.answeredAt ??= call.since ?? clock.now();
    }
    for (final id in _tracked.keys.where((id) => !live.has(id)).toList()) {
      _finish(id, _tracked.remove(id)!);
    }
  }

  /// Входящий отклонён правилом «Не беспокоить», человек его не видел, и среди живых звонков его не будет —
  /// сразу пишем его как пропущенный. О каждом таком звонке сюда сообщают один раз.
  void rejectedUnseen(CallInfo call) => _write(call, answeredAt: null, declined: false);

  void _finish(int id, _Tracked t) =>
      _write(t.first, answeredAt: t.answeredAt, declined: _ref.read(declinedCallsProvider).contains(id));

  void _write(CallInfo first, {required DateTime? answeredAt, required bool declined}) {
    final now = clock.now();
    final missed = first.incoming && answeredAt == null;
    _ref
        .read(historyProvider.notifier)
        .add(
          HistoryEntry(
            name: first.name,
            number: first.number,
            kind: !first.incoming ? CallKind.outgoing : (missed ? CallKind.missed : CallKind.incoming),
            seconds: answeredAt == null ? 0 : now.difference(answeredAt).inSeconds,
            at: now,
          ),
        );
    if (missed && !declined) _notifyMissed(first);
  }

  /// Отметка на вкладке истории и уведомление в шторке: одно на все звонки, в нём число и до трёх последних звонивших.
  /// Уведомление телефон показывает, только когда человек не видит окно приложения (см. MissedCalls.kt).
  void _notifyMissed(CallInfo call) {
    // Никто не вошёл (звонок закончился вместе с выходом из учётной записи) — уведомлять некого.
    if (_ref.read(sessionProvider) == null || !_phone.tellsMissed) return;
    final s = currentStrings(_ref);
    _ref.read(missedCallsProvider.notifier).add(callerTitle(_ref.read(contactNamesProvider), s, call));
    final missed = _ref.read(missedCallsProvider);
    final recent = missed.reversed.take(3).toList();
    unawaited(
      _phone.missed(
        title: missed.length == 1 ? s.missedCallTitle : s.missedCallsTitle(missed.length),
        text: recent.join(', '),
      ),
    );
  }
}

/// Достаточно один раз прочитать этот провайдер — дальше он работает сам.
final callLogProvider = Provider<void>((ref) {
  // Другая учётная запись — другой движок со своей нумерацией звонков: всё, что помнили, сбрасываем
  // (провайдер собирается заново). Недописанные звонки прошлой учётной записи в историю новой не попадут.
  ref.watch(engineProvider);
  final phone = ref.watch(sessionProvider.select(ref.watch(callServiceForProvider)));
  final log = _CallLogBridge(ref, phone);
  ref.listen(dndRejectedProvider, (_, call) {
    if (call != null) log.rejectedUnseen(call);
  });
  ref.listen(liveCallsProvider, (_, live) => log.observe(live), fireImmediately: true);
});

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'live_calls.dart';
import 'shown_calls_controller.dart';

/// Снимок живых звонков — для всех, кому важно, какие звонки есть и какой из них закончился: журнала
/// звонков, записи разговора, «Системных звонков», управления сном.
///
/// Это те же звонки, что видит человек ([shownCallsProvider]), только «устоявшиеся». Когда два звонка
/// меняются местами (или второй занимает место закончившегося текущего), движок обновляет два своих поля
/// по очереди, и в промежутке один из звонков на миг не числится ни текущим, ни вторым. Экранам это
/// не мешает, а тот, кто следит за концом звонка, решил бы, что звонок закончился. Поэтому снимок
/// обновляется, когда оба поля уже пришли в согласие.
///
/// Правило обновления:
///
///  - звонков не осталось вовсе — сразу: ждать нечего;
///  - какой-то звонок пропал, а другой ещё жив — после всех идущих подряд обновлений движка (они идут
///    без пауз, поэтому хватает одной «микрозадачи»): возможно, звонок сейчас вернётся в другом поле;
///  - никто не пропал и появился новый звонок — сразу, чтобы короткий звонок не остался незамеченным;
///  - никто не пропал и не появился (сменилась фаза, удержание, звук) — тоже после всех обновлений подряд:
///    так «первый на удержание, второй в разговор» приходят одним снимком, а не двумя.
///
/// Своего отбора звонков здесь нет: входящего, отклонённого правилом «Не беспокоить», человек не видел —
/// значит, нет его и тут (о нём журнал узнаёт из `dndRejectedProvider`).
class LiveCallsController extends Notifier<LiveCalls> {
  bool _scheduled = false;

  @override
  LiveCalls build() {
    ref.listen(shownCallsProvider, (_, _) => _changed());
    return ref.read(shownCallsProvider);
  }

  void _changed() {
    final next = ref.read(shownCallsProvider);
    if (next == state) return;
    final lost = state.all.any((c) => !next.has(c.id));
    final gained = next.all.any((c) => !state.has(c.id));
    if (next.isEmpty || (!lost && gained)) {
      state = next;
      return;
    }
    if (_scheduled) return;
    _scheduled = true;
    scheduleMicrotask(() {
      _scheduled = false;
      if (ref.mounted) state = ref.read(shownCallsProvider);
    });
  }
}

final liveCallsProvider = NotifierProvider<LiveCallsController, LiveCalls>(LiveCallsController.new);

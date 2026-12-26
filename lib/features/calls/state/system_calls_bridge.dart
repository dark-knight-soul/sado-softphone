import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/l10n/current_strings.dart';
import '../../../core/settings/settings_controller.dart';
import '../../../platform/phone_call_system.dart';
import '../../../session/account_phone.dart';
import '../../../session/engine_provider.dart';
import '../../../session/session_controller.dart';
import '../../../sip/call_engine.dart';
import '../../../sip/models/call_info.dart';
import '../../contacts/state/contact_names.dart';
import 'call_controller.dart';
import 'caller_title.dart';
import 'declined_calls_controller.dart';
import 'live_calls_controller.dart';
import 'other_call_controller.dart';
import 'system_audio.dart';

/// Что уже сообщено системе про один звонок.
class _Reported {
  _Reported(this.incoming);

  final bool incoming;

  /// null — ещё не соединён; иначе — на удержании или нет.
  bool? held;

  bool get answered => held != null;
}

/// Пробный режим «Системные звонки»: пересказывает системе звонков телефона, что происходит со звонками
/// приложения, и выполняет её команды (кнопка гарнитуры, машина, часы, пришедший сотовый звонок).
///
/// Сами звонки по-прежнему ведёт [CallController]; этот класс только наблюдает за ним. Если режим выключен
/// или телефон отказал, всё работает как раньше.
class _SystemCallsBridge {
  _SystemCallsBridge(this._ref, this._system);

  final Ref _ref;
  final PhoneCallSystem _system;

  final _reported = <int, _Reported>{};

  /// Сверяет то, что сообщено системе, со снимком живых звонков. Снимок уже согласован: пока два разговора
  /// меняются местами, звонок из него не пропадает, и системе не уйдёт, будто он закончился
  /// (см. LiveCallsController).
  void sync() {
    // В демонстрации система звонков — «ничего нет» (account_phone.dart): сообщения ей никуда не уходят.
    final enabled = _ref.read(settingsProvider).systemCalls && _ref.read(sessionProvider) != null;
    // По номерам звонков: если один и тот же звонок назван и текущим, и вторым, берём то, что сказано о втором.
    final live = {for (final call in _ref.read(liveCallsProvider).all) call.id: call};

    for (final id in _reported.keys.where((id) => !live.containsKey(id)).toList()) {
      final was = _reported.remove(id)!;
      unawaited(_system.systemCallEnd(id, _endOf(id, was)));
    }

    for (final call in live.values) {
      var known = _reported[call.id];
      if (known == null) {
        // Режим выключен — новых звонков системе не сообщаем; уже сообщённые доводим до конца.
        if (!enabled) continue;
        known = _reported[call.id] = _Reported(call.incoming);
        // Система (часы, машина) может показать одно имя без номера — поэтому и ей имя звонящего отдаём вместе с ним.
        final name = call.name == null
            ? null
            : callerTitle(_ref.read(contactNamesProvider), currentStrings(_ref), call);
        unawaited(_system.systemCallStart(id: call.id, number: call.number, name: name, incoming: call.incoming));
      }
      final held = call.phase == CallPhase.active ? call.held : null;
      if (held != null && held != known.held) {
        known.held = held;
        unawaited(_system.systemCallState(call.id, held: held));
      }
    }
  }

  /// Чем закончился звонок [id] — так, как это видно приложению.
  ///
  /// Входящий без ответа: человек отклонил его сам (кнопкой на экране, в уведомлении или командой системы —
  /// гарнитура, машина, часы; всё это идёт через `CallController`, и он отмечает звонок в [declinedCallsProvider]) —
  /// «отклонён», иначе — «пропущен». Остальное — «положили мы». Кто положил трубку в разговоре, мы или собеседник
  /// ([SystemCallEnd.remote]), движок не сообщает: оба конца для него одинаковы (sip/real/sip_failures.dart).
  SystemCallEnd _endOf(int id, _Reported was) {
    if (!was.incoming || was.answered) return SystemCallEnd.local;
    return _ref.read(declinedCallsProvider).contains(id) ? SystemCallEnd.rejected : SystemCallEnd.missed;
  }

  /// Команда системы для звонка [id]. Выполняем её теми же действиями, что и кнопки на экране, — только на видеозвонок
  /// отвечаем с выключенной камерой ([CallController.acceptUnseen]).
  void command(int id, SystemCallAction action) {
    final call = _ref.read(callProvider);
    final other = _ref.read(otherCallProvider);
    final calls = _ref.read(callProvider.notifier);
    final current = call != null && call.id == id;
    final second = other != null && other.id == id;
    switch (action) {
      case SystemCallAction.answer:
        if (current && call.phase == CallPhase.incoming) {
          calls.acceptUnseen();
        } else if (second && other.phase == CallPhase.incoming) {
          calls.acceptOther();
        }
      case SystemCallAction.hangUp:
        if (current) {
          calls.hangUp();
        } else if (second && other.phase == CallPhase.incoming) {
          calls.rejectOther();
        }
      // Удержанный второй разговор по команде системы не завершаем: такой кнопки нет и на экране.
      // Система перестанет его вести, а в приложении он останется.
      case SystemCallAction.hold:
        if (current && call.phase == CallPhase.active && !call.held) calls.toggleHold();
      case SystemCallAction.unhold:
        if (current && call.phase == CallPhase.active && call.held) {
          calls.toggleHold();
        } else if (second && other.phase == CallPhase.active && other.held) {
          calls.swap();
        }
    }
  }
}

/// Достаточно один раз прочитать этот провайдер — дальше он работает сам (как [callNotificationsProvider]).
final systemCallsProvider = Provider<void>((ref) {
  // Система звонков того, кто вошёл: пересобираемся, только когда вошли в демонстрацию или вышли из неё.
  final phone = ref.watch(sessionProvider.select(ref.watch(phoneCallSystemForProvider)));
  final system = _SystemCallsBridge(ref, phone);
  final audio = SystemAudio(phone);
  ref.onDispose(phone.onSystemCall.listen((c) => system.command(c.id, c.action)));

  ref.listen(liveCallsProvider, (_, _) => system.sync(), fireImmediately: true);
  ref.listen(settingsProvider.select((s) => s.systemCalls), (_, _) => system.sync());

  // Движку — у кого спрашивать устройства звука. Движок меняется при входе и выходе из учётной записи.
  CallEngine? attached;
  ref.listen(engineProvider, (_, engine) {
    attached = engine;
    engine?.audioRouter = audio;
  }, fireImmediately: true);
  ref.onDispose(() {
    // Сначала отцепляем от движка, потом закрываем: движок не должен держать закрытый объект.
    // Если движок уже закрыт сам, он нас отпустил, и это ничего не делает.
    final engine = attached;
    if (engine != null && identical(engine.audioRouter, audio)) engine.audioRouter = null;
    audio.dispose();
  });
});

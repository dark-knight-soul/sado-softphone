import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/models/push_info.dart';
import 'engine_owner.dart';

/// Что АТС знает о том, как будить этот телефон (режим «будить по звонку»).
///
/// Сведения о push уходят на АТС вместе с регистрацией, поэтому «сообщить новые» и «попросить забыть»
/// значит одно: зарегистрироваться заново — с ними или без них. Саму регистрацию ведёт [EngineOwner];
/// здесь решается, когда её нужно повторить.
class PushRegistration {
  PushRegistration(this._ref);

  final Ref _ref;

  /// Повторная регистрация, которая идёт сейчас ([use]); null — никакой.
  Future<void>? _running;

  /// Режим включили, выключили или сменился адрес телефона: АТС должна узнать новые сведения о push
  /// (или что их больше нет). Для этого регистрируемся заново — уже с ними или без них. Сведения идут
  /// в регистрацию ровно те, что дали сюда: телефон заново не спрашиваем.
  Future<void> use(PushInfo? push) async {
    // Просьбы выполняем по одной. Вторая, пришедшая посреди первой, ждёт её и сверяет заново: иначе обе
    // увидели бы прежние сведения и зарегистрировались бы дважды.
    for (var busy = _running; busy != null; busy = _running) {
      await busy;
    }
    final running = _running = _use(push);
    try {
      await running;
    } finally {
      if (identical(_running, running)) _running = null;
    }
  }

  Future<void> _use(PushInfo? push) async {
    final owner = _ref.read(engineOwnerProvider);
    // Дожидаемся подключения, которое уже идёт: возможно, оно как раз и несёт нужные сведения.
    await owner.connecting;
    final engine = owner.engine;
    final account = owner.account;
    // У демонстрации push нет (account_phone.dart): и [push], и [EngineOwner.connectedPush] — null.
    if (engine == null || account == null || push == owner.connectedPush) return;
    // Во время звонка связь не трогаем — повторит управление сном (push_sleep_controller.dart). После звонка,
    // который видел человек, оно делает это сразу. Входящий, отклонённый правилом «Не беспокоить», человек
    // не видел, и конца звонка для управления сном нет, — тогда оно повторит, когда соберётся уснуть: пока АТС
    // не узнала действующие сведения, оно не уснёт.
    // Спрашиваем сам движок, а не callInProgressProvider: тот не считает такой входящий, а движок ещё занят им —
    // регистрироваться заново в этот миг нельзя.
    if (engine.call.value != null || engine.other.value != null) return;
    await owner.sleep();
    await owner.connect(engine, account, push: push);
  }

  /// Перед выходом из учётной записи: если АТС знает, как будить этот телефон, регистрируемся «по-обычному»,
  /// чтобы она это забыла, — иначе она продолжала бы будить телефон, на котором уже никто не вошёл.
  /// Не вышло (нет сети) — выходим всё равно: АТС перестанет будить, когда не дождётся регистрации.
  Future<void> forget() async {
    final owner = _ref.read(engineOwnerProvider);
    if (owner.connectedPush == null) return;
    await owner.reconnectWithoutPush(timeout: const Duration(seconds: 5));
  }
}

final pushRegistrationProvider = Provider<PushRegistration>(PushRegistration.new);

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/diagnostics/diagnostics_log.dart';
import '../core/models/push_info.dart';
import '../sip/call_engine.dart';
import 'engine_owner.dart';

/// Что АТС знает о том, как будить этот телефон (режим «будить по звонку»).
///
/// Сведения о push уходят на АТС вместе с регистрацией, поэтому «сообщить новые» и «попросить забыть»
/// значит одно: зарегистрироваться заново — с ними или без них. Саму регистрацию ведёт [EngineOwner];
/// здесь решается, когда её нужно повторить.
///
/// Регистрацию меняют [use], [forget] и [restore] — по одной, в очереди. В обход неё — только первое подключение
/// (вход, запуск) и управление сном (push_sleep_controller.dart): [EngineOwner.sleep] и [EngineOwner.wake]. Это
/// безопасно: просьбы очереди сначала дожидаются идущего подключения; wake регистрирует, лишь когда связи нет (новая
/// регистрация не сойдёт за продление старой); а засыпает управление сном, только когда [EngineOwner.requestedPush]
/// совпал с действующими сведениями и АТС подтвердила регистрацию (или вышел срок ожидания), — иначе зовёт [use].
class PushRegistration {
  PushRegistration(this._ref);

  final Ref _ref;

  /// Сколько выход ждёт шаг «забыть push» целиком: с очередью и подключением, которое уже идёт.
  static const _forgetLimit = Duration(seconds: 5);

  /// Просьба ([use], [forget], [restore]), которая выполняется сейчас; null — никакой.
  Future<void>? _running;

  /// Движок, у которого перед выходом сняли push ([forget]), и с какими сведениями вернуть связь, если выход
  /// сорвётся ([restore]): с прежними, а пришла посреди выхода просьба [use] — с теми, что в последней из них.
  /// Пока этот движок — нынешний, идёт выход: [use] АТС не трогает, вернуть push может только [restore].
  ({CallEngine engine, PushInfo? push})? _forgotten;

  /// Просьбы выполняем по одной. Пришедшая посреди другой ждёт её и сверяет всё заново: иначе обе увидели бы
  /// прежние сведения — и зарегистрировались бы дважды или выход не заметил бы push, который вот-вот появится.
  Future<void> _inTurn(Future<void> Function() job) async {
    for (var busy = _running; busy != null; busy = _running) {
      try {
        await busy;
      } catch (_) {
        // без журнала: ошибку получил тот, кто просил ту просьбу; эта от неё не зависит.
      }
    }
    final running = _running = job();
    try {
      await running;
    } finally {
      if (identical(_running, running)) _running = null;
    }
  }

  /// Режим включили, выключили или сменился адрес телефона: АТС должна узнать новые сведения о push
  /// (или что их больше нет). Для этого регистрируемся заново — уже с ними или без них. Сведения идут
  /// в регистрацию ровно те, что дали сюда: телефон заново не спрашиваем.
  Future<void> use(PushInfo? push) => _inTurn(() => _use(push));

  Future<void> _use(PushInfo? push) async {
    final owner = _ref.read(engineOwnerProvider);
    // Дожидаемся подключения, которое уже идёт: возможно, оно как раз и несёт нужные сведения.
    await owner.connecting;
    final engine = owner.engine;
    final account = owner.account;
    // Идёт выход: АТС уже попросили забыть push, и вернуть его сейчас значит снова будить чужой телефон.
    // Просьбу запоминаем: если выход сорвётся, связь вернётся уже с этими сведениями (или без push).
    final forgotten = _forgotten;
    if (forgotten != null && identical(forgotten.engine, engine)) {
      _forgotten = (engine: forgotten.engine, push: push);
      return;
    }
    // Отметка о прежнем, уже закрытом движке больше не нужна.
    _forgotten = null;
    // У демонстрации push нет (account_phone.dart): и [push], и [EngineOwner.requestedPush] — null.
    if (engine == null || account == null || push == owner.requestedPush) return;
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

  /// Перед выходом: если владелец просил АТС будить этот телефон, регистрируемся «по-обычному» — для АТС это
  /// «забудь адрес для push». Попытка одна, и выход ждёт её не дольше [_forgetLimit]: выход без сети не запрещаем.
  /// Не вышло — адрес остаётся на АТС, и она будит телефон, где никто не вошёл: сервер хранит адрес бессрочно
  /// и забывает его, только получив регистрацию приложения без push или ответ Google «адрес недействителен»
  /// (docs/ARCHITECTURE.md).
  Future<void> forget() {
    final leaving = _ref.read(engineOwnerProvider).engine;
    // Срок — на ожидание, а не на саму просьбу: она доделывается в очереди, и [restore] встанет после неё.
    return _inTurn(() => _forget(leaving)).timeout(
      _forgetLimit,
      onTimeout: () => diagnosticsLog.note(
        'PushRegistration.forget',
        'не уложились в ${_forgetLimit.inSeconds} с: выход идёт дальше, адрес для push может остаться на АТС',
      ),
    );
  }

  Future<void> _forget(CallEngine? leaving) async {
    final owner = _ref.read(engineOwnerProvider);
    // Подключение могло начаться и в обход очереди (запуск, пробуждение) — его сведения тоже нужно увидеть.
    await owner.connecting;
    // Срок вышел, и выход закончился без нас (движок закрыт или вошёл другой): чужую регистрацию не трогаем.
    if (leaving == null || !identical(leaving, owner.engine)) return;
    final push = owner.requestedPush;
    if (push == null) return;
    _forgotten = (engine: leaving, push: push);
    await owner.reconnectWithoutPush(timeout: _forgetLimit);
  }

  /// Выход сорвался после [forget]: человек остаётся вошедшим, и связь возвращается с повторами (после [forget]
  /// их нет) и с push — прежним или тем, что попросили посреди выхода ([use]). Если [forget] ничего не менял,
  /// ничего не делает и здесь.
  Future<void> restore() => _inTurn(_restore);

  Future<void> _restore() async {
    final forgotten = _forgotten;
    _forgotten = null;
    final owner = _ref.read(engineOwnerProvider);
    final account = owner.account;
    if (forgotten == null || account == null || !identical(forgotten.engine, owner.engine)) return;
    // Сведения о push меняются только так: сначала снять регистрацию, потом зарегистрироваться заново.
    await owner.sleep();
    await owner.connect(forgotten.engine, account, push: forgotten.push);
  }
}

final pushRegistrationProvider = Provider<PushRegistration>(PushRegistration.new);

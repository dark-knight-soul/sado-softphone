import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/diagnostics/diagnostics_log.dart';
import '../core/models/account.dart';
import '../core/models/push_info.dart';
import '../core/settings/settings_controller.dart';
import '../sip/call_engine.dart';
import '../sip/models/link_status.dart';
import 'account_phone.dart';
import 'engine_factory_provider.dart';

/// Владелец движка звонков — единственный, кто его создаёт и закрывает. Держит движок того, кто вошёл,
/// подключает его к АТС и помнит, как он подключён. Уйти со связи и вернуться (режим «будить по звонку») —
/// тоже здесь.
///
/// Кто вошёл, решает [SessionController]; владельцу об этом сообщает `engineProvider` (engine_provider.dart),
/// каждый раз спрашивая движок для нынешней учётной записи ([engineFor]). Сам этот класс входа и выхода
/// не делает — поэтому, обнаружив, что пароль пропал, он не выходит из учётной записи сам, а зовёт функцию,
/// которую ему дали вместе с учётной записью.
class EngineOwner {
  EngineOwner(this._ref);

  final Ref _ref;

  /// Движок, который вход уже подключил к АТС ([prepare]), и чья это учётная запись. Станет текущим, когда
  /// эта учётная запись сохранится ([engineFor]), — чтобы не подключаться к АТС второй раз.
  ({CallEngine engine, Account account})? _prepared;

  CallEngine? _engine;
  Account? _account;
  Future<void> Function()? _onPasswordLost;
  Future<void>? _connecting;
  PushInfo? _push;

  /// Движок текущей учётной записи — тот, что отдан `engineProvider`; null — никто не вошёл.
  CallEngine? get engine => _engine;

  /// Учётная запись, которой принадлежит [engine].
  Account? get account => _account;

  /// Подключение, которое идёт прямо сейчас (или последнее завершённое). Нужно, чтобы смена режима
  /// «будить по звонку» не начинала второе подключение поверх первого.
  Future<void>? get connecting => _connecting;

  /// С какими сведениями о push владелец последний раз просил движок зарегистрироваться (null — без них).
  /// Это просьба, а не ответ АТС: дошла ли регистрация, видно по состоянию связи (`linkProvider`).
  PushInfo? get requestedPush => _push;

  /// Вход с экрана входа: создаёт движок и один раз пробует подключиться к АТС с этим паролем.
  /// Удалось — движок остаётся ждать, пока учётная запись сохранится и его возьмёт [engineFor];
  /// не удалось — закрывается здесь же.
  Future<LinkStatus> prepare(Account account, String password) async {
    final engine = _ref.read(engineFactoryProvider)(account);
    final LinkStatus result;
    try {
      result = await engine.connect(account, password);
    } catch (e, stack) {
      diagnosticsLog.error('EngineOwner.prepare', e, stack: stack, text: 'вход: движок не смог подключиться');
      engine.dispose();
      return const LinkStatus(LinkState.failed, LinkError.other);
    }
    if (!result.isOnline) {
      engine.dispose();
      return result;
    }
    // Прошлый подготовленный движок так никто и не взял (вход повторили) — он больше не нужен.
    _prepared?.engine.dispose();
    _prepared = (engine: engine, account: account);
    return result;
  }

  /// Вход не состоялся (учётную запись не удалось сохранить): подготовленный движок больше не нужен.
  void discardPrepared() {
    _prepared?.engine.dispose();
    _prepared = null;
  }

  /// Движок того, кто вошёл ([account]; null — никто не вошёл). Спрашивать можно сколько угодно раз:
  /// пока учётная запись та же, движок тот же. Сменилась — прежний движок закрывается здесь же, а новый
  /// берётся готовым после входа ([prepare]) или создаётся и подключается сам, в фоне (так бывает
  /// при запуске приложения с сохранённой учётной записью).
  ///
  /// [onPasswordLost] — что делать, если пароля в хранилище не оказалось: выйти из учётной записи.
  CallEngine? engineFor(Account? account, {required Future<void> Function() onPasswordLost}) {
    final prepared = _prepared;
    // Только что вошли: даже если учётная запись та же, что была, движок теперь новый.
    final signedIn = prepared != null && prepared.account == account;
    if (!signedIn && account == _account) return _engine;

    _engine?.dispose();
    _engine = null;
    // Просьбы прежнего движка к новому не относятся: новый подключается сам, с тем, что попросит он.
    _push = null;
    _connecting = null;
    _account = account;
    _onPasswordLost = account == null ? null : onPasswordLost;
    if (account == null) return null;
    if (signedIn) {
      _prepared = null;
      return _engine = prepared.engine;
    }
    final engine = _engine = _ref.read(engineFactoryProvider)(account);
    _connecting = _connect(engine, account, () => _pushAtStart(account));
    return engine;
  }

  /// Подключает [engine] к АТС по сохранённому паролю и не сдаётся, если сервер недоступен.
  ///
  /// [push] — с какими сведениями о push регистрироваться (null — без них). Их даёт тот, кто следит за режимом
  /// «будить по звонку» (`activePushInfoProvider`), а владелец телефон заново не спрашивает: иначе у сведений
  /// было бы два источника, и медленный ответ телефона молча оставил бы АТС без push.
  Future<void> connect(CallEngine engine, Account account, {required PushInfo? push}) =>
      _connecting = _connect(engine, account, () async => push);

  Future<void> _connect(CallEngine engine, Account account, Future<PushInfo?> Function() pushToUse) async {
    try {
      final password = await _ref.read(passwordStoreForProvider)(account).read();
      if (password == null) {
        // Пароля в хранилище нет (например, данные приложения очищены) — просим войти заново. Выход не ждём:
        // он сам дожидается этого подключения (push_registration.dart), и ожидание замкнулось бы в круг.
        final lost = _onPasswordLost;
        if (lost != null) unawaited(_signOutWithoutPassword(lost));
        return;
      }
      final push = await pushToUse();
      // Пока ждали пароль и сведения о push, движок могли сменить (вышли, вошли снова): этот уже закрыт.
      if (!identical(engine, _engine)) return;
      _push = push;
      await engine.connect(account, password, keepTrying: true, push: push);
    } catch (e, stack) {
      // Движок мог быть уже закрыт (человек вышел, пока шло подключение) — это не ошибка, но запишем.
      diagnosticsLog.error('EngineOwner.connect', e, stack: stack, text: 'подключение в фоне прервано');
    }
  }

  /// Выход, когда пропал пароль. Сообщить о его сбое (например, не удалось стереть историю звонков) некому:
  /// пишем в журнал. Человек тогда остаётся в учётной записи без связи. Учётную запись выход стирает последней,
  /// после данных и пароля (session_controller.dart), — она ещё на телефоне, а пароля по-прежнему нет: при
  /// следующем запуске выход повторится.
  Future<void> _signOutWithoutPassword(Future<void> Function() signOut) async {
    try {
      await signOut();
    } catch (e, stack) {
      diagnosticsLog.error('EngineOwner.passwordLost', e, stack: stack, text: 'выход без пароля сорвался');
    }
  }

  /// Сведения о push для первой регистрации при запуске с сохранённой учётной записью: только если режим выбран
  /// в настройках и push у этой учётной записи есть (у демонстрации его нет — см. account_phone.dart).
  ///
  /// Только здесь владелец спрашивает телефон сам: при запуске сведений ещё нет ни у кого (`pushInfoProvider`
  /// спрашивает телефон в то же время), а регистрация без push для АТС значит «забудь, как будить телефон».
  /// Если ответы разойдутся (телефон не успел ответить здесь или там), их сверяет управление сном: оно не уснёт,
  /// пока АТС не узнает действующие сведения (push_sleep_controller.dart).
  Future<PushInfo?> _pushAtStart(Account account) async {
    final settings = _ref.read(settingsProvider);
    if (!settings.backgroundLink || !settings.pushWake) return null;
    try {
      return await _ref.read(phonePushForProvider)(account).pushInfo().timeout(const Duration(seconds: 4));
    } catch (e, stack) {
      // Телефон не ответил — подключаемся как обычно.
      diagnosticsLog.error('EngineOwner.pushAtStart', e, stack: stack, text: 'нет сведений о push, связь без push');
      return null;
    }
  }

  /// Уйти со связи до push или до открытия приложения. Во время звонка движок это не выполняет.
  Future<void> sleep() async {
    try {
      await _engine?.sleep();
    } catch (e, stack) {
      // Обычно — движок уже закрыт.
      diagnosticsLog.error('EngineOwner.sleep', e, stack: stack, text: 'уйти со связи не вышло');
    }
  }

  /// Вернуться на связь после сна — с теми сведениями о push, что действуют сейчас ([push]).
  /// Если связь уже есть или устанавливается — ничего не делает.
  Future<void> wake({required PushInfo? push}) async {
    final engine = _engine;
    final account = _account;
    if (engine == null || account == null) return;
    final link = engine.link.value.state;
    if (link == LinkState.online || link == LinkState.connecting) return;
    await connect(engine, account, push: push);
  }

  /// Один раз, без повторов, регистрируется «по-обычному» — без сведений о push; ответа АТС ждёт не дольше
  /// [timeout] (снятие прежней регистрации перед этим движок ограничивает сам). После этого [requestedPush] — null,
  /// даже если до АТС достучаться не удалось. Повторов после этого нет: вернуть их, если нужно, — снова [connect].
  Future<void> reconnectWithoutPush({required Duration timeout}) async {
    _push = null;
    final account = _account;
    if (account == null) return;
    try {
      final engine = _engine;
      final password = await _ref.read(passwordStoreForProvider)(account).read();
      if (engine == null) return;
      if (password == null) {
        // Пароля нет (например, данные приложения очищены): зарегистрироваться нечем, адрес для push остаётся на АТС.
        diagnosticsLog.note('EngineOwner.reconnectWithoutPush', 'нет пароля: регистрацию без push пропустили');
        return;
      }
      await engine.sleep();
      final result = await engine.connect(account, password).timeout(timeout);
      if (!result.isOnline) {
        // АТС ответила отказом или не ответила: адрес для push у неё остался. Пишем только итог, без данных.
        final why = result.error == null ? result.state.name : '${result.state.name}, ${result.error!.name}';
        diagnosticsLog.note('EngineOwner.reconnectWithoutPush', 'регистрация без push не подтверждена ($why)');
      }
    } catch (e, stack) {
      // Не вышло (нет сети): тот, кто просил, продолжает своё дело.
      diagnosticsLog.error('EngineOwner.reconnectWithoutPush', e, stack: stack, text: 'регистрация без push не прошла');
    }
  }

  /// Приложение закрывается: закрываем и текущий движок, и подготовленный, если его не успели взять.
  void dispose() {
    _prepared?.engine.dispose();
    _engine?.dispose();
  }
}

final engineOwnerProvider = Provider<EngineOwner>((ref) {
  final owner = EngineOwner(ref);
  ref.onDispose(owner.dispose);
  return owner;
});

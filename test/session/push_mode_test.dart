// Режим «будить по звонку»: когда приложение уходит со связи, когда возвращается и что сообщает АТС.
import 'dart:async';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sado/core/l10n/strings.dart';
import 'package:sado/core/models/account.dart';
import 'package:sado/core/models/push_info.dart';
import 'package:sado/core/settings/settings_controller.dart';
import 'package:sado/features/calls/state/call_notifications_bridge.dart';
import 'package:sado/session/call_in_progress_provider.dart';
import 'package:sado/session/push_info_controller.dart';
import 'package:sado/session/push_registration.dart';
import 'package:sado/session/push_sleep_controller.dart';
import 'package:sado/session/session_controller.dart';
import 'package:sado/sip/models/call_info.dart';
import 'package:sado/sip/models/link_status.dart';

import '../support/actions.dart';
import '../support/fakes.dart';
import '../support/pump_app.dart';
import '../support/spy_engine.dart';

const _info = PushInfo(provider: 'fcm', project: 'my-pbx', token: 'device-token-1');

/// Чуть больше, чем приложение остаётся на связи после сворачивания, и запас на «прощание» с АТС.
const _afterLinger = Duration(seconds: 21);
const _afterWake = Duration(seconds: 41);
const _farewell = Duration(seconds: 2);

/// Запускает приложение с настоящей учётной записью; [push] — есть ли push на «телефоне», [mode] — выбран ли режим.
/// [engine] и [keeper] — свои движок и «телефон» вместо обычных, [settings] — настройки сверх режима.
/// Возвращает движок и «телефон».
Future<(SpyEngine, RecordingKeeper)> _start(
  WidgetTester tester, {
  PushInfo? push = _info,
  bool mode = true,
  bool wokenByPush = false,
  Map<String, Object> account = realAccount,
  Map<String, Object> settings = const {},
  SpyEngine? engine,
  RecordingKeeper? keeper,
  List<Override> overrides = const [],
}) async {
  addTearDown(() => _lifecycle(tester, AppLifecycleState.resumed));
  // Приложение открыто и на экране (в тестах это нужно сказать явно).
  if (tester.binding.lifecycleState == null) {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  } else {
    _lifecycle(tester, AppLifecycleState.resumed);
  }
  final spy = engine ?? SpyEngine();
  final app = await pumpApp(
    tester,
    saved: {...account, ...settings, 'pushWake': mode},
    savedPassword: 'secret',
    engine: (_) => spy,
    keeper: (keeper ?? RecordingKeeper())
      ..push = push
      ..wokenByPush = wokenByPush,
    overrides: overrides,
  );
  return (spy, app.keeper);
}

/// Состояния окна по порядку: Flutter разрешает переходить только к соседнему.
const _ladder = [
  AppLifecycleState.resumed,
  AppLifecycleState.inactive,
  AppLifecycleState.hidden,
  AppLifecycleState.paused,
];

/// Переводит окно в нужное состояние, проходя все промежуточные.
void _lifecycle(WidgetTester tester, AppLifecycleState target) {
  var at = _ladder.indexOf(tester.binding.lifecycleState ?? AppLifecycleState.resumed);
  if (at < 0) at = 0;
  final to = _ladder.indexOf(target);
  while (at != to) {
    at += at < to ? 1 : -1;
    tester.binding.handleAppLifecycleStateChanged(_ladder[at]);
  }
}

/// Приложение свернули.
Future<void> _hide(WidgetTester tester) async {
  _lifecycle(tester, AppLifecycleState.paused);
  await tester.pump();
}

/// Приложение снова открыли.
Future<void> _show(WidgetTester tester) async {
  _lifecycle(tester, AppLifecycleState.resumed);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

/// Последнее, что приложение сказало телефону про фоновую службу: «standby», «hide» и т. п.
String _service(RecordingKeeper keeper) => keeper.log.lastWhere(
  (e) => e.startsWith('standby') || e == 'hide' || e.startsWith('ring') || e.startsWith('show'),
  orElse: () => '',
);

/// Движок, у которого подключение «идёт», но регистрации всё нет (сеть ещё не поднялась).
class _SlowEngine extends SpyEngine {
  @override
  Future<LinkStatus> connect(Account account, String password, {bool keepTrying = false, PushInfo? push}) async {
    connectedWith.add(push);
    linkState.value = LinkStatus.connecting;
    return LinkStatus.connecting;
  }
}

/// Движок, у которого отказ «идёт до АТС»: входящий, отклонённый правилом «Не беспокоить», ещё числится
/// в движке, как у настоящего SIP, пока АТС не подтвердит. Убирает его тест — когда «подтверждение пришло».
class _SlowRejectEngine extends SpyEngine {
  @override
  void reject() {}
}

/// «Телефон», который считает вопросы о push и отвечает на них не сразу, а через [delay].
class _SlowPushKeeper extends RecordingKeeper {
  Duration delay = Duration.zero;
  int asks = 0;

  @override
  Future<PushInfo?> pushInfo() async {
    asks++;
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    return push;
  }
}

void main() {
  testWidgets('режим включён: на АТС уходят сведения о push; пока приложение на экране, оно на связи', (tester) async {
    final (engine, keeper) = await _start(tester);
    expect(engine.connectedWith, [_info]);
    await tester.pump(_afterLinger);
    await tester.pump(_farewell);
    expect(engine.sleeps, 0);
    expect(containerOf(tester).read(pushSleepProvider), isFalse);
    expect(_service(keeper), startsWith('standby'));
  });

  testWidgets('свернули — через 20 секунд приложение уходит со связи и убирает фоновую службу', (tester) async {
    final (engine, keeper) = await _start(tester);
    await _hide(tester);
    // Сразу не засыпает: человек мог просто переключиться в другое приложение.
    await tester.pump(const Duration(seconds: 10));
    expect(engine.sleeps, 0);
    expect(_service(keeper), startsWith('standby'));

    await tester.pump(_afterLinger);
    expect(engine.sleeps, 1);
    await tester.pump(_farewell);
    expect(containerOf(tester).read(pushSleepProvider), isTrue);
    expect(_service(keeper), 'hide');
    expect(engine.link.value.isOnline, isFalse);
  });

  testWidgets('сон не зависит от связки уведомлений: без неё приложение так же уходит со связи', (tester) async {
    // Управление сном названо в списке фоновой работы само (app/bootstrap.dart). Раньше оно жило только
    // потому, что его читала связка уведомлений: поменяй её — и режим молча перестал бы работать.
    final (engine, keeper) = await _start(tester, overrides: [callNotificationsProvider.overrideWith((ref) {})]);
    expect(engine.connectedWith, [_info]);
    expect(_service(keeper), '', reason: 'связки уведомлений нет — фоновую службу никто не трогает');

    await _hide(tester);
    await tester.pump(_afterLinger);
    expect(engine.sleeps, 1);
    await tester.pump(_farewell);
    expect(engine.link.value.isOnline, isFalse);

    keeper.onPushWake.emit(null);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(engine.link.value.isOnline, isTrue);
  });

  testWidgets('push будит: приложение выходит на связь, ждёт звонок 40 секунд и засыпает снова', (tester) async {
    final (engine, keeper) = await _start(tester);
    await _hide(tester);
    await tester.pump(_afterLinger);
    await tester.pump(_farewell);
    expect(_service(keeper), 'hide');

    keeper.onPushWake.emit(null);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(engine.connectedWith, [_info, _info]);
    expect(engine.link.value.isOnline, isTrue);
    expect(_service(keeper), startsWith('standby'));

    await tester.pump(const Duration(seconds: 30));
    expect(engine.sleeps, 1, reason: 'звонка ещё ждём');
    await tester.pump(_afterWake);
    await tester.pump(_farewell);
    expect(engine.sleeps, 2);
    expect(_service(keeper), 'hide');
  });

  testWidgets('вышли из учётной записи, а push всё же пришёл: служба, которую поднял телефон, убирается', (
    tester,
  ) async {
    final (_, keeper) = await _start(tester);
    await containerOf(tester).read(sessionProvider.notifier).signOut();
    await tester.pumpAndSettle();
    keeper.log.clear();

    keeper.onPushWake.emit(null);
    await tester.pump(const Duration(seconds: 1));
    expect(_service(keeper), '', reason: 'служба ещё запускается: остановить её сейчас — уронить приложение');
    await tester.pump(const Duration(seconds: 2));
    expect(_service(keeper), 'hide');
  });

  testWidgets('push разбудил спящее приложение: нужную службу не убираем', (tester) async {
    final (_, keeper) = await _start(tester);
    await _hide(tester);
    await tester.pump(_afterLinger);
    await tester.pump(_farewell);
    keeper.log.clear();

    keeper.onPushWake.emit(null);
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    expect(_service(keeper), startsWith('standby'));
    expect(keeper.log, isNot(contains('hide')));
  });

  testWidgets('звонок после push держит приложение на связи; после разговора оно снова засыпает', (tester) async {
    final (engine, keeper) = await _start(tester);
    await _hide(tester);
    await tester.pump(_afterLinger);
    await tester.pump(_farewell);
    keeper.onPushWake.emit(null);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    engine.simulateIncoming(number: '1002', name: 'Азиз Каримов');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(_service(keeper), startsWith('ring'));
    // Входящий звонит дольше, чем окно ожидания, — приложение не засыпает посреди звонка.
    await tester.pump(const Duration(seconds: 60));
    expect(engine.sleeps, 1);
    expect(engine.call.value?.phase, CallPhase.incoming);

    engine.hangUp();
    await tester.pump();
    await tester.pump(const Duration(seconds: 10));
    expect(engine.sleeps, 1, reason: 'после звонка ещё немного на связи');
    await tester.pump(_afterLinger);
    await tester.pump(_farewell);
    expect(engine.sleeps, 2);
    expect(_service(keeper), 'hide');
  });

  testWidgets('приложение запущено push-уведомлением: ждёт звонок, а не засыпает через 20 секунд', (tester) async {
    final (engine, keeper) = await _start(tester, wokenByPush: true);
    await _hide(tester);
    await tester.pump(const Duration(seconds: 30));
    expect(engine.sleeps, 0);
    await tester.pump(_afterWake);
    await tester.pump(_farewell);
    expect(engine.sleeps, 1);
  });

  testWidgets('открыли спящее приложение — оно сразу выходит на связь', (tester) async {
    final (engine, keeper) = await _start(tester);
    await _hide(tester);
    await tester.pump(_afterLinger);
    await tester.pump(_farewell);
    expect(engine.link.value.isOnline, isFalse);

    await _show(tester);
    expect(engine.connectedWith, [_info, _info]);
    expect(engine.link.value.isOnline, isTrue);
    expect(containerOf(tester).read(pushSleepProvider), isFalse);
    expect(_service(keeper), startsWith('standby'));
  });

  testWidgets('вернулись, пока приложение «прощалось» с АТС: оно остаётся на связи', (tester) async {
    final (engine, keeper) = await _start(tester);
    await _hide(tester);
    await tester.pump(_afterLinger);
    expect(engine.sleeps, 1);
    // Регистрация уже снята, но служба ещё не убрана — и тут человек открывает приложение.
    await _show(tester);
    await tester.pump(_farewell);
    expect(containerOf(tester).read(pushSleepProvider), isFalse);
    expect(engine.link.value.isOnline, isTrue);
    expect(_service(keeper), startsWith('standby'));
  });

  testWidgets('пока АТС не подтвердила регистрацию, приложение не засыпает (но и не ждёт вечно)', (tester) async {
    addTearDown(() => _lifecycle(tester, AppLifecycleState.resumed));
    if (tester.binding.lifecycleState == null) {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    }
    // Сеть ещё не поднялась: подключение идёт, но регистрации нет.
    final engine = _SlowEngine();
    final keeper = RecordingKeeper()..push = _info;
    await pumpApp(
      tester,
      saved: {...realAccount, 'pushWake': true},
      savedPassword: 'secret',
      engine: (_) => engine,
      keeper: keeper,
    );
    await _hide(tester);
    await tester.pump(const Duration(seconds: 60));
    expect(engine.sleeps, 0, reason: 'АТС ещё не знает адреса для push — уходить со связи рано');
    expect(_service(keeper), startsWith('standby'));

    // Регистрация наконец прошла — теперь можно спать.
    engine.linkState.value = LinkStatus.online;
    await tester.pump(const Duration(seconds: 6));
    await tester.pump(_farewell);
    expect(engine.sleeps, 1);
    expect(_service(keeper), 'hide');
  });

  testWidgets('сервер недоступен: через две минуты приложение всё же уходит со связи', (tester) async {
    addTearDown(() => _lifecycle(tester, AppLifecycleState.resumed));
    if (tester.binding.lifecycleState == null) {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    }
    final engine = _SlowEngine();
    await pumpApp(
      tester,
      saved: {...realAccount, 'pushWake': true},
      savedPassword: 'secret',
      engine: (_) => engine,
      keeper: RecordingKeeper()..push = _info,
    );
    await _hide(tester);
    await tester.pump(const Duration(seconds: 100));
    expect(engine.sleeps, 0);
    await tester.pump(const Duration(seconds: 30));
    await tester.pump(_farewell);
    expect(engine.sleeps, 1);
  });

  testWidgets('адрес для push сменился во время разговора: АТС узнаёт его сразу после звонка', (tester) async {
    final (engine, keeper) = await _start(tester);
    await tester.tap(find.byKey(tabKey(AppTab.dial)));
    await tester.pumpAndSettle();
    await callAndAnswer(tester, '1002');
    const fresh = PushInfo(provider: 'fcm', project: 'my-pbx', token: 'device-token-2');
    keeper.push = fresh;
    keeper.onPushTokenChanged.emit(null);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(engine.connectedWith, [_info], reason: 'во время разговора связь не трогаем');

    engine.hangUp();
    await tester.pumpAndSettle();
    expect(engine.connectedWith, [_info, fresh]);
    expect(engine.link.value.isOnline, isTrue);
  });

  testWidgets('телефон не сразу отдал сведения о push: приложение спрашивает снова', (tester) async {
    // Режим выбран, но сервисы Google ещё не ответили.
    final (engine, keeper) = await _start(tester, push: null);
    expect(engine.connectedWith, [null]);
    keeper.push = _info;
    await tester.pump(const Duration(seconds: 16));
    await tester.pump(const Duration(milliseconds: 100));
    expect(containerOf(tester).read(pushInfoProvider), _info);
    expect(engine.connectedWith, [null, _info]);
  });

  testWidgets('режим выключен: приложение на связи постоянно и про push АТС не сообщает', (tester) async {
    final (engine, keeper) = await _start(tester, mode: false);
    expect(engine.connectedWith, [null]);
    await _hide(tester);
    await tester.pump(const Duration(minutes: 5));
    expect(engine.sleeps, 0);
    expect(_service(keeper), startsWith('standby'));
  });

  testWidgets('push на телефоне нет: режим не действует, даже если был выбран', (tester) async {
    final (engine, keeper) = await _start(tester, push: null);
    expect(engine.connectedWith, [null]);
    await _hide(tester);
    await tester.pump(const Duration(minutes: 5));
    expect(engine.sleeps, 0);
    expect(_service(keeper), startsWith('standby'));
  });

  testWidgets('демонстрационная учётная запись: режим не действует', (tester) async {
    final (engine, keeper) = await _start(tester, account: demoAccount);
    expect(engine.connectedWith, [null]);
    await _hide(tester);
    await tester.pump(const Duration(minutes: 5));
    expect(engine.sleeps, 0);
  });

  testWidgets('переключатель в настройках виден, только если push на телефоне есть', (tester) async {
    await _start(tester, push: null, mode: false);
    await tester.tap(find.byKey(tabKey(AppTab.more)));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const Key('settings.background')),
      120,
      scrollable: scrollableOf('settings.list'),
    );
    expect(find.byKey(const Key('settings.pushWake')), findsNothing);
  });

  testWidgets('включили режим в настройках — АТС сразу получает сведения о push; выключили — забывает', (tester) async {
    final (engine, keeper) = await _start(tester, mode: false);
    expect(engine.connectedWith, [null]);
    await tester.tap(find.byKey(tabKey(AppTab.more)));
    await tester.pumpAndSettle();
    final toggle = find.byKey(const Key('settings.pushWake'));
    await tester.scrollUntilVisible(toggle, 120, scrollable: scrollableOf('settings.list'));
    await Scrollable.ensureVisible(tester.element(toggle), alignment: 0.5);
    await tester.pumpAndSettle();
    expect(find.text('Будить по звонку (пробный режим)'), findsOneWidget);
    expect(keeper.pushQuestions, 0, reason: 'режим не выбран — телефон у Google не регистрируем');

    await tester.tap(find.descendant(of: toggle, matching: find.text('Включено')));
    await tester.pumpAndSettle();
    expect(engine.connectedWith, [null, _info]);
    expect(engine.link.value.isOnline, isTrue);

    await tester.tap(find.descendant(of: toggle, matching: find.text('Выключено')));
    await tester.pumpAndSettle();
    // Обычная регистрация без сведений о push — знак для АТС, что будить этот телефон больше не надо.
    expect(engine.connectedWith, [null, _info, null]);
    expect(engine.link.value.isOnline, isTrue);
    expect(keeper.pushStops, 1, reason: 'адрес отозван и у Google');

    // Включили снова — адрес спрашиваем заново.
    final asked = keeper.pushQuestions;
    await tester.tap(find.descendant(of: toggle, matching: find.text('Включено')));
    await tester.pumpAndSettle();
    expect(keeper.pushQuestions, asked + 1);
    expect(engine.connectedWith, [null, _info, null, _info]);
  });

  testWidgets('«Звонки в фоне» выключены — адрес для push отозван и больше не запрашивается', (tester) async {
    final (engine, keeper) = await _start(tester);
    expect(engine.connectedWith.last, _info);
    final asked = keeper.pushQuestions;
    containerOf(tester).read(settingsProvider.notifier).setBackgroundLink(false);
    await tester.pumpAndSettle();
    expect(keeper.pushStops, 1);
    keeper.onPushTokenChanged.emit(null);
    await tester.pumpAndSettle();
    expect(keeper.pushQuestions, asked);
    expect(containerOf(tester).read(settingsProvider).pushWake, isTrue, reason: 'сам выбор режима остаётся');
  });

  testWidgets('строка режима в настройках помещается на маленьком телефоне на каждом языке', (tester) async {
    // Настройки смотрят в открытом приложении: говорим тесту, что окно на экране.
    if (tester.binding.lifecycleState == null) {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    } else {
      _lifecycle(tester, AppLifecycleState.resumed);
    }
    for (final lang in S.languageNames.keys) {
      await pumpApp(
        tester,
        saved: {...realAccount, 'lang': lang, 'pushWake': true},
        savedPassword: 'secret',
        size: const Size(320, 568),
        keeper: RecordingKeeper()..push = _info,
      );
      await tester.tap(find.byKey(tabKey(AppTab.more)));
      await tester.pumpAndSettle();
      final toggle = find.byKey(const Key('settings.pushWake'));
      await tester.scrollUntilVisible(toggle, 120, scrollable: scrollableOf('settings.list'));
      await Scrollable.ensureVisible(tester.element(toggle), alignment: 0.3);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'язык $lang');
      expect(find.text(S.byCode(lang).pushWake), findsOneWidget, reason: 'язык $lang');
      expect(find.text(S.byCode(lang).pushWakeNote), findsOneWidget, reason: 'язык $lang');
    }
  });

  testWidgets('адрес телефона для push сменился — АТС узнаёт новый', (tester) async {
    final (engine, keeper) = await _start(tester);
    const fresh = PushInfo(provider: 'fcm', project: 'my-pbx', token: 'device-token-2');
    keeper.push = fresh;
    keeper.onPushTokenChanged.emit(null);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(engine.connectedWith, [_info, fresh]);
  });

  testWidgets('выход из учётной записи: перед уходом АТС сообщают, что будить телефон не нужно', (tester) async {
    final (engine, keeper) = await _start(tester);
    await containerOf(tester).read(sessionProvider.notifier).signOut();
    await tester.pumpAndSettle();
    expect(engine.connectedWith, [_info, null]);
    expect(find.byKey(const Key('login.submit')), findsOneWidget);
  });

  testWidgets('во время разговора режим не переключает связь', (tester) async {
    final (engine, keeper) = await _start(tester, mode: false);
    await tester.tap(find.byKey(tabKey(AppTab.dial)));
    await tester.pumpAndSettle();
    await callAndAnswer(tester, '1002');
    // Не ждём: во время разговора use() ничего не делает, а что связь не тронута, видно ниже.
    unawaited(containerOf(tester).read(pushRegistrationProvider).use(_info));
    await tester.pump();
    expect(engine.sleeps, 0);
    expect(engine.connectedWith, [null]);
    expect(engine.call.value?.phase, CallPhase.active);
  });

  testWidgets('телефон медленно отдал новый адрес: АТС получает его, а второй раз телефон не спрашивают', (
    tester,
  ) async {
    final phone = _SlowPushKeeper();
    final (engine, _) = await _start(tester, keeper: phone);
    expect(engine.connectedWith, [_info]);
    // Новый адрес телефон отдаёт за 5 секунд — дольше, чем ждали ответа на повторный вопрос при регистрации.
    const fresh = PushInfo(provider: 'fcm', project: 'my-pbx', token: 'device-token-2');
    phone
      ..push = fresh
      ..delay = const Duration(seconds: 5);
    final asked = phone.asks;
    phone.onPushTokenChanged.emit(null);
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(seconds: 6));
    expect(engine.connectedWith, [_info, fresh], reason: 'регистрация — с тем адресом, который получили');
    expect(phone.asks, asked + 1, reason: 'телефон спросили один раз');

    // АТС знает, как будить телефон, — можно спать.
    await _hide(tester);
    await tester.pump(_afterLinger);
    await tester.pump(_farewell);
    expect(containerOf(tester).read(pushSleepProvider), isTrue);
    expect(engine.connectedWith, [_info, fresh]);
  });

  testWidgets('«Не беспокоить» отклонил входящий, пока менялся адрес: не спим, пока АТС не узнает новый', (
    tester,
  ) async {
    final engine = _SlowRejectEngine();
    final (_, keeper) = await _start(tester, engine: engine, settings: const {'dnd': true});
    await _hide(tester);
    // Правило отклонило входящий, человек его не видел, но движок ещё ждёт подтверждения от АТС.
    engine.simulateIncoming(number: '1002');
    await tester.pump();
    expect(engine.call.value, isNotNull);
    expect(containerOf(tester).read(callInProgressProvider), isFalse, reason: 'для управления сном звонка нет');
    // Тут же сменился адрес телефона для push — регистрироваться заново, пока движок занят, нельзя.
    const fresh = PushInfo(provider: 'fcm', project: 'my-pbx', token: 'device-token-2');
    keeper.push = fresh;
    keeper.onPushTokenChanged.emit(null);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(engine.connectedWith, [_info]);

    await tester.pump(_afterLinger);
    await tester.pump(_farewell);
    expect(containerOf(tester).read(pushSleepProvider), isFalse, reason: 'АТС знает только старый адрес');
    expect(_service(keeper), startsWith('standby'));

    // АТС подтвердила отказ — движок свободен, и регистрация с новым адресом проходит.
    engine.callState.value = null;
    await tester.pump();
    await tester.pump(const Duration(seconds: 6));
    expect(engine.connectedWith, [_info, fresh]);
    await tester.pump(const Duration(seconds: 6));
    await tester.pump(_farewell);
    expect(containerOf(tester).read(pushSleepProvider), isTrue);
    expect(_service(keeper), 'hide');
    expect(engine.connectedWith, [_info, fresh]);
  });

  testWidgets('управление сном пересобрали посреди засыпания: приложение снова на связи, потом спит как обычно', (
    tester,
  ) async {
    final (engine, keeper) = await _start(tester);
    await _hide(tester);
    // Чуть больше 20 секунд: движок уже ушёл со связи, а «прощание» (0,3 с) ещё идёт.
    await tester.pump(const Duration(milliseconds: 20100));
    expect(engine.sleeps, 1);
    expect(engine.link.value.isOnline, isFalse);

    final container = containerOf(tester);
    container.invalidate(pushSleepProvider);
    expect(container.read(pushSleepProvider), isFalse, reason: 'новая сборка начинает бодрствующей');
    await tester.pump();
    await tester.pump(_farewell);
    expect(container.read(pushSleepProvider), isFalse, reason: 'засыпание прежней сборки сон не объявило');
    expect(engine.link.value.isOnline, isTrue, reason: 'бодрствующее приложение — на связи');
    expect(_service(keeper), startsWith('standby'));

    await tester.pump(_afterLinger);
    await tester.pump(_farewell);
    expect(engine.sleeps, 2);
    expect(container.read(pushSleepProvider), isTrue);
    expect(_service(keeper), 'hide');
  });
}

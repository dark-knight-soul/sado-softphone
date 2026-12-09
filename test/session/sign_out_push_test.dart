// Выход в режиме «будить по звонку»: перед выходом АТС просят забыть адрес для push (регистрация без push).
// Эта просьба стоит в общей очереди с регистрациями с push, а сорвавшийся выход возвращает связь, какой она была.
//
// Журнал сбоев общий для всех тестов файла: тесты, которые на него смотрят, чистят его сами.
import 'dart:async';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sado/core/diagnostics/diagnostics_log.dart';
import 'package:sado/core/models/account.dart';
import 'package:sado/core/models/push_info.dart';
import 'package:sado/core/settings/settings_controller.dart';
import 'package:sado/session/engine_owner.dart';
import 'package:sado/session/push_registration.dart';
import 'package:sado/session/session_controller.dart';
import 'package:sado/sip/models/link_status.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fakes.dart';
import '../support/pump_app.dart';
import '../support/spy_engine.dart';
import 'broken_prefs.dart';

const _info = PushInfo(provider: 'fcm', project: 'my-pbx', token: 'device-token-1');

/// Имитация, которая помнит, просили ли её не сдаваться (`keepTrying`), и у которой по команде пропадает сеть.
class _Engine extends SpyEngine {
  /// `keepTrying` каждого подключения по порядку.
  final keepTrying = <bool>[];

  /// Сети нет: подключение кончается «сбой сети».
  bool offline = false;

  /// Пока задан — снятие регистрации «идёт» (АТС молчит): оно закончится, когда тест завершит этот шлюз.
  Completer<void>? sleepGate;

  @override
  Future<void> sleep() async {
    final gate = sleepGate;
    if (gate != null) await gate.future;
    await super.sleep();
  }

  @override
  Future<LinkStatus> connect(Account account, String password, {bool keepTrying = false, PushInfo? push}) {
    this.keepTrying.add(keepTrying);
    if (!offline) return super.connect(account, password, keepTrying: keepTrying, push: push);
    connectedWith.add(push);
    const status = LinkStatus(LinkState.failed, LinkError.network);
    linkState.value = status;
    return Future.value(status);
  }
}

/// Владелец движка, у которого по команде один раз падает уход со связи — так падает просьба в очереди.
class _FlakyOwner extends EngineOwner {
  _FlakyOwner(super.ref);

  bool failSleep = false;

  @override
  Future<void> sleep() async {
    if (failSleep) {
      failSleep = false;
      throw StateError('уйти со связи не вышло');
    }
    await super.sleep();
  }
}

/// Запускает приложение с настоящей учётной записью в режиме «будить по звонку»; приложение открыто на экране.
Future<PumpedApp> _start(
  WidgetTester tester,
  _Engine engine, {
  SharedPreferences Function(SharedPreferences prefs)? wrapPrefs,
  List<Override> overrides = const [],
}) async {
  if (tester.binding.lifecycleState == null) {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  }
  final app = await pumpApp(
    tester,
    saved: {...realAccount, 'pushWake': true},
    savedPassword: 'secret',
    engine: (_) => engine,
    keeper: RecordingKeeper()..push = _info,
    wrapPrefs: wrapPrefs,
    overrides: overrides,
  );
  expect(engine.connectedWith, [_info], reason: 'АТС знает, как будить телефон');
  return app;
}

void main() {
  setUp(diagnosticsLog.clear);
  tearDown(diagnosticsLog.clear);

  testWidgets('выход без сети: адрес остаётся на АТС, в журнале — итог без личных данных, выход доходит до конца', (
    tester,
  ) async {
    final engine = _Engine();
    await _start(tester, engine);
    engine.offline = true;

    await containerOf(tester).read(sessionProvider.notifier).signOut();
    await tester.pumpAndSettle();
    expect(engine.connectedWith, [_info, null], reason: 'попытка забыть push была — одна');
    final entry = diagnosticsLog.entries.singleWhere((e) => e.place == 'EngineOwner.reconnectWithoutPush');
    expect(entry.errorType, isNull, reason: 'это итог регистрации, а не пойманная ошибка');
    expect(entry.text, contains('failed, network'));
    final text = diagnosticsLog.export();
    for (final secret in ['1003', 'secret', 'sado.test', 'device-token-1', 'my-pbx']) {
      expect(text, isNot(contains(secret)), reason: '«$secret» попало в журнал:\n$text');
    }
    expect(find.byKey(const Key('login.submit')), findsOneWidget, reason: 'без сети выйти всё равно можно');
  });

  testWidgets('включили режим и сразу вышли: выход дожидается регистрации с push и просит АТС её забыть', (
    tester,
  ) async {
    final engine = _Engine();
    await pumpApp(tester, saved: realAccount, savedPassword: 'secret', engine: (_) => engine);
    expect(engine.connectedWith, [null]);
    final container = containerOf(tester);

    // Как слушатель режима в управлении сном: регистрация с push только началась, а человек уже нажал «Выйти».
    unawaited(container.read(pushRegistrationProvider).use(_info));
    final leaving = container.read(sessionProvider.notifier).signOut();
    await tester.pumpAndSettle();
    await leaving;
    expect(engine.connectedWith, [null, _info, null], reason: 'последней АТС получила регистрацию без push');
    expect(find.byKey(const Key('login.submit')), findsOneWidget);
  });

  testWidgets('посреди выхода просят сообщить АТС push (кончился звонок, сменился адрес): не сообщаем', (tester) async {
    final engine = _Engine();
    final app = await _start(tester, engine);
    final gate = app.passwords.clearGate = Completer<void>();
    final container = containerOf(tester);
    final leaving = container.read(sessionProvider.notifier).signOut();
    await tester.pump();
    expect(engine.connectedWith, [_info, null]);

    await container.read(pushRegistrationProvider).use(_info);
    expect(engine.connectedWith, [_info, null], reason: 'АТС уже попросили забыть адрес — человек выходит');

    gate.complete();
    await tester.pumpAndSettle();
    await leaving;
    expect(find.byKey(const Key('login.submit')), findsOneWidget);
  });

  testWidgets('выход сорвался после того, как АТС забыла push: связь возвращается — с push и с повторами', (
    tester,
  ) async {
    final engine = _Engine();
    final app = await _start(tester, engine);
    final gate = app.passwords.clearGate = Completer<void>();
    final container = containerOf(tester);
    final leaving = container.read(sessionProvider.notifier).signOut();
    await tester.pump();
    expect(engine.connectedWith, [_info, null]);
    expect(engine.keepTrying.last, isFalse, reason: 'регистрация без push — одна попытка');

    gate.completeError(StateError('телефон не дал стереть пароль'));
    await expectLater(leaving, throwsStateError);
    await tester.pumpAndSettle();
    expect(container.read(sessionProvider), isNotNull, reason: 'человек остался вошедшим');
    expect(engine.connectedWith, [_info, null, _info], reason: 'АТС снова знает, как будить телефон');
    expect(engine.keepTrying.last, isTrue, reason: 'и связь снова не сдаётся, если сервер недоступен');
    expect(engine.sleeps, 2, reason: 'перед каждой сменой сведений о push регистрацию сначала снимают');
    expect(engine.link.value.isOnline, isTrue);
    expect(container.read(engineOwnerProvider).requestedPush, _info);
  });

  testWidgets('не стёрлась только учётная запись: связь без пароля не вернуть — выход повторяется и не зацикливается', (
    tester,
  ) async {
    final engine = _Engine();
    final app = await _start(tester, engine, wrapPrefs: (prefs) => BrokenPrefs(prefs, brokenRemove: 'account.server'));
    await expectLater(containerOf(tester).read(sessionProvider.notifier).signOut(), throwsStateError);
    await tester.pumpAndSettle();
    expect(app.passwords.value, isNull, reason: 'пароль уже стёрт');
    // Возврат связи нашёл, что пароля нет, и попросил выйти ещё раз; тот выход тоже упёрся в учётную запись.
    expect(app.passwords.clears, inInclusiveRange(1, 2), reason: 'выход не повторяется по кругу');
    expect(engine.connectedWith, [_info, null], reason: 'push АТС больше не получает');
    expect(diagnosticsLog.entries.map((e) => e.place), contains('EngineOwner.passwordLost'));
    expect(containerOf(tester).read(sessionProvider), isNotNull, reason: 'выход доведут при следующем запуске');
  });

  testWidgets('посреди выхода выключили «Будить по звонку», а выход сорвался: связь возвращается уже без push', (
    tester,
  ) async {
    final engine = _Engine();
    final app = await _start(tester, engine);
    final gate = app.passwords.clearGate = Completer<void>();
    final container = containerOf(tester);
    final leaving = container.read(sessionProvider.notifier).signOut();
    await tester.pump();
    expect(engine.connectedWith, [_info, null]);

    // Управление сном просит сообщить АТС, что push больше нет; посреди выхода АТС не трогаем, но запоминаем.
    container.read(settingsProvider.notifier).setPushWake(false);
    await tester.pump();
    expect(engine.connectedWith, [_info, null]);

    gate.completeError(StateError('телефон не дал стереть пароль'));
    await expectLater(leaving, throwsStateError);
    await tester.pumpAndSettle();
    expect(container.read(sessionProvider), isNotNull, reason: 'человек остался вошедшим');
    expect(engine.connectedWith, [_info, null, null], reason: 'режим выключен — прежний push АТС не получает');
    expect(engine.keepTrying.last, isTrue, reason: 'связь снова не сдаётся, если сервер недоступен');
    expect(container.read(engineOwnerProvider).requestedPush, isNull);
  });

  testWidgets('просьба в очереди упала: следующая её ошибку не получает и выполняется', (tester) async {
    final engine = _Engine();
    late _FlakyOwner owner;
    await _start(
      tester,
      engine,
      overrides: [
        engineOwnerProvider.overrideWith((ref) {
          owner = _FlakyOwner(ref);
          ref.onDispose(owner.dispose);
          return owner;
        }),
      ],
    );
    final registration = containerOf(tester).read(pushRegistrationProvider);

    owner.failSleep = true;
    final first = registration.use(null);
    final second = registration.use(null);
    await expectLater(first, throwsStateError, reason: 'ошибку получает тот, кто просил');
    await second;
    expect(engine.connectedWith, [_info, null], reason: 'вторая просьба дошла до АТС');
    expect(owner.requestedPush, isNull);
  });

  testWidgets('АТС молчит: шаг «забыть push» выход ждёт не дольше 5 с, дальше идёт сам, в журнале — заметка', (
    tester,
  ) async {
    final engine = _Engine();
    await _start(tester, engine);
    engine.sleepGate = Completer<void>();

    var done = false;
    final leaving = containerOf(tester).read(sessionProvider.notifier).signOut().whenComplete(() => done = true);
    await tester.pump(const Duration(milliseconds: 4900));
    expect(done, isFalse, reason: 'до срока выход ждёт ответа АТС');
    await tester.pump(const Duration(milliseconds: 200));
    expect(done, isTrue, reason: 'срок вышел — выход дошёл до конца');
    await leaving;
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('login.submit')), findsOneWidget);
    final entry = diagnosticsLog.entries.singleWhere((e) => e.place == 'PushRegistration.forget');
    expect(entry.errorType, isNull);
    expect(entry.text, contains('5 с'));
  });

  testWidgets('пароля уже нет: забыть push нечем — в журнале заметка без личных данных, выход доходит до конца', (
    tester,
  ) async {
    final engine = _Engine();
    final app = await _start(tester, engine);
    app.passwords.value = null;

    await containerOf(tester).read(sessionProvider.notifier).signOut();
    await tester.pumpAndSettle();
    expect(engine.connectedWith, [_info], reason: 'регистрации без push не было');
    final entry = diagnosticsLog.entries.singleWhere((e) => e.place == 'EngineOwner.reconnectWithoutPush');
    expect(entry.errorType, isNull);
    expect(entry.text, contains('нет пароля'));
    final text = diagnosticsLog.export();
    for (final secret in ['1003', 'secret', 'sado.test', 'device-token-1', 'my-pbx']) {
      expect(text, isNot(contains(secret)), reason: '«$secret» попало в журнал:\n$text');
    }
    expect(find.byKey(const Key('login.submit')), findsOneWidget);
  });
}

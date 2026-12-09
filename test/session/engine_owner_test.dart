// Жизнь движка звонков: его создаёт и закрывает один владелец (session/engine_owner.dart),
// а engineProvider только отдаёт движок того, кто вошёл.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sado/core/diagnostics/diagnostics_log.dart';
import 'package:sado/core/models/account.dart';
import 'package:sado/core/models/push_info.dart';
import 'package:sado/session/engine_owner.dart';
import 'package:sado/session/engine_provider.dart';
import 'package:sado/session/link_controller.dart';
import 'package:sado/session/push_registration.dart';
import 'package:sado/session/session_controller.dart';
import 'package:sado/sip/call_engine.dart';
import 'package:sado/sip/demo_engine.dart';
import 'package:sado/sip/models/link_status.dart';

import '../support/fakes.dart';
import '../support/pump_app.dart';
import '../support/spy_engine.dart';

/// Имитация, которая считает, сколько раз её закрыли, и помнит, как её просили подключиться.
class _TrackedEngine extends DemoEngine {
  _TrackedEngine({this.fails = false, this.throws = false});

  /// Отвечать на подключение «неверный пароль».
  final bool fails;

  /// Падать при подключении — с номером и паролем в тексте ошибки, как бывает у библиотек.
  final bool throws;

  int disposed = 0;

  /// С какими [CallEngine.connect] `keepTrying` к ней обращались.
  final connects = <bool>[];

  @override
  Future<LinkStatus> connect(Account account, String password, {bool keepTrying = false, PushInfo? push}) {
    connects.add(keepTrying);
    if (throws) throw StateError('регистрация sip:${account.number}@pbx.example.com с паролем $password не прошла');
    if (!fails) return super.connect(account, password, keepTrying: keepTrying, push: push);
    const status = LinkStatus(LinkState.failed, LinkError.auth);
    linkState.value = status;
    return Future.value(status);
  }

  @override
  void dispose() {
    // Повторное закрытие только считаем: настоящее закрытие во второй раз завершилось бы ошибкой.
    if (disposed++ == 0) super.dispose();
  }
}

void main() {
  testWidgets('вход, выход и снова вход: старый движок закрыт ровно один раз, новый — другой', (tester) async {
    final engines = <_TrackedEngine>[];
    await pumpApp(tester, saved: {'lang': 'ru'}, engine: (_) => (engines..add(_TrackedEngine())).last);
    final container = containerOf(tester);
    final session = container.read(sessionProvider.notifier);
    // Никто не вошёл — движка нет, и создавать его незачем.
    expect(engines, isEmpty);
    expect(container.read(engineProvider), isNull);

    await session.signIn(server: 'sado.test', number: '1003', password: 'secret');
    await tester.pumpAndSettle();
    expect(engines, hasLength(1));
    // Движок, которым проверяли пароль, и есть движок вошедшего: второго подключения к АТС нет.
    expect(container.read(engineProvider), same(engines[0]));
    expect(engines[0].connects, [false]);
    expect(engines[0].disposed, 0);

    await session.signOut();
    await tester.pumpAndSettle();
    expect(container.read(engineProvider), isNull);
    expect(engines[0].disposed, 1);
    expect(engines, hasLength(1));

    await session.signIn(server: 'sado.test', number: '1003', password: 'secret');
    await tester.pumpAndSettle();
    expect(engines, hasLength(2));
    expect(container.read(engineProvider), same(engines[1]));
    expect(container.read(linkProvider).isOnline, isTrue);
    expect(engines[0].disposed, 1, reason: 'старый движок второй раз не закрывают');
    expect(engines[1].disposed, 0);

    // Приложение закрыто — закрыт и последний движок, тоже один раз.
    await tester.pumpWidget(const SizedBox());
    expect(engines.map((e) => e.disposed), [1, 1]);
  });

  testWidgets('выход: движок закрыт сразу, как только о выходе узнали, — без ожидания кадра', (tester) async {
    final engines = <_TrackedEngine>[];
    await pumpApp(
      tester,
      saved: realAccount,
      savedPassword: 'secret',
      engine: (_) => (engines..add(_TrackedEngine())).last,
    );
    final container = containerOf(tester);

    await container.read(sessionProvider.notifier).signOut();
    expect(container.read(engineProvider), isNull);
    expect(engines.single.disposed, 1);
    await tester.pumpAndSettle();
    expect(engines.single.disposed, 1);
  });

  testWidgets('запуск с сохранённой учётной записью: движок один и подключается сам, не сдаваясь', (tester) async {
    final engines = <_TrackedEngine>[];
    await pumpApp(
      tester,
      saved: realAccount,
      savedPassword: 'secret',
      engine: (_) => (engines..add(_TrackedEngine())).last,
    );
    final container = containerOf(tester);
    expect(engines, hasLength(1));
    expect(engines.single.connects, [true]);
    // Сколько бы раз движок ни спрашивали, он тот же.
    expect(container.read(engineProvider), same(engines.single));
    expect(container.read(engineProvider), same(engines.single));
    expect(engines, hasLength(1));
  });

  testWidgets('сменился движок: просьба о push прежнего к новому не относится — новому push сообщают заново', (
    tester,
  ) async {
    if (tester.binding.lifecycleState == null) {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    }
    const info = PushInfo(provider: 'fcm', project: 'my-pbx', token: 'device-token-1');
    final engines = <SpyEngine>[];
    await pumpApp(
      tester,
      saved: {...realAccount, 'pushWake': true},
      savedPassword: 'secret',
      engine: (_) => (engines..add(SpyEngine())).last,
      keeper: RecordingKeeper()..push = info,
    );
    final container = containerOf(tester);
    final owner = container.read(engineOwnerProvider);
    expect(engines.single.connectedWith, [info]);
    expect(owner.requestedPush, info);

    // Новый движок вошёл с экрана входа — без push.
    await container.read(sessionProvider.notifier).signIn(server: 'sado.test', number: '1004', password: 'secret2');
    await tester.pumpAndSettle();
    expect(container.read(engineProvider), same(engines[1]));
    expect(engines[1].connectedWith, [null]);
    expect(owner.requestedPush, isNull, reason: 'новый движок регистрировали без push');

    // Поэтому просьба сообщить АТС push (так делает управление сном перед тем, как уснуть) не пропускается.
    await container.read(pushRegistrationProvider).use(info);
    expect(engines[1].connectedWith, [null, info]);
    expect(owner.requestedPush, info);
  });

  testWidgets('вход не удался: движок, которым проверяли пароль, закрыт и движком вошедшего не стал', (tester) async {
    final engines = <_TrackedEngine>[];
    await pumpApp(tester, saved: {'lang': 'ru'}, engine: (_) => (engines..add(_TrackedEngine(fails: true))).last);
    final container = containerOf(tester);

    final result = await container
        .read(sessionProvider.notifier)
        .signIn(server: 'sado.test', number: '1003', password: 'wrong');
    await tester.pumpAndSettle();
    expect(result.error, LinkError.auth);
    expect(engines.single.disposed, 1);
    expect(container.read(sessionProvider), isNull);
    expect(container.read(engineProvider), isNull);
  });

  testWidgets('движок упал при входе: вход не удался, а в журнале сбоев — тип ошибки, без номера и пароля', (
    tester,
  ) async {
    diagnosticsLog.clear();
    final engines = <_TrackedEngine>[];
    await pumpApp(tester, saved: {'lang': 'ru'}, engine: (_) => (engines..add(_TrackedEngine(throws: true))).last);
    final container = containerOf(tester);

    final result = await container
        .read(sessionProvider.notifier)
        .signIn(server: 'sado.test', number: '1003', password: 'hunter2');
    await tester.pumpAndSettle();
    expect(result.state, LinkState.failed);
    expect(engines.single.disposed, 1);
    expect(container.read(sessionProvider), isNull);

    final entry = diagnosticsLog.entries.singleWhere((entry) => entry.place == 'EngineOwner.prepare');
    expect(entry.errorType, 'StateError');
    expect(entry.codeLine, isNotNull, reason: 'где в коде упало — видно');
    final text = diagnosticsLog.export();
    for (final secret in ['1003', 'hunter2', 'pbx.example.com', 'sip:']) {
      expect(text, isNot(contains(secret)), reason: '«$secret» попало в журнал:\n$text');
    }
  });
}

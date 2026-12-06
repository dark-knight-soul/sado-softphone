// Стенд для тестов настоящего движка без сети: движок собран как в приложении, но вместо библиотеки звонков,
// камеры и звуковой части телефона стоят подделки. Тест играет роль АТС и собеседников.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sado/core/models/account.dart';
import 'package:sado/core/models/push_info.dart';
import 'package:sado/sip/models/call_failure.dart';
import 'package:sado/sip/models/call_info.dart';
import 'package:sado/sip/models/link_status.dart';
import 'package:sado/sip/real/sip_engine.dart';

import 'fake_sip.dart';
import 'fake_webrtc.dart';

class Rig {
  /// [reofferDelay] — «медленная АТС» для всех подключений стенда (см. [FakeHelper.reofferDelay]).
  Rig({Duration? reofferDelay}) {
    platform.install();
    engine = SipEngine(
      newHelper: () {
        final helper = FakeHelper()..reofferDelay = reofferDelay;
        helpers.add(helper);
        return helper;
      },
      openCamera: camera.open,
    );
    _failures = engine.failures.listen((e) => failures.add(e.kind));
    // Записываем каждое изменение обоих полей: по этой ленте видно, в каком порядке движок их обновляет.
    engine.call.addListener(_snapshot);
    engine.other.addListener(_snapshot);
  }

  static const account = Account(server: 'ws://pbx.test/ws', number: '1007');

  final platform = FakeWebRtcPlatform();
  final camera = FakeCamera();

  /// Все экземпляры библиотеки, которые создал движок (на каждое подключение — новый).
  final helpers = <FakeHelper>[];
  late final SipEngine engine;

  /// Сбои звонков, о которых движок сообщил.
  final failures = <CallFailure>[];

  /// Лента состояний (текущий звонок, второй звонок) после каждого изменения.
  final timeline = <(CallInfo?, CallInfo?)>[];

  late final StreamSubscription<CallFailureEvent> _failures;
  bool _closed = false;
  bool _engineDisposed = false;

  /// Экземпляр библиотеки нынешнего подключения.
  FakeHelper get helper => helpers.last;

  CallInfo? get call => engine.call.value;
  CallInfo? get other => engine.other.value;

  void _snapshot() => timeline.add((engine.call.value, engine.other.value));

  /// Подключается к «АТС» и регистрируется.
  Future<void> online({bool keepTrying = false, PushInfo? push}) async {
    final result = engine.connect(account, 'secret', keepTrying: keepTrying, push: push);
    helper.confirmRegistration();
    expect(await result, LinkStatus.online);
  }

  /// Мы позвонили на [number], там ответили — идёт разговор.
  Future<FakeCall> talkOut(WidgetTester tester, [String number = '1002']) async {
    engine.dial(number);
    await tester.pump();
    final call = helper.outgoing();
    helper.confirm(call);
    await tester.pump();
    expect(engine.call.value?.phase, CallPhase.active);
    return call;
  }

  /// Нам позвонили с [number], мы ответили — идёт разговор.
  Future<FakeCall> talkIn(WidgetTester tester, [String number = '1001']) async {
    final call = helper.incoming(number);
    engine.accept();
    helper.confirm(call);
    await tester.pump();
    expect(engine.call.value?.phase, CallPhase.active);
    return call;
  }

  /// Два соединённых разговора: первый (исходящий на 1002) на удержании, второй (входящий с 1005) — текущий.
  Future<({FakeCall held, FakeCall current})> twoCalls(WidgetTester tester) async {
    final first = await talkOut(tester);
    final second = helper.incoming('1005');
    engine.acceptOther();
    helper.confirm(second);
    await tester.pump();
    expect(engine.call.value?.number, '1005');
    expect(engine.other.value?.held, isTrue);
    return (held: first, current: second);
  }

  /// Закрывает движок (если тест не закрыл его сам) и убирает подделки.
  void close() {
    if (_closed) return;
    _closed = true;
    disposeEngine();
    unawaited(_failures.cancel());
    platform.uninstall();
  }

  /// Закрывает движок посреди теста (чтобы проверить, что после этого ничего не ломается).
  void disposeEngine() {
    if (_engineDisposed) return;
    _engineDisposed = true;
    engine.dispose();
  }
}

/// Тест движка на стенде [Rig]. Время в таких тестах идёт только по команде `tester.pump(…)`,
/// поэтому ожидания в 15 секунд проходят мгновенно. [reofferDelay] — «медленная АТС» (по умолчанию нет).
void engineTest(String name, Future<void> Function(WidgetTester tester, Rig rig) body, {Duration? reofferDelay}) {
  testWidgets(name, (tester) async {
    final rig = Rig(reofferDelay: reofferDelay);
    try {
      await body(tester, rig);
    } finally {
      rig.close();
      // Даём завершиться тому, что движок оставил «на потом» при закрытии.
      await tester.pump();
    }
  });
}

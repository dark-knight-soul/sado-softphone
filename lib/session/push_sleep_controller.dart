import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/utils/ref_listen.dart';
import '../platform/phone_push_provider.dart';
import 'call_in_progress_provider.dart';
import 'engine_owner.dart';
import 'link_controller.dart';
import 'push_info_controller.dart';
import 'push_registration.dart';

/// «Спит» ли приложение в режиме «будить по звонку» (true — ушло со связи и ждёт push).
///
/// Приложение бодрствует, пока его видно на экране, пока идёт звонок и ещё немного после: после запуска
/// (успеть сообщить АТС адрес для push), после сворачивания и после звонка. Получив push, оно бодрствует
/// дольше — ждёт сам звонок. В остальное время уходит со связи; фоновую службу тогда убирает
/// call_notifications_bridge.dart.
///
/// Это про связь с АТС, поэтому лежит в слое session. Про звонки слой не знает; «идёт ли звонок» ему
/// сообщает [callInProgressProvider] — ответ туда подставляет сборка приложения (`app/overrides.dart`).
///
/// Работает сам, с запуска приложения: его держит список фоновой работы в `app/bootstrap.dart`.
class PushSleepController extends Notifier<bool> {
  /// Сколько ждать звонка после push «проснись».
  static const wakeWindow = Duration(seconds: 40);

  /// Сколько оставаться на связи после запуска, сворачивания и конца звонка.
  static const linger = Duration(seconds: 20);

  /// Не засыпаем, пока АТС не подтвердила регистрацию: иначе она может не знать нынешнего адреса для push
  /// (после перезагрузки телефона сеть появляется не сразу). Но и ждать вечно нельзя — это батарея.
  static const registerPatience = Duration(minutes: 2);

  /// Как часто проверять, появилась ли регистрация, пока её ждём.
  static const _recheck = Duration(seconds: 5);

  /// Небольшая пауза перед остановкой фоновой службы после ухода со связи.
  static const _farewell = Duration(milliseconds: 300);

  bool _visible = false;
  DateTime _awakeUntil = DateTime.fromMillisecondsSinceEpoch(0);

  /// С какого момента приложение пытается выйти на связь в нынешнем периоде бодрствования.
  DateTime _awakeSince = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _timer;
  bool _goingToSleep = false;

  /// Движку уже сказано уйти со связи (даже если фоновая служба ещё не убрана).
  bool _engineAsleep = false;

  @override
  bool build() {
    final phone = ref.watch(phonePushProvider);
    ref.listenAppLifecycle(_lifecycleChanged);
    ref.onDispose(() => _timer?.cancel());
    // Объект контроллера переживает пересборку (так устроен Riverpod 3), а с ним и поля. Новая сборка начинает
    // бодрствующей (state = false), поэтому засыпание, начатое прежней, отменяем: дойдя до конца, оно иначе
    // объявило бы сон. А «движок уже усыплён» — правда о самом движке, а не о сборке: отметку не стираем,
    // её снимет первая же проверка ниже ([_evaluate]), разбудив движок. Сотри её здесь — движок остался бы
    // без связи, хотя приложение считает себя бодрствующим.
    _goingToSleep = false;
    _visible = _isVisible(WidgetsBinding.instance.lifecycleState);
    _awakeSince = clock.now();
    _stayAwake(linger);

    ref.onDispose(
      phone.onPushWake.listen((_) {
        _stayAwake(wakeWindow);
        _evaluate();
      }),
    );
    // Push мог запустить приложение раньше, чем этот код начал слушать события.
    unawaited(
      phone.takePushWake().then((woken) {
        if (!woken || !ref.mounted) return;
        _stayAwake(wakeWindow);
        _evaluate();
      }),
    );

    ref.listen(activePushInfoProvider, (previous, next) {
      // Режим включили, выключили или сменился адрес телефона — АТС должна узнать об этом сразу.
      _stayAwake(linger);
      unawaited(ref.read(pushRegistrationProvider).use(next));
      _evaluate();
    });
    ref.listen(callInProgressProvider, (previous, inCall) {
      // Звонков не осталось — ещё немного остаёмся на связи: могут перезвонить. Заодно применяем смену
      // режима или адреса для push, если она пришла во время звонка (тогда связь трогать было нельзя).
      if ((previous ?? false) && !inCall) {
        _stayAwake(linger);
        unawaited(ref.read(pushRegistrationProvider).use(ref.read(activePushInfoProvider)));
      }
      _evaluate();
    });
    // Регистрация появилась или пропала — возможно, теперь можно (или уже нельзя) засыпать.
    ref.listen(linkProvider, (_, _) => _evaluate());
    unawaited(
      Future.microtask(() {
        if (ref.mounted) _evaluate();
      }),
    );
    return false;
  }

  static bool _isVisible(AppLifecycleState? state) =>
      state == AppLifecycleState.resumed || state == AppLifecycleState.inactive;

  void _stayAwake(Duration time) {
    final until = clock.now().add(time);
    if (until.isAfter(_awakeUntil)) _awakeUntil = until;
  }

  /// Окно приложения показали, свернули или закрыли.
  void _lifecycleChanged(AppLifecycleState state) {
    final visible = _isVisible(state);
    if (_visible && !visible) _stayAwake(linger);
    _visible = visible;
    _evaluate();
  }

  void _evaluate() {
    _timer?.cancel();
    final active = ref.read(activePushInfoProvider);
    if (active == null) {
      // Режим не действует: приложение на связи постоянно (или не на связи вовсе — это решают другие).
      // Спавший движок будит регистрация без push, которую просит слушатель режима в [build].
      _goingToSleep = false;
      _engineAsleep = false;
      if (state) state = false;
      return;
    }
    final now = clock.now();
    final inCall = ref.read(callInProgressProvider);
    if (_visible || inCall || now.isBefore(_awakeUntil)) {
      _goingToSleep = false;
      if (state) state = false;
      if (_engineAsleep) {
        _engineAsleep = false;
        _awakeSince = now;
        unawaited(ref.read(engineOwnerProvider).wake(push: active));
      }
      if (!_visible && !inCall) _recheckIn(_awakeUntil.difference(now) + const Duration(milliseconds: 50));
      return;
    }
    if (state || _goingToSleep) return;
    if (ref.read(engineOwnerProvider).requestedPush != active) {
      // Регистрацию просили не с действующими сведениями о push: их сменили, когда связь трогать было нельзя
      // (движок был занят входящим, отклонённым «Не беспокоить»), телефон при запуске не успел их дать или
      // сменился сам движок. Что регистрация с ними дошла до АТС, проверяем ниже — по связи.
      // Уснув так, телефон не дождался бы звонка: АТС будила бы его по старому адресу или не будила вовсе.
      // Сначала сообщаем ей действующие сведения, потом проверяем снова; ждать подтверждения регистрации
      // ([registerPatience]) начинаем заново — это новая регистрация.
      _awakeSince = now;
      unawaited(ref.read(pushRegistrationProvider).use(active));
      _recheckIn(_recheck);
      return;
    }
    if (!ref.read(linkProvider).isOnline && now.difference(_awakeSince) < registerPatience) {
      // Регистрация ещё не подтверждена — подождём её, прежде чем уходить со связи.
      _recheckIn(_recheck);
      return;
    }
    _goingToSleep = true;
    unawaited(_sleep());
  }

  /// Проверить всё заново через [after]. Прежний таймер снимаем здесь же, а не только в начале [_evaluate]:
  /// чтение провайдеров внутри [_evaluate] может тут же доставить отложенное изменение (сменился режим,
  /// закончился звонок), и тогда [_evaluate] успевает отработать ещё раз и поставить свой таймер.
  void _recheckIn(Duration after) {
    _timer?.cancel();
    _timer = Timer(after, _evaluate);
  }

  Future<void> _sleep() async {
    _engineAsleep = true;
    // Движок сам дожидается от АТС подтверждения, что регистрация снята.
    await ref.read(engineOwnerProvider).sleep();
    await Future<void>.delayed(_farewell);
    // За это время приложение могли открыть или разбудить — тогда спать уже не нужно.
    if (!ref.mounted || !_goingToSleep) return;
    _goingToSleep = false;
    state = true;
  }
}

final pushSleepProvider = NotifierProvider<PushSleepController, bool>(PushSleepController.new);

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/widgets.dart';

import '../core/models/account.dart';
import '../core/models/push_info.dart';
import 'call_engine.dart';
import 'models/audio_route.dart';
import 'models/call_info.dart';
import 'models/link_status.dart';

/// Имитация звонков без АТС: «связь» есть сразу, «собеседник» отвечает через [answerAfter].
/// Нужна для демонстрации (сервер `demo`) и как основа для подделки в тестах.
///
/// Здесь только то, что нужно демонстрации. Всё, что нужно лишь тестам (счётчики, «что просили», переключатели
/// поведения, лишние устройства звука, входящий с видео, «собеседник положил трубку»), — у наследника в тестах
/// (test/support/spy_engine.dart). Сверх открытого наследникам в [CallEngine] имитация открывает ему только [ring].
class DemoEngine extends CallEngine {
  DemoEngine({this.answerAfter = const Duration(seconds: 2)}) {
    routesState.value = const [AudioRoute(AudioKind.earpiece), AudioRoute(AudioKind.speaker)];
  }

  /// Через сколько «собеседник» отвечает на вызов.
  final Duration answerAfter;

  Timer? _answerTimer;

  /// Как настоящий движок, во время звонка со связи не уходит.
  @override
  Future<void> sleep() async {
    if (call.value != null || other.value != null) return;
    linkState.value = LinkStatus.offline;
  }

  @override
  Future<LinkStatus> connect(Account account, String password, {bool keepTrying = false, PushInfo? push}) async {
    linkState.value = LinkStatus.online;
    return LinkStatus.online;
  }

  @override
  void dial(String number, {String? name, bool video = false}) {
    if (call.value != null || number.isEmpty) return;
    // В имитации отмечаем звонок защищённым, чтобы был виден весь экран.
    callState.value = CallInfo(
      phase: CallPhase.outgoing,
      number: number,
      name: name,
      incoming: false,
      secure: true,
      video: video,
      camera: video,
      id: nextCallId(),
    );
    _answerTimer = Timer(answerAfter, () {
      final c = call.value;
      if (c?.phase == CallPhase.outgoing) {
        // В видеозвонке телефон держат перед собой — звук сразу в динамик.
        callState.value = c!.copyWith(phase: CallPhase.active, since: clock.now(), speaker: c.video ? true : null);
      }
    });
  }

  /// Показывает входящий звонок (кнопка в настройках, чтобы посмотреть экран).
  @override
  void simulateIncoming({required String number, String? name}) {
    ring(
      CallInfo(phase: CallPhase.incoming, number: number, name: name, incoming: true, secure: true, id: nextCallId()),
    );
  }

  /// Входящий [info] звонит: без звонка он становится текущим, во время разговора — вторым, ожидающим ответа.
  /// Так же, как настоящий движок, имитация не принимает третий звонок и второй, пока первый ещё не соединился:
  /// тогда возвращает false (настоящий движок ответил бы «занято»; звонящего у имитации нет).
  @protected
  bool ring(CallInfo info) {
    final c = call.value;
    if (c == null) {
      callState.value = info;
    } else if (c.phase == CallPhase.active && other.value == null) {
      otherState.value = info;
    } else {
      return false;
    }
    return true;
  }

  @override
  void accept() {
    final c = call.value;
    if (c?.phase != CallPhase.incoming) return;
    // На видеозвонок отвечаем с включённой камерой и звуком в динамик.
    callState.value = c!.copyWith(
      phase: CallPhase.active,
      since: clock.now(),
      camera: c.video,
      speaker: c.video ? true : null,
    );
  }

  @override
  void hangUp() {
    _answerTimer?.cancel();
    final o = other.value;
    if (o == null) {
      callState.value = null;
      return;
    }
    // Второй звонок занимает место текущего: удержанный снимается с удержания, звук остаётся там же,
    // ожидающий снова звонит как обычный входящий. Сначала [call], потом [other] — см. CallEngine.other.
    final route = call.value?.route ?? o.route;
    callState.value = o.phase == CallPhase.active ? o.copyWith(held: false, route: route) : o;
    otherState.value = null;
  }

  @override
  void acceptOther() {
    final c = call.value;
    final o = other.value;
    if (c == null || o?.phase != CallPhase.incoming || c.phase != CallPhase.active) return;
    // Как в настоящем движке: сначала удержание текущего, потом ответ. И пишем в том же порядке, что он:
    // сначала [call], потом [other].
    callState.value = o!.copyWith(phase: CallPhase.active, since: clock.now(), route: c.route);
    otherState.value = c.copyWith(held: true);
  }

  @override
  void rejectOther({bool busy = false}) {
    if (other.value?.phase == CallPhase.incoming) otherState.value = null;
  }

  @override
  void swap() {
    final c = call.value;
    final o = other.value;
    if (c == null || o == null || c.phase != CallPhase.active || o.phase != CallPhase.active) return;
    // Порядок записи — как в настоящем движке: сначала [call], потом [other].
    callState.value = o.copyWith(held: false, route: c.route);
    otherState.value = c.copyWith(held: true);
  }

  @override
  void consult(String number, {String? name}) {
    final c = call.value;
    if (number.isEmpty || c == null || c.phase != CallPhase.active || other.value != null) return;
    // Как в настоящем движке: сначала удерживаем текущий, потом звоним. Сначала [other], потом [call]:
    // так первый звонок ни на миг не пропадает из обоих полей (см. CallEngine.other).
    otherState.value = c.copyWith(held: true);
    final id = nextCallId();
    callState.value = CallInfo(
      phase: CallPhase.outgoing,
      number: number,
      name: name,
      incoming: false,
      secure: true,
      route: c.route,
      id: id,
    );
    // Отвечает через ту же паузу, что и при обычном наборе.
    _answerTimer?.cancel();
    _answerTimer = Timer(answerAfter, () {
      final now = call.value;
      if (now?.id == id && now?.phase == CallPhase.outgoing) {
        callState.value = now!.copyWith(phase: CallPhase.active, since: clock.now());
      }
    });
  }

  @override
  void connectCalls() {
    final c = call.value;
    final o = other.value;
    if (c == null || o == null || c.phase != CallPhase.active || o.phase != CallPhase.active) return;
    // Оба звонка уходят с этого телефона: собеседники теперь говорят друг с другом.
    otherState.value = null;
    callState.value = null;
  }

  @override
  void conference(String room, {String? name}) {
    final c = call.value;
    final o = other.value;
    if (c == null || o == null || c.phase != CallPhase.active || o.phase != CallPhase.active) return;
    // Оба собеседника ушли в комнату, а на телефоне — один новый разговор с ней.
    otherState.value = null;
    callState.value = CallInfo(
      id: nextCallId(),
      phase: CallPhase.active,
      number: room,
      name: name,
      incoming: false,
      secure: true,
      since: clock.now(),
    );
  }

  /// Как в настоящем движке: «занято» получает только входящий, на который ещё не ответили.
  @override
  void reject() {
    if (call.value?.phase == CallPhase.incoming) hangUp();
  }

  @override
  void transfer(String target) => hangUp();

  @override
  void setMuted(bool muted) => callState.value = call.value?.copyWith(muted: muted);

  /// Как в настоящем движке: удержать можно только соединённый разговор.
  @override
  void setHeld(bool held) {
    final c = call.value;
    if (c != null && c.phase == CallPhase.active) callState.value = c.copyWith(held: held);
  }

  @override
  void setCamera(bool on) {
    final c = call.value;
    if (c != null && c.video) callState.value = c.copyWith(camera: on);
  }

  /// Вместо видео имитация показывает цветную заливку: собеседник — тёмную, своя камера — светлее.
  @override
  Widget buildVideo({required bool local}) => ColoredBox(
    key: Key(local ? 'video.local' : 'video.remote'),
    color: local ? const Color(0xFF5B6B7A) : const Color(0xFF1F2A33),
    child: const SizedBox.expand(),
  );

  @override
  void setSpeaker(bool on) => callState.value = call.value?.copyWith(speaker: on);

  @override
  void setRoute(AudioRoute route) => callState.value = call.value?.copyWith(route: route.kind);

  /// Донабор в имитации никуда не уходит: собеседника, который его услышит, нет.
  @override
  void sendDtmf(String tone) {}

  @override
  void dispose() {
    _answerTimer?.cancel();
    super.dispose();
  }
}

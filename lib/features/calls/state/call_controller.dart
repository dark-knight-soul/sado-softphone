import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/l10n/current_strings.dart';
import '../../../core/models/history_entry.dart';
import '../../../session/engine_provider.dart';
import '../../../sip/call_engine.dart';
import '../../../sip/models/audio_route.dart';
import '../../../sip/models/call_info.dart';
import '../../contacts/state/contact_names.dart';
import '../../history/state/history_controller.dart';
import 'declined_calls_controller.dart';
import 'pbx_features_controller.dart';
import 'shown_calls_controller.dart';

/// Текущий звонок (null — звонка нет). Если звонков два, это тот, с которым идёт разговор;
/// второй (ожидающий ответа или на удержании) — в `otherCallProvider`.
///
/// Экраны работают только с этим классом: он показывает текущий звонок и передаёт движку ([CallEngine]:
/// настоящий SIP или имитация — экранам всё равно) команды человека.
///
/// Какие звонки человек видит (в том числе правило «Не беспокоить»), решает [ShownCallsController];
/// здесь — первый из них. Историю и уведомления о пропущенных ведёт call_log_bridge.dart; оба звонка разом,
/// без «дыр» в момент, когда они меняются местами, отдаёт live_calls_controller.dart.
class CallController extends Notifier<CallInfo?> {
  CallEngine? _engine;
  String? _lastDialed;

  @override
  CallInfo? build() {
    final engine = ref.watch(engineProvider);
    _engine = engine;
    // Объект контроллера переживает пересборку (так устроен Riverpod 3), а с ним и его поля. Другой движок —
    // значит, вышли или вошли под другой учётной записью: номер, набранный прежним человеком, новому не подставляем.
    _lastDialed = null;
    // Разрешено ли видео, движку сообщает отдельная связка (video_permission_bridge.dart): здесь звонки
    // от возможностей АТС не зависят.
    // Подпиской, а не ref.watch: так новое значение приходит сразу, в том же шаге, что и остальным.
    // На этот провайдер смотрят связки, которые работают и без окна (уведомления о звонке), —
    // откладывать его обновление до следующего кадра нельзя.
    ref.listen(shownCallsProvider.select((calls) => calls.current), (_, next) => state = next);
    return ref.read(shownCallsProvider).current;
  }

  void dial(String number, {String? name, bool video = false}) {
    if (number.isEmpty) return;
    _lastDialed = number;
    _engine?.dial(number, video: video, name: name ?? ref.read(contactNamesProvider).nameOf(number, dialed: true));
  }

  /// Последний набранный номер — для повтора кнопкой вызова при пустом поле.
  String? get lastDialed {
    if (_lastDialed != null) return _lastDialed;
    for (final e in ref.read(historyProvider)) {
      if (e.kind == CallKind.outgoing && e.number.isNotEmpty) return e.number;
    }
    return null;
  }

  /// Перевести собеседника на другой номер.
  void transfer(String target) => _engine?.transfer(target);

  /// Показывает пробный входящий звонок, чтобы посмотреть экран (работает только в демонстрации).
  void simulateIncoming({required String number, String? name}) {
    _engine?.simulateIncoming(number: number, name: name);
  }

  void accept() => _engine?.accept();

  /// Ответить, не показывая себя: видеозвонок принимается с выключенной камерой, включить её можно на экране.
  /// Так отвечает кнопка гарнитуры, машина или часы — человек при этом телефона может и не видеть.
  void acceptUnseen() {
    if (state?.video ?? false) _engine?.setCamera(false);
    _engine?.accept();
  }

  /// Завершить текущий звонок. Входящий, на который не ответили, этим отклоняется: в истории он пропущенный,
  /// но без уведомления — человек отклонил его сам ([declinedCallsProvider]).
  void hangUp() {
    final c = state;
    if (c != null && c.phase == CallPhase.incoming) ref.read(declinedCallsProvider.notifier).add(c.id);
    _engine?.hangUp();
  }

  /// Ответить на второй звонок: текущий разговор уходит на удержание.
  void acceptOther() => _engine?.acceptOther();

  /// Отклонить второй звонок. Как и обычный отклонённый входящий, в истории он пропущенный, но без уведомления.
  void rejectOther() {
    final o = ref.read(shownCallsProvider).other;
    if (o == null || o.phase != CallPhase.incoming) return;
    ref.read(declinedCallsProvider.notifier).add(o.id);
    _engine?.rejectOther();
  }

  /// Поменять местами текущий разговор и разговор на удержании.
  void swap() => _engine?.swap();

  /// «Сначала поговорить»: текущий разговор — на удержание, звоним на [number]. Потом [connectCalls] соединит их.
  void consult(String number) {
    if (number.isEmpty) return;
    _engine?.consult(number, name: ref.read(contactNamesProvider).nameOf(number, dialed: true));
  }

  /// Соединить текущего собеседника с удержанным; оба звонка уходят с телефона.
  void connectCalls() => _engine?.connectCalls();

  /// «Объединить»: оба разговора уходят во временную комнату конференции на АТС, и этот телефон входит
  /// туда же. Работает, только если АТС сообщила, что умеет это ([pbxFeaturesProvider]).
  void conference() {
    final features = ref.read(pbxFeaturesProvider);
    if (!features.canConference) return;
    final s = currentStrings(ref);
    _engine?.conference(features.newConferenceRoom(), name: s.conference);
  }

  void toggleMute() => _engine?.setMuted(!(state?.muted ?? false));

  void toggleSpeaker() => _engine?.setSpeaker(!(state?.speaker ?? false));

  void selectRoute(AudioRoute route) => _engine?.setRoute(route);

  void toggleCamera() => _engine?.setCamera(!(state?.camera ?? false));

  void switchCamera() => _engine?.switchCamera();

  void toggleHold() => _engine?.setHeld(!(state?.held ?? false));

  void sendDtmf(String tone) => _engine?.sendDtmf(tone);
}

final callProvider = NotifierProvider<CallController, CallInfo?>(CallController.new);

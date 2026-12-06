import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../core/models/account.dart';
import '../core/models/contact.dart';
import '../core/models/push_info.dart';
import 'audio_router.dart';
import 'models/audio_route.dart';
import 'models/call_failure.dart';
import 'models/call_info.dart';
import 'models/link_status.dart';

/// Движок звонков. Экраны и состояние приложения знают только этот класс;
/// что внутри — имитация или настоящий SIP — им всё равно.
abstract class CallEngine {
  /// Связь с АТС.
  ValueListenable<LinkStatus> get link => linkState;

  /// Сюда пишет сам движок; все остальные [link] только читают.
  @protected
  @visibleForTesting
  final ValueNotifier<LinkStatus> linkState = ValueNotifier(LinkStatus.offline);

  /// Текущий звонок — тот, с которым сейчас разговариваем и к которому относятся все кнопки экрана; null — звонка нет.
  ValueListenable<CallInfo?> get call => callState;

  /// Сюда пишет сам движок; все остальные [call] только читают.
  @protected
  @visibleForTesting
  final ValueNotifier<CallInfo?> callState = ValueNotifier(null);

  /// Второй звонок рядом с текущим; null — его нет. Фаза [CallPhase.incoming] — звонит, пока идёт разговор
  /// («ожидает ответа»), [CallPhase.active] с `held: true` — разговор на удержании.
  ///
  /// Оба поля ([call] и [other]) движок меняет по очереди, двумя записями подряд, без пауз между ними.
  /// Где это возможно, живой звонок при этом всё время виден хотя бы в одном поле: когда текущий звонок
  /// кончается, а второй занимает его место, движок сначала пишет второй в [call] и только потом очищает [other];
  /// при [consult] — сначала [other], потом [call].
  ///
  /// Когда звонки меняются местами ([swap], [acceptOther]), так не получается: между двумя записями тот, что был
  /// текущим, на миг не числится ни в одном поле (а второй — в обоих). Поэтому тот, кто по этим полям решает
  /// «звонок закончился» (журнал, запись разговора), должен смотреть на них, когда обе записи уже прошли —
  /// например, в следующей микрозадаче, — и узнавать звонок по [CallInfo.id]. Иначе он посчитает живой звонок
  /// законченным.
  ValueListenable<CallInfo?> get other => otherState;

  /// Сюда пишет сам движок; все остальные [other] только читают.
  @protected
  @visibleForTesting
  final ValueNotifier<CallInfo?> otherState = ValueNotifier(null);

  int _lastCallId = 0;

  /// Новый номер звонка для [CallInfo.id] — свой у каждого звонка, пока живёт движок.
  @protected
  int nextCallId() => ++_lastCallId;

  /// Устройства вывода звука, доступные сейчас (пусто, пока звонка нет или платформа их не назвала).
  ValueListenable<List<AudioRoute>> get routes => routesState;

  /// Сюда пишет сам движок; все остальные [routes] только читают.
  @protected
  @visibleForTesting
  final ValueNotifier<List<AudioRoute>> routesState = ValueNotifier(const []);

  AudioRouter? _audioRouter;

  /// Кто-то снаружи (система звонков телефона), кто сам ведёт устройства звука; null — их ведёт движок.
  AudioRouter? get audioRouter => _audioRouter;

  set audioRouter(AudioRouter? router) {
    if (identical(router, _audioRouter)) return;
    _audioRouter?.removeListener(onAudioRouterChanged);
    _audioRouter = router;
    router?.addListener(onAudioRouterChanged);
    onAudioRouterChanged();
  }

  /// У [audioRouter] изменился список устройств или выбранное устройство (или сменился он сам).
  @protected
  void onAudioRouterChanged() {}

  /// Статусы номеров, за которыми просили следить ([watchPresence]): свободен, говорит или не в сети.
  /// Номера, про которые АТС ничего не сообщила, в словаре отсутствуют.
  ValueListenable<Map<String, Presence>> get presence => presenceState;

  /// Сюда пишет сам движок; все остальные [presence] только читают.
  @protected
  @visibleForTesting
  final ValueNotifier<Map<String, Presence>> presenceState = ValueNotifier(const {});

  final StreamController<CallFailureEvent> _failures = StreamController.broadcast();

  /// Сбои звонков («занято», «нет доступа к микрофону» и т. п.).
  Stream<CallFailureEvent> get failures => _failures.stream;

  @protected
  void reportFailure(CallFailure kind) {
    if (!_failures.isClosed) _failures.add(CallFailureEvent(kind));
  }

  /// Подключается к АТС и возвращает первый определённый итог: «на связи» или причину отказа.
  ///
  /// [keepTrying] — не сдаваться, если сервер недоступен (так подключаемся при запуске приложения
  /// с уже сохранённой учётной записью). При входе с экрана входа — false: нужен быстрый ответ.
  ///
  /// [push] — как АТС может разбудить этот телефон (режим «будить по звонку»). Сведения уходят на АТС
  /// вместе с регистрацией, стандартным способом (RFC 8599).
  Future<LinkStatus> connect(Account account, String password, {bool keepTrying = false, PushInfo? push});

  /// Уйти со связи, не выходя из учётной записи (режим «будить по звонку»): снять регистрацию, чтобы АТС
  /// знала, что телефон нужно будить, и закрыть соединение. Вернуться на связь — снова [connect].
  /// Во время звонка ничего не делает.
  Future<void> sleep() async {}

  /// [video] — видеозвонок: предлагаем собеседнику звук и видео. Если видео не примут, разговор идёт
  /// со звуком, а [CallInfo.video] после ответа становится false.
  void dial(String number, {String? name, bool video = false});

  void accept();

  /// Положить трубку на текущем звонке (или отклонить неотвеченный входящий). Настоящий движок 0,7 с после того,
  /// как на место ушедшего звонка встал второй, «Завершить» пропускает: двойной клик не кладёт и второй звонок.
  void hangUp();

  /// Отклонить входящий так, чтобы звонящий услышал «занято» (режим «Не беспокоить»).
  void reject();

  /// Перевести собеседника на другой номер; наш звонок после этого завершается. Без связи с АТС перевод
  /// (и [connectCalls], [conference]) не начинается, а в [failures] приходит [CallFailure.offline].
  void transfer(String target);

  void setMuted(bool muted);

  /// Удержать текущий разговор или вернуть его. С удержания текущего начинают и [acceptOther], [swap], [consult]:
  /// если удержать сейчас нельзя (идёт другой обмен с АТС или связь с сервером восстанавливается), движок несколько
  /// секунд пробует снова, пока звонки те же; так и не вышло — команда не выполняется, а в [failures] приходит
  /// [CallFailure.other] ([CallFailure.offline], если связи так и нет). Снятие с удержания — так же, в том числе
  /// когда удержанный сам возвращается на место ушедшего звонка.
  void setHeld(bool held);

  void setSpeaker(bool on);

  /// Выбрать, куда выводить звук (из [routes]).
  void setRoute(AudioRoute route);

  /// Разрешила ли АТС этому номеру видео. Пока нет, входящий звонок с видео принимается как обычный:
  /// приложение работает с любыми АТС, и камеру без спроса включать нельзя.
  bool videoAllowed = false;

  /// Включить или выключить свою камеру в видеозвонке. Собеседник при выключенной видит чёрный экран.
  void setCamera(bool on) {}

  /// Переключить камеру: передняя или задняя.
  void switchCamera() {}

  /// Картинка видеозвонка: [local] — своя камера, иначе собеседник. Пока картинки нет — пустое место.
  Widget buildVideo({required bool local}) => const SizedBox.expand();

  /// Меняется, когда у видеозвонка появляется или пропадает картинка: по этому знаку экран
  /// перестраивает [buildVideo].
  ValueListenable<int> get videoRevision => videoRevisionState;

  /// Сюда пишет сам движок; все остальные [videoRevision] только читают.
  @protected
  @visibleForTesting
  final ValueNotifier<int> videoRevisionState = ValueNotifier(0);

  /// Показать пробный входящий звонок, чтобы посмотреть экран. Умеет только имитация ([DemoEngine]);
  /// настоящий движок входящие получает от АТС и эту просьбу пропускает.
  void simulateIncoming({required String number, String? name}) {}

  /// Донабор цифр во время разговора (например, в голосовом меню). В удержанный разговор не уходит.
  void sendDtmf(String tone);

  /// Ответить на второй звонок: текущий разговор уходит на удержание, второй становится текущим.
  void acceptOther();

  /// Отклонить второй звонок, пока он ждёт ответа; текущий разговор не трогаем.
  /// [busy] — звонящий слышит «занято», как при [reject] («Не беспокоить»); иначе — «отклонено», как при «Отклонить».
  void rejectOther({bool busy = false});

  /// Поменять местами текущий разговор и разговор на удержании.
  void swap();

  /// «Сначала поговорить» перед переводом: текущий разговор уходит на удержание, и начинается второй, исходящий
  /// вызов на [number] — он становится текущим. Работает, только пока идёт ровно один соединённый звонок;
  /// это единственный способ набрать второй звонок (обычный [dial] во время звонка ничего не делает).
  /// Если второй вызов не состоялся или его завершили, удержанный звонок возвращается сам (как при двух звонках).
  void consult(String number, {String? name});

  /// Соединить двух собеседников друг с другом (перевод с консультацией) и убрать оба звонка с этого телефона.
  /// Нужны два соединённых звонка: текущий и удержанный. Если АТС отказала, оба звонка остаются как были,
  /// а в [failures] приходит [CallFailure.transfer].
  ///
  /// «Завершить» ([hangUp]), пока АТС соединяет, кладёт трубку на текущем звонке; удержанный занимает его место
  /// и остаётся на удержании до итога АТС: соединила — убирается и он, отказала — снимается с удержания,
  /// а в [failures] приходит [CallFailure.transfer]. Положили трубку и на нём — звонков нет, сбоем это не считается.
  void connectCalls();

  /// Объединить оба разговора в конференцию: обоих собеседников АТС переводит во временную комнату
  /// с номером [room], после чего этот телефон звонит туда сам ([name] — подпись этого звонка).
  /// Нужны два соединённых звонка, как для [connectCalls]. Если АТС не перевела первого собеседника,
  /// оба звонка остаются как были, а в [failures] приходит [CallFailure.transfer].
  ///
  /// «Завершить» ([hangUp]) посреди объединения кладёт трубку на текущем звонке и отменяет вход в комнату:
  /// второго собеседника туда не переводят, этот телефон туда не звонит (кого АТС уже перевела, остаётся в комнате
  /// без нас), и сбоем это не считается. Если первого АТС перевести не смогла, удержанный возвращается в разговор,
  /// а в [failures] приходит [CallFailure.transfer] — если только трубку не положили и на нём. Если же трубку
  /// положил собеседник, объединение идёт дальше и телефон входит в комнату.
  void conference(String room, {String? name});

  /// Следить за статусами этих номеров (список заменяет прежний). Итог приходит в [presence].
  /// Движок, который статусов не знает, ничего не делает.
  void watchPresence(Set<String> numbers) {}

  @mustCallSuper
  void dispose() {
    _audioRouter?.removeListener(onAudioRouterChanged);
    _audioRouter = null;
    unawaited(_failures.close());
    presenceState.dispose();
    linkState.dispose();
    callState.dispose();
    otherState.dispose();
    routesState.dispose();
    videoRevisionState.dispose();
  }
}

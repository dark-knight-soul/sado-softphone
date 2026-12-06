import 'package:sado/core/models/account.dart';
import 'package:sado/core/models/push_info.dart';
import 'package:sado/sip/demo_engine.dart';
import 'package:sado/sip/models/audio_route.dart';
import 'package:sado/sip/models/call_failure.dart';
import 'package:sado/sip/models/call_info.dart';
import 'package:sado/sip/models/link_status.dart';

/// Имитация с «глазами» и «руками» для тестов: ведёт звонки так же, как [DemoEngine], запоминает, о чём её просили,
/// и умеет то, чего в демонстрации нет: лишние устройства звука, входящий с видео, «АТС отказала», «второй
/// собеседник положил трубку», «вызов не удался на той стороне». Всё это нужно только тестам, поэтому живёт здесь,
/// а не в приложении.
class SpyEngine extends DemoEngine {
  /// [extraRoutes] — устройства звука сверх трубки и динамика (гарнитура и т. п.): чтобы проверить выбор.
  SpyEngine({super.answerAfter, List<AudioRoute> extraRoutes = const []}) {
    routesState.value = [...routes.value, ...extraRoutes];
  }

  /// С какими сведениями о push подключались (по одному на каждое подключение).
  final connectedWith = <PushInfo?>[];

  /// Сколько раз «засыпали» (ушли со связи в режиме «будить по звонку»).
  int sleeps = 0;

  /// Сколько входящих имитация отклонила «занято» (третий звонок, второй во время вызова).
  int busyRejected = 0;

  /// «АТС отказывается соединять»: [connectCalls] и [conference] не соединяют, а сообщают о сбое.
  bool failConnect = false;

  /// За какими номерами просили следить. Сами статусы тест пишет прямо в [presence].
  Set<String> watchedNumbers = const {};

  /// В какую комнату объединяли звонки последний раз.
  String? conferenceRoom;

  /// Сколько раз просили сменить камеру.
  int cameraSwitches = 0;

  /// Что набирали во время разговора (клавиши донабора и служебные коды).
  final sentTones = <String>[];

  @override
  Future<LinkStatus> connect(Account account, String password, {bool keepTrying = false, PushInfo? push}) {
    connectedWith.add(push);
    return super.connect(account, password, keepTrying: keepTrying, push: push);
  }

  @override
  Future<void> sleep() async {
    // Как и имитация, во время звонка со связи не уходим — и не считаем.
    if (call.value != null || other.value != null) return;
    sleeps++;
    await super.sleep();
  }

  /// Входящий звонок; [video] — с видео. Как в настоящем движке, видео у входящего — только если оно разрешено
  /// ([videoAllowed]) и это не второй звонок. Лишний входящий получает «занято» — его считает [busyRejected].
  @override
  void simulateIncoming({required String number, String? name, bool video = false}) {
    final info = CallInfo(
      phase: CallPhase.incoming,
      number: number,
      name: name,
      incoming: true,
      secure: true,
      video: video && videoAllowed && call.value == null,
      id: nextCallId(),
    );
    if (!ring(info)) busyRejected++;
  }

  /// Второй собеседник положил трубку: ожидающий не дождался ответа или удержанный завершил разговор.
  void otherHangsUp() => otherState.value = null;

  /// Текущий вызов не удался на той стороне (занято, отклонили, нет ответа). Как и в настоящем движке,
  /// удержанный звонок, если он есть, занимает место текущего и снимается с удержания.
  void currentFails(CallFailure kind) {
    if (call.value == null) return;
    hangUp();
    reportFailure(kind);
  }

  /// Оба звонка соединены — можно соединять их друг с другом или в конференцию.
  bool get _bothActive => call.value?.phase == CallPhase.active && other.value?.phase == CallPhase.active;

  @override
  void connectCalls() {
    if (_bothActive && failConnect) {
      reportFailure(CallFailure.transfer);
      return;
    }
    super.connectCalls();
  }

  @override
  void conference(String room, {String? name}) {
    if (_bothActive) {
      if (failConnect) {
        reportFailure(CallFailure.transfer);
        return;
      }
      conferenceRoom = room;
    }
    super.conference(room, name: name);
  }

  @override
  void watchPresence(Set<String> numbers) => watchedNumbers = numbers;

  @override
  void switchCamera() => cameraSwitches++;

  @override
  void sendDtmf(String tone) => sentTones.add(tone);
}

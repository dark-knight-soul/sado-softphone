import '../sip/models/audio_route.dart';
import 'phone_event.dart';

/// Чем закончился звонок — для системы звонков телефона.
enum SystemCallEnd {
  /// Положили трубку мы (или причина неизвестна).
  local,

  /// Положил трубку собеседник. Пока не отправляется: движок не сообщает, кто закончил разговор, —
  /// такой конец уходит как [local]. Значение остаётся в договоре: его понимает сторона Android (SystemCalls.kt).
  remote,

  /// Входящий отклонён.
  rejected,

  /// На входящий не ответили.
  missed,
}

/// Что система звонков телефона просит сделать со звонком.
enum SystemCallAction { answer, hangUp, hold, unhold }

/// Просьба системы: что сделать ([action]) со звонком [id] ([CallInfo.id]).
typedef SystemCallCommand = ({int id, SystemCallAction action});

/// Устройства звука звонка [id], как их назвала система, и то, которое выбрано сейчас.
typedef SystemCallRoutes = ({int id, List<AudioRoute> routes, AudioKind? current});

/// Система звонков самого телефона (пробный режим «Системные звонки»): если звонки приложения ведутся
/// и в ней, работают кнопка гарнитуры, машина и часы, а сотовый звонок не отбирает звук молча.
/// На Android — SystemCalls.kt.
abstract class PhoneCallSystem {
  /// Умеет ли телефон вести звонки приложения в своей системе звонков.
  Future<bool> systemCallsSupported();

  /// Появился звонок [id] ([CallInfo.id]) — сообщаем системе.
  Future<void> systemCallStart({required int id, required String number, String? name, required bool incoming});

  /// Звонок соединён ([held] = false) или поставлен на удержание.
  Future<void> systemCallState(int id, {required bool held});

  /// Звонок закончился.
  Future<void> systemCallEnd(int id, SystemCallEnd reason);

  /// Человек выбрал, куда выводить звук этого звонка.
  Future<void> systemCallRoute(int id, AudioKind kind);

  /// Система просит что-то сделать со звонком (нажата кнопка гарнитуры, пришёл сотовый звонок и т. п.).
  PhoneEventListenable<SystemCallCommand> get onSystemCall;

  /// Система назвала устройства звука для звонка и то, которое выбрано сейчас.
  PhoneEventListenable<SystemCallRoutes> get onSystemRoutes;

  /// Система больше не ведёт звонок с этим номером (он закончился или она его не приняла).
  PhoneEventListenable<int> get onSystemCallGone;
}

import 'dart:async';

import 'package:sado/core/models/account.dart';
import 'package:sado/core/models/push_info.dart';
import 'package:sado/features/contacts/state/directory_client.dart';
import 'package:sado/platform/noop_call_keeper.dart';
import 'package:sado/platform/phone_call_system.dart';
import 'package:sado/platform/phone_links.dart';
import 'package:sado/platform/phone_settings.dart';
import 'package:sado/session/password_store.dart';
import 'package:sado/sip/demo_engine.dart';
import 'package:sado/sip/models/audio_route.dart';
import 'package:sado/sip/models/link_status.dart';

// Подделки для тестов: вместо телефона, АТС и защищённого хранилища. Что они «ответят» приложению при запуске,
// тест задаёт их полями и передаёт готовую подделку в pumpApp (см. pump_app.dart): общих переменных нет,
// поэтому один тест не может испортить запуск другому.

/// Движок, который на подключение отвечает заданным итогом (например, «неверный пароль»).
class FixedLinkEngine extends DemoEngine {
  FixedLinkEngine(this.result);

  final LinkStatus result;

  @override
  Future<LinkStatus> connect(Account account, String password, {bool keepTrying = false, PushInfo? push}) async {
    linkState.value = result;
    return result;
  }
}

/// «Сторож звонка», который ничего не делает на телефоне, а записывает, что его просили.
/// Событие «от телефона» тест изображает сам: `keeper.onAccept.emit(null)`.
class RecordingKeeper extends NoopCallKeeper {
  final log = <String>[];

  /// Что отвечать на вопрос «снято ли ограничение батареи».
  bool unrestricted = false;

  /// Номер из ссылки tel:/sip:, «пришедшей» до запуска приложения.
  String? pendingDial;

  @override
  Future<String?> takePendingDial() async {
    final number = pendingDial;
    pendingDial = null;
    return number;
  }

  /// Нажато ли на уведомление о пропущенном до запуска приложения.
  bool pendingHistory = false;

  @override
  Future<bool> takePendingHistory() async {
    final asked = pendingHistory;
    pendingHistory = false;
    return asked;
  }

  /// Система звонков «телефона»: умеет ли он её и что ей сообщили.
  bool systemCalls = false;
  final system = <String>[];

  @override
  Future<bool> systemCallsSupported() async => systemCalls;

  @override
  Future<void> systemCallStart({required int id, required String number, String? name, required bool incoming}) async {
    system.add('start $id $number ${incoming ? 'incoming' : 'outgoing'}');
  }

  @override
  Future<void> systemCallState(int id, {required bool held}) async => system.add('${held ? 'held' : 'active'} $id');

  @override
  Future<void> systemCallEnd(int id, SystemCallEnd reason) async => system.add('end $id ${reason.name}');

  @override
  Future<void> systemCallRoute(int id, AudioKind kind) async => system.add('route $id ${kind.name}');

  /// Push на «телефоне»: сведения для АТС (null — push нет) и «приложение запущено push-уведомлением».
  PushInfo? push;
  bool wokenByPush = false;

  /// Сколько раз спрашивали адрес для push (телефон при этом регистрируется у Google) и сколько раз его отзывали.
  int pushQuestions = 0;
  int pushStops = 0;

  @override
  Future<bool> pushAvailable() async => push != null;

  @override
  Future<void> pushStop() async => pushStops++;

  @override
  Future<PushInfo?> pushInfo() async {
    pushQuestions++;
    return push;
  }

  @override
  Future<bool> takePushWake() async {
    final woken = wokenByPush;
    wokenByPush = false;
    return woken;
  }

  /// Что «ответит сканер» QR-кода; тест задаёт это перед нажатием кнопки.
  QrScan scanAnswer = const QrScan(QrScanStatus.unavailable);

  @override
  Future<QrScan> scanQr({required String hint, required String close}) async {
    log.add('scan: $hint | $close');
    return scanAnswer;
  }

  /// Согласится ли человек разблокировать «телефон».
  bool unlocks = true;

  @override
  Future<bool> unlock() async {
    log.add('unlock');
    return unlocks;
  }

  @override
  Future<void> hideFromCapture(bool on) async => log.add('capture hidden: $on');

  /// Просило ли приложение не принимать касания сквозь чужое окно.
  bool guarded = false;

  @override
  Future<void> guardTouches(bool on) async => guarded = on;

  /// Ссылка настройки, «пришедшая» до запуска приложения.
  String? pendingSetup;

  @override
  Future<String?> takePendingSetup() async {
    final link = pendingSetup;
    pendingSetup = null;
    return link;
  }

  @override
  Future<void> standby({required String title, required String text}) async => log.add('standby: $text');

  @override
  Future<void> ring({
    required String title,
    required String text,
    required String acceptLabel,
    required String declineLabel,
    bool silent = false,
  }) async => log.add('ring: $title | $text | $acceptLabel | $declineLabel${silent ? ' | без звука' : ''}');

  @override
  Future<void> show({required String title, required String text, required String hangUpLabel}) async =>
      log.add('show: $title | $text | $hangUpLabel');

  @override
  Future<void> hide() async => log.add('hide');

  @override
  Future<void> setProximity(bool on) async => log.add('proximity: $on');

  @override
  Future<void> setOverLockScreen(bool on) async => log.add('lock: $on');

  /// Мелодия и вибрация «на телефоне»; [pickedRingtone] — что «выберет» человек в системном окне.
  /// [ringtones] — можно ли на этом «телефоне» выбирать мелодию вообще (false — как не на Android).
  RingSettings ringState = const RingSettings();
  String? pickedRingtone = 'Звонок 1';
  bool ringtones = true;

  @override
  Future<RingSettings?> ringSettings() async => ringtones ? ringState : null;

  @override
  Future<RingSettings> pickRingtone() async {
    log.add('pickRingtone');
    return ringState = RingSettings(title: pickedRingtone, vibrate: ringState.vibrate);
  }

  @override
  Future<RingSettings> setRingVibration(bool on) async {
    log.add('setRingVibration: $on');
    return ringState = RingSettings(title: ringState.title, vibrate: on);
  }

  @override
  Future<bool> batteryUnrestricted() async => unrestricted;

  @override
  Future<void> askBatteryExemption() async => log.add('askBattery');

  @override
  bool get tellsMissed => true;

  @override
  Future<void> missed({required String title, required String text}) async => log.add('missed: $title | $text');

  @override
  Future<void> clearMissed() async => log.add('clearMissed');

  @override
  Future<void> openUrl(String url) async => log.add('openUrl: $url');
}

/// Справочник АТС в тестах: настоящих запросов нет, отвечает то, что задал тест.
class FakeDirectory implements DirectoryClient {
  /// [reply] — что ответит справочник (null — справочника на сервере нет); [offline] — сервер справочника
  /// при запуске недоступен: проба не даёт ответа.
  FakeDirectory({DirectoryReply? reply, bool offline = false})
    : isDirectory = offline ? null : reply != null,
      reply = reply ?? const DirectoryAbsent();

  /// Что отвечает проба без входа: true — «я справочник SADO», false — «нет», null — «сеть недоступна».
  bool? isDirectory;

  /// Что отвечает запрос с номером и паролем.
  DirectoryReply reply;

  int probes = 0;

  /// С чем приходили запросы: номер, пароль и метка версии.
  final fetches = <({String number, String password, String? etag})>[];

  @override
  Future<bool?> probe(Uri url) async {
    probes++;
    return isDirectory;
  }

  /// Пока задан — ответ на запрос «в пути»: он приходит, когда тест завершит этот шлюз. Ответ — тот, что был
  /// в [reply] в момент запроса, так тест изображает поздний ответ на старый запрос.
  Completer<void>? hold;

  @override
  Future<DirectoryReply> fetch(Uri url, {required String number, required String password, String? etag}) async {
    fetches.add((number: number, password: password, etag: etag));
    final answer = reply;
    final gate = hold;
    if (gate != null) await gate.future;
    return answer;
  }
}

/// Хранилище пароля в памяти — вместо защищённого хранилища телефона.
class MemoryPasswordStore implements PasswordStore {
  MemoryPasswordStore([this.value]);

  String? value;

  /// Сколько раз пароль стирали (выход из учётной записи).
  int clears = 0;

  /// Пока задан — стирание «идёт»: оно закончится (или сорвётся), когда тест завершит этот шлюз.
  Completer<void>? clearGate;

  @override
  Future<String?> read() async => value;

  @override
  Future<void> write(String password) async => value = password;

  @override
  Future<void> clear() async {
    clears++;
    final gate = clearGate;
    if (gate != null) await gate.future;
    value = null;
  }
}

import '../core/models/push_info.dart';
import '../sip/models/audio_route.dart';
import 'call_keeper.dart';
import 'phone_call_system.dart';
import 'phone_event.dart';
import 'phone_links.dart';
import 'phone_settings.dart';

/// Там, где связи с телефоном нет (браузер, компьютер), ничего не делает и на вопросы отвечает
/// «этого здесь нет». События объявлены, но никогда не приходят.
///
/// От него же удобно наследовать подделки в тестах: переопределяется только то, что тест проверяет.
/// События здесь — [PhoneEvent] целиком, с рассылкой: подделка в тесте сообщает о событии через `emit`.
/// Приложение видит их через договоры — там только подписка.
class NoopCallKeeper implements CallKeeper {
  @override
  final PhoneEvent<void> onHangUp = PhoneEvent();

  @override
  final PhoneEvent<void> onAccept = PhoneEvent();

  @override
  final PhoneEvent<void> onMissedSeen = PhoneEvent();

  @override
  final PhoneEvent<void> onCoveredTouch = PhoneEvent();

  @override
  final PhoneEvent<String> onDialRequest = PhoneEvent();

  @override
  final PhoneEvent<String> onSetupRequest = PhoneEvent();

  @override
  final PhoneEvent<void> onHistoryRequest = PhoneEvent();

  @override
  final PhoneEvent<void> onPushWake = PhoneEvent();

  @override
  final PhoneEvent<void> onPushTokenChanged = PhoneEvent();

  @override
  final PhoneEvent<SystemCallCommand> onSystemCall = PhoneEvent();

  @override
  final PhoneEvent<SystemCallRoutes> onSystemRoutes = PhoneEvent();

  @override
  final PhoneEvent<int> onSystemCallGone = PhoneEvent();

  // ---- Служба звонка и уведомления ----

  @override
  Future<void> standby({required String title, required String text}) async {}

  @override
  Future<void> ring({
    required String title,
    required String text,
    required String acceptLabel,
    required String declineLabel,
    bool silent = false,
  }) async {}

  @override
  Future<void> show({required String title, required String text, required String hangUpLabel}) async {}

  @override
  Future<void> hide() async {}

  @override
  bool get tellsMissed => false;

  @override
  Future<void> missed({required String title, required String text}) async {}

  @override
  Future<void> clearMissed() async {}

  @override
  Future<void> setProximity(bool on) async {}

  @override
  Future<void> setOverLockScreen(bool on) async {}

  // ---- Система звонков телефона ----

  @override
  Future<bool> systemCallsSupported() async => false;

  @override
  Future<void> systemCallStart({required int id, required String number, String? name, required bool incoming}) async {}

  @override
  Future<void> systemCallState(int id, {required bool held}) async {}

  @override
  Future<void> systemCallEnd(int id, SystemCallEnd reason) async {}

  @override
  Future<void> systemCallRoute(int id, AudioKind kind) async {}

  // ---- Push ----

  @override
  Future<bool> pushAvailable() async => false;

  @override
  Future<void> pushStop() async {}

  @override
  Future<PushInfo?> pushInfo() async => null;

  @override
  Future<bool> takePushWake() async => false;

  // ---- Ссылки, сканер QR-кода, браузер ----

  @override
  Future<String?> takePendingDial() async => null;

  @override
  Future<String?> takePendingSetup() async => null;

  @override
  Future<bool> takePendingHistory() async => false;

  @override
  Future<QrScan> scanQr({required String hint, required String close}) async => const QrScan(QrScanStatus.unavailable);

  @override
  Future<void> openUrl(String url) async {}

  // ---- Окно приложения ----

  @override
  Future<bool> unlock() async => true;

  @override
  Future<void> hideFromCapture(bool on) async {}

  @override
  Future<void> guardTouches(bool on) async {}

  // ---- Настройки телефона ----

  @override
  Future<bool> batteryUnrestricted() async => true;

  @override
  Future<void> askBatteryExemption() async {}

  @override
  Future<bool> hasAutostartSettings() async => false;

  @override
  Future<void> openAutostartSettings() async {}

  @override
  Future<bool> notificationsAllowed() async => true;

  @override
  Future<void> openNotificationSettings() async {}

  @override
  Future<bool> canFullScreenIntent() async => true;

  @override
  Future<void> openFullScreenSettings() async {}

  @override
  Future<RingSettings?> ringSettings() async => null;

  @override
  Future<RingSettings> pickRingtone() async => const RingSettings();

  @override
  Future<RingSettings> setRingVibration(bool on) async => const RingSettings();

  @override
  Future<String?> appIcon() async => null;

  @override
  Future<void> setAppIcon(String name) async {}
}

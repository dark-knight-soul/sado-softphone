import 'call_service.dart';
import 'phone_event.dart';

/// Фоновая служба звонка для демонстрации (учётная запись без АТС). Звонок — входящий, вызов, разговор —
/// телефон показывает как обычно, кнопки «Ответить» и «Завершить» в уведомлении работают. А о пропущенных
/// не уведомляет: звонки в демонстрации ненастоящие, и шторку они не трогают.
///
/// Подставляет её session/account_phone.dart — по учётной записи; связки звонков про демонстрацию не знают.
class DemoCallService implements CallService {
  DemoCallService(this._phone);

  final CallService _phone;

  @override
  PhoneEventListenable<void> get onHangUp => _phone.onHangUp;

  @override
  PhoneEventListenable<void> get onAccept => _phone.onAccept;

  @override
  PhoneEventListenable<void> get onMissedSeen => _phone.onMissedSeen;

  @override
  Future<void> standby({required String title, required String text}) => _phone.standby(title: title, text: text);

  @override
  Future<void> ring({
    required String title,
    required String text,
    required String acceptLabel,
    required String declineLabel,
    bool silent = false,
  }) => _phone.ring(title: title, text: text, acceptLabel: acceptLabel, declineLabel: declineLabel, silent: silent);

  @override
  Future<void> show({required String title, required String text, required String hangUpLabel}) =>
      _phone.show(title: title, text: text, hangUpLabel: hangUpLabel);

  @override
  Future<void> hide() => _phone.hide();

  @override
  bool get tellsMissed => false;

  /// Пропущенный в демонстрации — ненастоящий: уведомления нет.
  @override
  Future<void> missed({required String title, required String text}) async {}

  @override
  Future<void> clearMissed() => _phone.clearMissed();

  @override
  Future<void> setProximity(bool on) => _phone.setProximity(on);

  @override
  Future<void> setOverLockScreen(bool on) => _phone.setOverLockScreen(on);
}

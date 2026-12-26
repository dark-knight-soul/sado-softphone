import 'phone_event.dart';

/// Фоновая служба звонка и её уведомления: всё, что телефон показывает и делает сам, чтобы приложение
/// оставалось на связи в фоне, звонило при входящем и не обрывало разговор. На Android — CallService.kt.
abstract class CallService {
  /// Нажата «Завершить» или «Отклонить» в уведомлении.
  PhoneEventListenable<void> get onHangUp;

  /// Нажата «Ответить» в уведомлении о входящем.
  PhoneEventListenable<void> get onAccept;

  /// Человек увидел окно приложения (не под блокировкой). Видел ли он сами пропущенные, решает
  /// MissedCallsController: для этого должна быть открыта вкладка истории.
  PhoneEventListenable<void> get onMissedSeen;

  /// Режим ожидания: тихое постоянное уведомление, приложение остаётся на связи в фоне.
  Future<void> standby({required String title, required String text});

  /// Входящий звонок: уведомление на весь экран с мелодией. [silent] — то же, но без звука и вибрации
  /// (человек нажал «Без звука»).
  Future<void> ring({
    required String title,
    required String text,
    required String acceptLabel,
    required String declineLabel,
    bool silent = false,
  });

  /// Идёт вызов или разговор: уведомление с кнопкой «Завершить», микрофон не отключается в фоне.
  Future<void> show({required String title, required String text, required String hangUpLabel});

  /// Убирает уведомление и останавливает службу.
  Future<void> hide();

  /// Умеет ли служба сообщать о пропущенных. Нет — в демонстрации (звонки ненастоящие) и там, где телефона нет:
  /// тогда ни уведомления, ни отметки на вкладке истории.
  bool get tellsMissed;

  /// Уведомление о пропущенном звонке (одно на все; телефон не показывает его, пока человек видит окно).
  /// Убирает его только [clearMissed].
  Future<void> missed({required String title, required String text});

  /// Убирает уведомление о пропущенных.
  Future<void> clearMissed();

  /// Гасить ли экран, когда телефон поднесён к уху.
  Future<void> setProximity(bool on);

  /// Показывать ли окно приложения поверх экрана блокировки (на время звонка).
  Future<void> setOverLockScreen(bool on);
}

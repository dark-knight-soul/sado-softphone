/// Мелодия и вибрация входящих звонков, как их видит телефон.
class RingSettings {
  const RingSettings({this.title, this.vibrate = true});

  /// Из ответа телефона; если ответа нет (сбой, не Android) — значения по умолчанию.
  factory RingSettings.fromMap(Object? raw) {
    if (raw is! Map) return const RingSettings();
    final title = raw['title'];
    final vibrate = raw['vibrate'];
    return RingSettings(title: title is String ? title : null, vibrate: vibrate is bool ? vibrate : true);
  }

  /// Название выбранной мелодии; null — системная мелодия звонка («как в телефоне»).
  final String? title;

  /// Вибрировать ли при входящем.
  final bool vibrate;
}

/// То, что экран настроек спрашивает у телефона и меняет на нём: разрешения, без которых звонки в фоне
/// не работают, мелодия входящих и значок приложения.
abstract class PhoneSettings {
  // ---- Разрешения и ограничения телефона ----

  /// Снято ли с приложения ограничение батареи.
  Future<bool> batteryUnrestricted();

  /// Открывает системное окно, где это ограничение снимается.
  Future<void> askBatteryExemption();

  /// Есть ли у телефона свой запрет «Автозапуск» (Xiaomi, Redmi, POCO).
  Future<bool> hasAutostartSettings();

  /// Открывает экран, где этот запрет снимается.
  Future<void> openAutostartSettings();

  /// Разрешены ли приложению уведомления. Без них входящий не звонит и не показывается.
  Future<bool> notificationsAllowed();

  /// Открывает системный экран уведомлений приложения.
  Future<void> openNotificationSettings();

  /// Разрешено ли показывать экран звонка поверх экрана блокировки (с Android 14 — отдельное разрешение).
  Future<bool> canFullScreenIntent();

  /// Открывает системный экран с этим разрешением.
  Future<void> openFullScreenSettings();

  // ---- Мелодия и вибрация входящих ----

  /// Мелодия и вибрация входящих. Хранит их сам телефон: звонить должна фоновая служба, даже без окна.
  /// null — мелодию входящих здесь выбирать нельзя (не Android): экран настроек тогда этих строк не показывает.
  Future<RingSettings?> ringSettings();

  /// Открывает системный выбор мелодии; возвращает состояние после закрытия окна (прежнее, если передумали).
  Future<RingSettings> pickRingtone();

  /// Включает или выключает вибрацию при входящем; возвращает новое состояние.
  Future<RingSettings> setRingVibration(bool on);

  // ---- Значок приложения ----

  /// Какой значок сейчас стоит на рабочем столе; null — значок выбирать нельзя.
  Future<String?> appIcon();

  /// Меняет значок на рабочем столе.
  Future<void> setAppIcon(String name);
}

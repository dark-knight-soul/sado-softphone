import 'phone_event.dart';

/// Чем закончилось сканирование QR-кода.
enum QrScanStatus {
  /// Код прочитан, его текст — в [QrScan.text].
  ok,

  /// Человек закрыл сканер.
  cancelled,

  /// Камеры нет или к ней не дали доступ.
  denied,

  /// Сканера на этой платформе нет.
  unavailable,
}

class QrScan {
  const QrScan(this.status, [this.text]);

  /// Разбирает ответ телефона; непонятный ответ считаем «сканера нет».
  factory QrScan.fromMap(Object? raw) {
    if (raw is! Map) return const QrScan(QrScanStatus.unavailable);
    final text = raw['text'];
    return switch (raw['status']) {
      'ok' when text is String && text.isNotEmpty => QrScan(QrScanStatus.ok, text),
      'denied' => const QrScan(QrScanStatus.denied),
      'ok' || 'cancelled' => const QrScan(QrScanStatus.cancelled),
      _ => const QrScan(QrScanStatus.unavailable),
    };
  }

  final QrScanStatus status;
  final String? text;
}

/// Ссылки: те, которыми приложение открыли снаружи (номер для набора, настройка учётной записи, история),
/// сканер QR-кода, который такую ссылку читает, и открытие страницы в браузере телефона.
abstract class PhoneLinks {
  /// Открыта ссылка tel: или sip: — телефон просит подставить номер на экране набора (звонок не начинается).
  PhoneEventListenable<String> get onDialRequest;

  /// Номер из ссылки, пришедшей, пока приложение запускалось. Возвращает его один раз и забывает.
  Future<String?> takePendingDial();

  /// Открыта ссылка настройки sado://login?… — передаётся как есть, разбирает её parseSetupLink.
  PhoneEventListenable<String> get onSetupRequest;

  /// Ссылка настройки, пришедшая, пока приложение запускалось. Возвращает её один раз и забывает.
  Future<String?> takePendingSetup();

  /// Нажали на уведомление о пропущенном — телефон просит показать историю.
  PhoneEventListenable<void> get onHistoryRequest;

  /// Просили ли показать историю, пока приложение запускалось. Отвечает «да» один раз и забывает.
  Future<bool> takePendingHistory();

  /// Открывает сканер QR-кода (экран с камерой) и ждёт, пока код прочитан или экран закрыт.
  /// [hint] — подсказка на экране сканера, [close] — надпись кнопки закрытия.
  /// Там, где сканера нет (не Android), сразу отвечает [QrScanStatus.unavailable].
  Future<QrScan> scanQr({required String hint, required String close});

  /// Открывает страницу в браузере телефона (страница выпуска на GitHub).
  Future<void> openUrl(String url);
}

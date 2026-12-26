import '../core/models/push_info.dart';
import 'phone_event.dart';

/// Push-уведомления телефона для режима «будить по звонку»: как АТС может разбудить этот телефон
/// и не разбудила ли она его только что.
abstract class PhonePush {
  /// Есть ли на телефоне push. К Google при этом не обращаемся.
  Future<bool> pushAvailable();

  /// Режим выключили: телефон отзывает свой адрес у Google.
  Future<void> pushStop();

  /// Сведения для АТС о том, как будить этот телефон push-уведомлением; null — push здесь нет
  /// (сборка без сервисов Google, телефон без них или не Android). Телефон при этом регистрируется у Google,
  /// поэтому спрашиваем, только когда режим «будить по звонку» выбран.
  Future<PushInfo?> pushInfo();

  /// Не разбудил ли приложение только что push «проснись» (пока код Dart ещё не был запущен).
  /// Спрашивается один раз при запуске; повторный вопрос отвечает «нет».
  Future<bool> takePushWake();

  /// Пришёл push «проснись», когда код Dart уже работал.
  PhoneEventListenable<void> get onPushWake;

  /// Адрес телефона для push сменился — АТС нужно сообщить новый ([pushInfo]).
  PhoneEventListenable<void> get onPushTokenChanged;
}

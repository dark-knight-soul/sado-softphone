import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/models/account.dart';
import '../platform/call_service.dart';
import '../platform/call_service_provider.dart';
import '../platform/demo_call_service.dart';
import '../platform/noop_call_keeper.dart';
import '../platform/phone_call_system.dart';
import '../platform/phone_call_system_provider.dart';
import '../platform/phone_push.dart';
import '../platform/phone_push_provider.dart';
import 'password_store.dart';

// Телефон и хранилище пароля так, как их видит учётная запись.
//
// У настоящей учётной записи это сам телефон. Демонстрация (сервер `demo`) — учётная запись без АТС: вместо
// того, что у настоящей работает с АТС и телефоном, ей подставляются заменители. Выбирают их по учётной
// записи только здесь (движок-имитацию — фабрика движков, engine_factory_provider.dart); остальной код берёт
// то, что ему дали, и про демонстрацию не знает.
//
// Каждый провайдер отдаёт функцию «учётная запись → что ей нужно»: вход спрашивает её для учётной записи,
// которая ещё не объявлена, а тот, кто следит за вошедшим, — так:
// `ref.watch(sessionProvider.select(ref.watch(callServiceForProvider)))`. Заменитель для каждого вида
// учётной записи — один и тот же объект, поэтому такая подписка срабатывает, только когда вид сменился
// (вошли в демонстрацию или вышли из неё), а не при каждом входе и выходе.

bool _isDemo(Account? account) => account?.isDemo ?? false;

/// Где лежит пароль учётной записи. У демонстрации пароля нет: [DemoPasswordStore] — пустой, на телефон
/// ничего не пишет.
final passwordStoreForProvider = Provider<PasswordStore Function(Account)>((ref) {
  final phone = ref.watch(passwordStoreProvider);
  return (account) => _isDemo(account) ? const DemoPasswordStore() : phone;
});

/// Push для учётной записи (null — никто не вошёл: тогда это push самого телефона). У демонстрации push
/// нет: будить телефон некому, и режим «будить по звонку» для неё не действует.
final phonePushForProvider = Provider<PhonePush Function(Account?)>((ref) {
  final phone = ref.watch(phonePushProvider);
  final none = NoopCallKeeper();
  return (account) => _isDemo(account) ? none : phone;
});

/// Фоновая служба звонка для учётной записи. В демонстрации звонки ненастоящие: телефон показывает их
/// как обычно, но о пропущенных не уведомляет ([DemoCallService]).
final callServiceForProvider = Provider<CallService Function(Account?)>((ref) {
  final phone = ref.watch(callServiceProvider);
  final demo = DemoCallService(phone);
  return (account) => _isDemo(account) ? demo : phone;
});

/// Система звонков телефона для учётной записи. Демонстрационные звонки ненастоящие — системе телефона
/// о них не сообщаем: её место занимает «ничего нет» (как в браузере), режим «Системные звонки» не действует.
final phoneCallSystemForProvider = Provider<PhoneCallSystem Function(Account?)>((ref) {
  final phone = ref.watch(phoneCallSystemProvider);
  final none = NoopCallKeeper();
  return (account) => _isDemo(account) ? none : phone;
});

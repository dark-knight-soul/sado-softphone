import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/settings/settings_controller.dart';
import '../../../session/session_controller.dart';

/// Показ контактов телефона включён, а читать их телефон не даёт: человек отозвал доступ в настройках телефона.
/// Тогда экран контактов снова предлагает «Показать контакты телефона»; сама настройка остаётся включённой.
/// Узнаёт это `PhoneContactListController` при каждом чтении книги (и при возвращении в приложение).
class PhoneContactsDeniedController extends Notifier<bool> {
  @override
  bool build() {
    // Выключили показ или сменилась учётная запись — прежний ответ телефона уже ни о чём не говорит.
    ref.watch(settingsProvider.select((s) => s.phoneContacts));
    ref.watch(sessionProvider);
    return false;
  }

  /// Что ответил телефон при последнем чтении книги: [denied] — доступа нет.
  void report({required bool denied}) => state = denied;
}

final phoneContactsDeniedProvider = NotifierProvider<PhoneContactsDeniedController, bool>(
  PhoneContactsDeniedController.new,
);

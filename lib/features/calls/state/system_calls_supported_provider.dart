import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../session/account_phone.dart';
import '../../../session/session_controller.dart';

/// Умеет ли этот телефон вести звонки приложения в своей системе звонков. Без этого переключатель
/// «Системные звонки» в настройках не показываем.
///
/// Лежит отдельно от связки system_calls_bridge.dart: связку запускает только `app/bootstrap.dart`,
/// а этот вопрос задаёт экран настроек — подключать ради него фоновую работу экрану незачем.
///
/// Спрашиваем систему звонков того, кто вошёл: у демонстрации её нет (account_phone.dart).
final systemCallsSupportedProvider = FutureProvider<bool>(
  (ref) => ref.watch(sessionProvider.select(ref.watch(phoneCallSystemForProvider))).systemCallsSupported(),
);

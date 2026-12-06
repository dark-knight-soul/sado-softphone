import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/models/account.dart';
import '../sip/call_engine.dart';
import '../sip/demo_engine.dart';
// Настоящий движок подключается только там, где он собирается; в браузере — заглушка.
import '../sip/real_engine_web.dart' if (dart.library.io) '../sip/real_engine_io.dart';

/// Какой движок звонков нужен учётной записи: демонстрации — имитация, остальным — настоящий SIP
/// (в браузере — заглушка). В тестах подменяется на имитацию.
///
/// Фабрика только создаёт движок; создаёт через неё, подключает и закрывает его один владелец —
/// engine_owner.dart.
final engineFactoryProvider = Provider<CallEngine Function(Account)>(
  (ref) =>
      (account) => account.isDemo ? DemoEngine() : createRealEngine(),
);

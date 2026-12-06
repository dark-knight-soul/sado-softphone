import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'phone_call_system.dart';
import 'phone_providers.dart';

/// Система звонков телефона (режим «Системные звонки»). Нужна связке system_calls_bridge.dart и вопросу
/// «умеет ли телефон» для настроек; экранам закрыта (test/architecture_test.dart).
final phoneCallSystemProvider = Provider<PhoneCallSystem>((ref) => ref.watch(callKeeperProvider));

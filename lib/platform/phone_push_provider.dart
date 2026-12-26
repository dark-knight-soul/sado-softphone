import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'phone_providers.dart';
import 'phone_push.dart';

/// Push-уведомления (режим «будить по звонку»). Нужны слою session; экранам закрыты
/// (test/architecture_test.dart): есть ли push, экран узнаёт у `pushAvailableProvider`.
final phonePushProvider = Provider<PhonePush>((ref) => ref.watch(callKeeperProvider));

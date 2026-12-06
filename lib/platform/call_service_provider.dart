import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'call_service.dart';
import 'phone_providers.dart';

/// Фоновая служба звонка и уведомления. Нужна связкам звонков (уведомление о звонке, журнал пропущенных);
/// экранам закрыта (test/architecture_test.dart).
final callServiceProvider = Provider<CallService>((ref) => ref.watch(callKeeperProvider));

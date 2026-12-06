import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../sip/call_engine.dart';
import 'engine_owner.dart';
import 'session_controller.dart';

/// Движок звонков того, кто вошёл; null — никто не вошёл.
///
/// Создаёт, подключает и закрывает движок [EngineOwner] — он один ведёт его жизнь. Здесь только связь
/// «кто вошёл → чей движок»: учётная запись сменилась — спрашиваем владельца заново, и он сам закроет
/// прежний движок и даст новый.
final engineProvider = Provider<CallEngine?>((ref) {
  final account = ref.watch(sessionProvider);
  // Если сохранённого пароля не окажется, владелец движка попросит выйти из учётной записи.
  final session = ref.read(sessionProvider.notifier);
  return ref.watch(engineOwnerProvider).engineFor(account, onPasswordLost: session.signOut);
});

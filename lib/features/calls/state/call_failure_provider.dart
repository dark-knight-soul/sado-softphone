import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../session/engine_provider.dart';
import '../../../sip/models/call_failure.dart';

/// Сбои звонков («занято», «нет связи») — их показывает всплывающая строка.
final callFailureProvider = StreamProvider<CallFailureEvent>(
  (ref) => ref.watch(engineProvider)?.failures ?? const Stream.empty(),
);

import 'call_engine.dart';
import 'real/sip_engine.dart';

/// Настоящий движок звонков — для телефона и компьютера.
CallEngine createRealEngine() => SipEngine();

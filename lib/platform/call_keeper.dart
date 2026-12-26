import 'call_service.dart';
import 'phone_call_system.dart';
import 'phone_links.dart';
import 'phone_push.dart';
import 'phone_settings.dart';
import 'phone_window.dart';

/// «Сторож звонка» целиком: один объект, который выполняет все договоры связи с телефоном по каналу
/// `uz.sado.app/call` — на Android это одна фоновая служба и один канал, делить их незачем.
///
/// Коду приложения этот тип не нужен: каждый просит только свой узкий договор ([CallService],
/// [PhoneCallSystem], [PhonePush], [PhoneLinks], [PhoneSettings], [PhoneWindow]) у своего провайдера — каждый в своём файле
/// `…_provider.dart` рядом с договором. Целиком его подменяют только тесты.
abstract class CallKeeper implements CallService, PhoneCallSystem, PhonePush, PhoneLinks, PhoneSettings, PhoneWindow {}

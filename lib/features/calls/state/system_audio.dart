import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../platform/phone_call_system.dart';
import '../../../sip/audio_router.dart';
import '../../../sip/models/audio_route.dart';

/// Устройства звука, как их видит система звонков телефона. Пока система ведёт хотя бы один наш звонок
/// и назвала устройства, движок берёт список отсюда и сюда же передаёт выбор человека ([AudioRouter]).
///
/// Создаёт и закрывает его system_calls_bridge.dart: пока связка жива, он подписан на события телефона;
/// [dispose] снимает подписки.
class SystemAudio extends ChangeNotifier implements AudioRouter {
  SystemAudio(this._system) {
    _unsubscribe = [
      _system.onSystemRoutes.listen((r) => update(r.id, r.routes, r.current)),
      _system.onSystemCallGone.listen(forget),
    ];
  }

  final PhoneCallSystem _system;
  late final List<VoidCallback> _unsubscribe;

  // Что система сказала про каждый звонок; последний сказавший — в конце.
  final _byCall = <int, (List<AudioRoute>, AudioKind?)>{};

  @override
  List<AudioRoute>? get routes => _byCall.isEmpty ? null : _byCall.values.last.$1;

  @override
  AudioKind? get current => _byCall.isEmpty ? null : _byCall.values.last.$2;

  /// Система назвала устройства звонка [id] и выбранное сейчас.
  void update(int id, List<AudioRoute> routes, AudioKind? current) {
    // Пустой список — система ещё не разобралась; ждём настоящего.
    if (routes.isEmpty) return;
    _byCall.remove(id);
    _byCall[id] = (routes, current);
    notifyListeners();
  }

  /// Система больше не ведёт звонок [id].
  void forget(int id) {
    if (_byCall.remove(id) != null) notifyListeners();
  }

  @override
  void select(AudioKind kind) {
    if (_byCall.isEmpty) return;
    unawaited(_system.systemCallRoute(_byCall.keys.last, kind));
  }

  @override
  void dispose() {
    for (final unsubscribe in _unsubscribe) {
      unsubscribe();
    }
    super.dispose();
  }
}

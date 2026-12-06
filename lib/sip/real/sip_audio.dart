import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;

import '../../core/diagnostics/diagnostics_log.dart';
import '../audio_router.dart';
import '../call_engine.dart';
import '../models/audio_route.dart';
import '../models/call_info.dart';

/// Куда выводить звук разговора: трубка, динамик, гарнитура.
///
/// Ведёт список доступных устройств ([routes]) и выбранное устройство в состоянии звонка ([call]).
/// Если звук ведёт система звонков телефона ([router]), только повторяет её выбор.
///
/// Работает только на телефоне и компьютере: в браузерной сборке настоящего движка нет (см. real_engine_web.dart),
/// поэтому проверок «это браузер?» здесь нет.
class SipAudio {
  SipAudio({required this.call, required this.routes, required this.router});

  /// Текущий звонок (то же поле, что [CallEngine.call]): здесь хранится выбранное устройство.
  final ValueNotifier<CallInfo?> call;

  /// Доступные устройства (то же поле, что [CallEngine.routes]).
  final ValueNotifier<List<AudioRoute>> routes;

  /// Система звонков телефона, если звук ведёт она ([CallEngine.audioRouter]).
  final AudioRouter? Function() router;

  bool _prepared = false;
  bool _watching = false;

  /// Движок закрыт ([close]): поля звонка и списка устройств уже закрыты, писать в них нельзя.
  bool _closed = false;

  /// Звук сейчас ведёт система звонков телефона ([router]), а не мы.
  bool get bySystem => router()?.routes != null;

  /// Готовит звук к разговору. Без этого библиотека звука ведёт себя как проигрыватель музыки:
  /// включает громкую связь сама и регулирует «громкость музыки», а не громкость разговора.
  ///
  /// [route] — куда выводить звук с самого начала. Обычно разговор начинается «в ухо» (или в гарнитуру, если она
  /// подключена), а громкую связь включает человек; при входе в комнату конференции звук остаётся там, где был.
  Future<void> prepare([AudioKind route = AudioKind.earpiece]) async {
    if (_closed) return;
    try {
      if (!_prepared && defaultTargetPlatform == TargetPlatform.android) {
        _prepared = true;
        await rtc.Helper.setAndroidAudioConfiguration(rtc.AndroidAudioConfiguration.communication);
      }
    } catch (e, stack) {
      diagnosticsLog.error('SipAudio.prepare', e, stack: stack, text: 'звук не переведён в режим разговора');
      // Старое устройство без такой настройки — остаётся выбор динамика ниже.
    }
    if (route == AudioKind.earpiece) {
      await setSpeakerphone(false);
    } else {
      await select(route);
    }
    // Пока телефон настраивал звук, звонок мог закончиться (или движок закрыли): следить за гарнитурами
    // и спрашивать список устройств уже не для кого.
    if (_closed || call.value == null) return;
    _watch();
    await refresh();
  }

  /// Разговор соединился, звук пошёл — ещё раз говорим телефону, куда его выводить: к этому моменту его
  /// «звуковая часть» точно запущена и послушается. [route] — куда звук идёт сейчас; [second] — это второй
  /// звонок (первый на удержании), звук для него настроен ещё первым разговором.
  ///
  /// Если звук уже идёт в гарнитуру (у второго звонка — от первого разговора, у первого — её подключили до
  /// ответа), повторяем выбранное устройство. «Громкая связь вкл/выкл» годится только для трубки и динамика:
  /// из гарнитуры она увела бы звук в трубку.
  void connected(AudioKind route, {required bool second}) {
    final plain = route == AudioKind.earpiece || route == AudioKind.speaker;
    if (!bySystem) unawaited(second || !plain ? select(route) : setSpeakerphone(route == AudioKind.speaker));
    unawaited(refresh());
  }

  /// У системы звонков изменился список устройств или выбранное устройство (или сменилась она сама).
  void onRouterChanged() {
    if (_closed) return;
    final system = router();
    final c = call.value;
    if (c == null) return;
    final list = system?.routes;
    if (list == null) {
      // Система звуком не занимается (или перестала) — возвращаемся к своему списку устройств.
      unawaited(refresh());
      return;
    }
    routes.value = list;
    // Куда идёт звук, решает система (например, сама увела его в только что подключённую гарнитуру).
    final current = system!.current;
    if (current != null && current != c.route) call.value = c.copyWith(route: current);
  }

  /// Следим за подключением и отключением гарнитур, пока идёт звонок.
  void _watch() {
    if (_watching || _closed) return;
    try {
      rtc.navigator.mediaDevices.ondevicechange = (_) => unawaited(refresh());
      _watching = true;
    } catch (e, stack) {
      diagnosticsLog.error('SipAudio.watch', e, stack: stack, text: 'телефон не сообщает о смене устройств звука');
      // Платформа не сообщает о смене устройств — список обновится при следующем событии звонка.
    }
  }

  /// Звонок закончился: список устройств больше не нужен.
  void stopWatching() {
    if (_closed) return;
    routes.value = const [];
    _unwatch();
  }

  /// Движок закрывают: за устройствами больше не следим, а то, что ещё не успело завершиться
  /// (запрос списка устройств, переключение), ничего не должно менять.
  void close() {
    _closed = true;
    _unwatch();
  }

  void _unwatch() {
    if (!_watching) return;
    _watching = false;
    try {
      rtc.navigator.mediaDevices.ondevicechange = null;
    } catch (e, stack) {
      diagnosticsLog.error('SipAudio.unwatch', e, stack: stack, text: 'не отписались от смены устройств звука');
      // Уже отписаны вместе с платформой.
    }
  }

  AudioKind _bestKind(Set<AudioKind> kinds) => kinds.contains(AudioKind.bluetooth)
      ? AudioKind.bluetooth
      : kinds.contains(AudioKind.wired)
      ? AudioKind.wired
      : kinds.contains(AudioKind.earpiece)
      ? AudioKind.earpiece
      : AudioKind.speaker;

  /// Читает у телефона список устройств звука и, если выбранное пропало (или появилась гарнитура,
  /// пока звук шёл в трубку), переводит звук на подходящее.
  Future<void> refresh() async {
    if (_closed) return;
    if (bySystem) {
      onRouterChanged();
      return;
    }
    try {
      final devices = await rtc.Helper.audiooutputs;
      // Звонок успел закончиться (или движок закрыли), пока ждали ответ телефона.
      if (_closed || call.value == null) return;
      final found = <AudioRoute>[];
      for (final d in devices) {
        // Код устройства на Android — тип из AudioDeviceKind.java: bluetooth, wired-headset, speaker, earpiece.
        final kind = switch (d.deviceId) {
          'earpiece' => AudioKind.earpiece,
          'speaker' => AudioKind.speaker,
          'bluetooth' => AudioKind.bluetooth,
          'wired-headset' => AudioKind.wired,
          _ => null,
        };
        if (kind == null || found.any((r) => r.kind == kind)) continue;
        found.add(AudioRoute(kind, kind == AudioKind.bluetooth && d.label.isNotEmpty ? d.label : null));
      }
      if (found.isEmpty) return;
      found.sort((a, b) => a.kind.index.compareTo(b.kind.index));
      // Что было доступно до этого обновления — чтобы отличить «гарнитуру только что подключили»
      // от «гарнитура давно подключена, но человек сам выбрал трубку».
      final before = routes.value.map((r) => r.kind).toSet();
      routes.value = found;

      final current = call.value!.route;
      final kinds = found.map((r) => r.kind).toSet();
      final best = _bestKind(kinds);
      final headsetAppeared =
          current == AudioKind.earpiece &&
          (best == AudioKind.bluetooth || best == AudioKind.wired) &&
          !before.contains(best);
      // Выбранного устройства больше нет — или гарнитуру подключили, пока звук шёл в трубку: уходим в лучшее из доступных.
      if (!kinds.contains(current) || headsetAppeared) await select(best);
    } catch (e, stack) {
      diagnosticsLog.error('SipAudio.refresh', e, stack: stack, text: 'список устройств звука не получен');
      // Сбой в списке устройств не должен ломать разговор: останется переключатель «динамик».
    }
  }

  /// Переключает звук на устройство и запоминает выбор в состоянии звонка.
  Future<void> select(AudioKind kind) async {
    if (_closed || call.value == null) return;
    call.value = call.value!.copyWith(route: kind);
    final system = router();
    if (system != null && bySystem) {
      system.select(kind);
      return;
    }
    final id = switch (kind) {
      AudioKind.earpiece => 'earpiece',
      AudioKind.speaker => 'speaker',
      AudioKind.bluetooth => 'bluetooth',
      AudioKind.wired => 'wired-headset',
    };
    try {
      await rtc.Helper.selectAudioOutput(id);
    } catch (e, stack) {
      diagnosticsLog.error(
        'SipAudio.select',
        e,
        stack: stack,
        text: 'устройство звука не выбрано, пробуем громкую связь',
      );
      // Крайний случай для трубки и динамика: старый способ «громкая связь вкл/выкл».
      if (kind == AudioKind.speaker || kind == AudioKind.earpiece) await setSpeakerphone(kind == AudioKind.speaker);
    }
  }

  /// Старый способ «громкая связь вкл/выкл» — без списка устройств.
  Future<void> setSpeakerphone(bool on) async {
    if (bySystem) return; // звук ведёт система звонков телефона — см. [select]
    try {
      await rtc.Helper.setSpeakerphoneOn(on);
    } catch (e, stack) {
      diagnosticsLog.error('SipAudio.setSpeakerphone', e, stack: stack, text: 'громкая связь не переключилась');
      // На устройстве без громкой связи переключать нечего.
    }
  }

  /// Кнопка «Динамик» на экране звонка.
  void setSpeaker(bool on) {
    if (_closed || call.value == null) return;
    // Выключая громкую связь, возвращаем звук в гарнитуру, если она есть, иначе в трубку.
    final off = _bestKind(routes.value.map((r) => r.kind).toSet()..remove(AudioKind.speaker));
    if (bySystem) {
      unawaited(select(on ? AudioKind.speaker : off));
      return;
    }
    if (on || off == AudioKind.earpiece || off == AudioKind.speaker) {
      // Прежний путь без списка устройств: так работает и там, где телефон список не назвал.
      call.value = call.value!.copyWith(speaker: on);
      unawaited(setSpeakerphone(on));
    } else {
      unawaited(select(off));
    }
  }

  /// Выбор устройства из списка на экране звонка.
  void setRoute(AudioRoute route) {
    if (_closed || call.value == null) return;
    unawaited(select(route.kind));
  }
}

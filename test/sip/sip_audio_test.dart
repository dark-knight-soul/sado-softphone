// Куда идёт звук разговора (SipAudio): трубка, динамик, гарнитура. Телефон изображает подделка звуковой части
// (test/support/sip/fake_webrtc.dart), систему звонков телефона — поддельный AudioRouter.
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:sado/sip/audio_router.dart';
import 'package:sado/sip/models/audio_route.dart';
import 'package:sado/sip/models/call_info.dart';
import 'package:sado/sip/real/sip_audio.dart';

import '../support/sip/engine_rig.dart';
import '../support/sip/fake_webrtc.dart';

/// Поддельная «система звонков телефона», которая сама ведёт устройства звука.
class FakeRouter extends ChangeNotifier implements AudioRouter {
  @override
  List<AudioRoute>? routes = const [AudioRoute(AudioKind.earpiece), AudioRoute(AudioKind.speaker)];

  @override
  AudioKind? current;

  /// Что человек просил выбрать.
  final selected = <AudioKind>[];

  @override
  void select(AudioKind kind) => selected.add(kind);

  /// Система сообщает: список устройств или выбранное устройство изменились.
  void announce({List<AudioRoute>? routes, AudioKind? current}) {
    if (routes != null) this.routes = routes;
    if (current != null) this.current = current;
    notifyListeners();
  }
}

/// SipAudio отдельно от движка: звонок и список устройств — обычные поля.
class _Bench {
  _Bench() {
    platform.install();
    audio = SipAudio(call: call, routes: routes, router: () => router);
  }

  final platform = FakeWebRtcPlatform();
  final call = ValueNotifier<CallInfo?>(const CallInfo(phase: CallPhase.active, number: '1002', incoming: false));
  final routes = ValueNotifier<List<AudioRoute>>(const []);
  FakeRouter? router;
  late final SipAudio audio;

  AudioKind? get route => call.value?.route;
  List<AudioKind> get kinds => [for (final r in routes.value) r.kind];
}

void _audioTest(String name, Future<void> Function(WidgetTester tester, _Bench bench) body) {
  testWidgets(name, (tester) async {
    final bench = _Bench();
    try {
      await body(tester, bench);
    } finally {
      bench.audio.close();
      bench.platform.uninstall();
      await tester.pump();
    }
  });
}

void main() {
  group('звук ведёт движок', () {
    // Настройку «режим разговора» (setAndroidAudioConfiguration) здесь не увидеть: библиотека звука шлёт её
    // только на настоящем Android, а тесты идут на компьютере.
    _audioTest('подготовка к разговору: звук «в ухо», список устройств', (tester, bench) async {
      await bench.audio.prepare();
      // Порядок обращений не важен; важно, что лишних (например, выбора устройства) нет.
      expect(bench.platform.names, unorderedEquals(['enableSpeakerphone', 'getSources']));
      expect(bench.platform.speakerphone, [false], reason: 'громкую связь включает человек, а не библиотека');
      expect(bench.kinds, [AudioKind.earpiece, AudioKind.speaker]);
      expect(bench.route, AudioKind.earpiece);
      expect(bench.audio.bySystem, isFalse);
    });

    _audioTest('телефон без переключателя громкой связи — подготовка всё равно доходит до списка устройств', (
      tester,
      bench,
    ) async {
      bench.platform.failing.add('enableSpeakerphone');
      await bench.audio.prepare();
      expect(bench.kinds, [AudioKind.earpiece, AudioKind.speaker]);
    });

    _audioTest('список устройств: по порядку, без повторов и незнакомых, имя — только у Bluetooth', (
      tester,
      bench,
    ) async {
      bench.call.value = bench.call.value!.copyWith(route: AudioKind.speaker);
      bench.platform.outputs = {
        'wired-headset': 'Наушники',
        'bluetooth': 'JBL Tune',
        'speaker': 'Динамик',
        'hdmi': 'Телевизор',
        'earpiece': 'Трубка',
      };
      await bench.audio.refresh();
      expect(bench.routes.value, const [
        AudioRoute(AudioKind.earpiece),
        AudioRoute(AudioKind.speaker),
        AudioRoute(AudioKind.bluetooth, 'JBL Tune'),
        AudioRoute(AudioKind.wired),
      ]);
      expect(bench.route, AudioKind.speaker, reason: 'выбранное устройство на месте — ничего не переключаем');
      expect(bench.platform.selected, isEmpty);
    });

    _audioTest('гарнитуру подключили, пока звук шёл в трубку, — звук уходит в неё', (tester, bench) async {
      await bench.audio.prepare();
      bench.platform.outputs = {'earpiece': '', 'speaker': '', 'bluetooth': 'JBL'};
      await bench.audio.refresh();
      expect(bench.platform.selected, ['bluetooth']);
      expect(bench.route, AudioKind.bluetooth);
    });

    _audioTest('гарнитура давно подключена, а человек выбрал трубку, — не перечим', (tester, bench) async {
      bench.platform.outputs = {'earpiece': '', 'speaker': '', 'bluetooth': 'JBL'};
      await bench.audio.prepare();
      expect(bench.route, AudioKind.bluetooth);

      bench.audio.setRoute(const AudioRoute(AudioKind.earpiece));
      await tester.pump();
      await bench.audio.refresh();
      expect(bench.route, AudioKind.earpiece);
      expect(bench.platform.selected, [
        'bluetooth',
        'earpiece',
      ], reason: 'после выбора человека гарнитуру не выбираем снова');
    });

    _audioTest('звук шёл в динамик — подключённая гарнитура его не перехватывает', (tester, bench) async {
      await bench.audio.prepare();
      bench.audio.setSpeaker(true);
      await tester.pump();
      bench.platform.outputs = {'earpiece': '', 'speaker': '', 'wired-headset': ''};
      await bench.audio.refresh();
      expect(bench.route, AudioKind.speaker);
    });

    _audioTest('выбранное устройство пропало — звук уходит в лучшее из оставшихся', (tester, bench) async {
      bench.platform.outputs = {'earpiece': '', 'speaker': '', 'bluetooth': 'JBL', 'wired-headset': ''};
      await bench.audio.prepare();
      expect(bench.route, AudioKind.bluetooth);

      bench.platform.outputs = {'earpiece': '', 'speaker': '', 'wired-headset': ''};
      await bench.audio.refresh();
      expect(bench.route, AudioKind.wired);
      expect(bench.platform.selected.last, 'wired-headset');

      bench.platform.outputs = {'earpiece': '', 'speaker': ''};
      await bench.audio.refresh();
      expect(bench.route, AudioKind.earpiece);

      // Планшет без трубки: остаётся динамик.
      bench.platform.outputs = {'speaker': ''};
      await bench.audio.refresh();
      expect(bench.route, AudioKind.speaker);
    });

    _audioTest('телефон не назвал устройств или ответил ошибкой — список не трогаем, разговор не ломаем', (
      tester,
      bench,
    ) async {
      await bench.audio.prepare();
      bench.platform.outputs = {};
      await bench.audio.refresh();
      expect(bench.kinds, [AudioKind.earpiece, AudioKind.speaker]);

      bench.platform.failing.add('getSources');
      await bench.audio.refresh();
      expect(bench.kinds, [AudioKind.earpiece, AudioKind.speaker]);
      expect(bench.route, AudioKind.earpiece);
    });

    _audioTest('телефон сообщил о смене устройств — список обновляется сам', (tester, bench) async {
      await bench.audio.prepare();
      bench.platform.outputs = {'earpiece': '', 'speaker': '', 'wired-headset': ''};
      rtc.navigator.mediaDevices.ondevicechange?.call(null);
      await tester.pump();
      expect(bench.kinds, contains(AudioKind.wired));
      expect(bench.route, AudioKind.wired);

      // Звонок закончился — за устройствами больше не следим, список пуст.
      bench.audio.stopWatching();
      expect(bench.routes.value, isEmpty);
      expect(rtc.navigator.mediaDevices.ondevicechange, isNull);
    });

    _audioTest('выбор устройства из списка', (tester, bench) async {
      bench.platform.outputs = {'earpiece': '', 'speaker': '', 'bluetooth': 'JBL', 'wired-headset': ''};
      await bench.audio.prepare();
      for (final (kind, id) in [
        (AudioKind.speaker, 'speaker'),
        (AudioKind.wired, 'wired-headset'),
        (AudioKind.earpiece, 'earpiece'),
        (AudioKind.bluetooth, 'bluetooth'),
      ]) {
        bench.audio.setRoute(AudioRoute(kind));
        await tester.pump();
        expect(bench.route, kind);
        expect(bench.platform.selected.last, id);
      }
    });

    _audioTest('телефон не умеет выбирать устройство — для трубки и динамика остаётся старый способ', (
      tester,
      bench,
    ) async {
      bench.platform.failing.add('selectAudioOutput');
      await bench.audio.select(AudioKind.speaker);
      expect(bench.platform.speakerphone, [true]);
      await bench.audio.select(AudioKind.earpiece);
      expect(bench.platform.speakerphone, [true, false]);
      await bench.audio.select(AudioKind.bluetooth);
      expect(bench.platform.speakerphone, [true, false], reason: 'для гарнитуры старого способа нет');
      expect(bench.route, AudioKind.bluetooth);
    });

    _audioTest('кнопка «Динамик»: включить и вернуть в трубку', (tester, bench) async {
      await bench.audio.prepare();
      bench.audio.setSpeaker(true);
      await tester.pump();
      expect(bench.route, AudioKind.speaker);
      expect(bench.call.value?.speaker, isTrue);
      expect(bench.platform.speakerphone.last, isTrue);

      bench.audio.setSpeaker(false);
      await tester.pump();
      expect(bench.route, AudioKind.earpiece);
      expect(bench.platform.speakerphone.last, isFalse);
      expect(bench.platform.selected, isEmpty, reason: 'работает и там, где телефон список устройств не назвал');
    });

    _audioTest('кнопка «Динамик»: выключая, возвращаем звук в гарнитуру, если она есть', (tester, bench) async {
      bench.platform.outputs = {'earpiece': '', 'speaker': '', 'bluetooth': 'JBL'};
      await bench.audio.prepare();
      bench.audio.setSpeaker(true);
      await tester.pump();
      expect(bench.route, AudioKind.speaker);

      bench.audio.setSpeaker(false);
      await tester.pump();
      expect(bench.route, AudioKind.bluetooth);
      expect(bench.platform.selected.last, 'bluetooth');
    });

    _audioTest('без звонка кнопки звука ничего не делают', (tester, bench) async {
      bench.call.value = null;
      bench.audio.setSpeaker(true);
      bench.audio.setRoute(const AudioRoute(AudioKind.speaker));
      await bench.audio.select(AudioKind.speaker);
      await bench.audio.refresh();
      await tester.pump();
      expect(bench.platform.selected, isEmpty);
      expect(bench.platform.speakerphone, isEmpty);
      expect(bench.routes.value, isEmpty);
    });

    _audioTest('звонок закончился, пока телефон перечислял устройства, — ответ пропускаем', (tester, bench) async {
      final pending = bench.audio.refresh();
      bench.call.value = null;
      await pending;
      expect(bench.routes.value, isEmpty);
    });

    _audioTest('после закрытия движка запоздавший ответ телефона ничего не меняет', (tester, bench) async {
      final before = bench.call.value;
      bench.platform.outputs = {'earpiece': '', 'speaker': '', 'bluetooth': 'JBL'};
      final pending = bench.audio.refresh();
      bench.audio.close();
      await pending;
      bench.audio.setSpeaker(true);
      bench.audio.setRoute(const AudioRoute(AudioKind.speaker));
      await bench.audio.prepare();
      bench.audio.stopWatching();
      await tester.pump();
      expect(bench.routes.value, isEmpty);
      expect(bench.call.value, before);
    });
  });

  group('звук ведёт система звонков телефона', () {
    _audioTest('список устройств и выбранное устройство берём у системы', (tester, bench) async {
      final router = bench.router = FakeRouter()
        ..routes = const [
          AudioRoute(AudioKind.earpiece),
          AudioRoute(AudioKind.speaker),
          AudioRoute(AudioKind.bluetooth),
        ]
        ..current = AudioKind.bluetooth;
      expect(bench.audio.bySystem, isTrue);

      bench.audio.onRouterChanged();
      expect(bench.routes.value, router.routes);
      expect(bench.route, AudioKind.bluetooth, reason: 'куда идёт звук, решает система');

      // Система пока не сказала, куда идёт звук, — выбранное не трогаем.
      router.current = null;
      router.routes = const [AudioRoute(AudioKind.earpiece), AudioRoute(AudioKind.speaker)];
      bench.audio.onRouterChanged();
      expect(bench.kinds, [AudioKind.earpiece, AudioKind.speaker]);
      expect(bench.route, AudioKind.bluetooth);
    });

    _audioTest('выбор человека передаём системе, сами телефон не трогаем', (tester, bench) async {
      final router = bench.router = FakeRouter();
      await bench.audio.prepare();
      bench.audio.setRoute(const AudioRoute(AudioKind.speaker));
      await tester.pump();
      expect(router.selected, [AudioKind.speaker]);
      expect(bench.route, AudioKind.speaker);

      await bench.audio.setSpeakerphone(true);
      await bench.audio.refresh();
      expect(bench.platform.selected, isEmpty);
      expect(bench.platform.speakerphone, isEmpty);
      expect(bench.platform.names, isNot(contains('getSources')));
    });

    _audioTest('кнопка «Динамик» — тоже через систему; выключая, возвращаем звук в гарнитуру', (tester, bench) async {
      final router = bench.router = FakeRouter()
        ..routes = const [AudioRoute(AudioKind.earpiece), AudioRoute(AudioKind.speaker), AudioRoute(AudioKind.wired)];
      bench.audio.onRouterChanged();

      bench.audio.setSpeaker(true);
      bench.audio.setSpeaker(false);
      await tester.pump();
      expect(router.selected, [AudioKind.speaker, AudioKind.wired]);
      expect(bench.route, AudioKind.wired);
    });

    _audioTest('система перестала вести звук — возвращаемся к своему списку устройств', (tester, bench) async {
      final router = bench.router = FakeRouter()
        ..routes = const [AudioRoute(AudioKind.speaker)]
        ..current = AudioKind.speaker;
      bench.audio.onRouterChanged();
      expect(bench.kinds, [AudioKind.speaker]);

      router.routes = null;
      expect(bench.audio.bySystem, isFalse);
      bench.audio.onRouterChanged();
      await tester.pump();
      expect(bench.platform.names, contains('getSources'));
      expect(bench.kinds, [AudioKind.earpiece, AudioKind.speaker]);
    });

    _audioTest('без звонка сообщения системы пропускаем', (tester, bench) async {
      bench.router = FakeRouter()..current = AudioKind.speaker;
      bench.call.value = null;
      bench.audio.onRouterChanged();
      expect(bench.routes.value, isEmpty);
    });
  });

  group('движок и система звонков телефона', () {
    engineTest('систему подключили посреди разговора, потом отключили', (tester, rig) async {
      await rig.online();
      await rig.talkOut(tester);
      expect(rig.engine.routes.value, const [AudioRoute(AudioKind.earpiece), AudioRoute(AudioKind.speaker)]);

      final router = FakeRouter()
        ..routes = const [
          AudioRoute(AudioKind.earpiece),
          AudioRoute(AudioKind.speaker),
          AudioRoute(AudioKind.bluetooth),
        ]
        ..current = AudioKind.bluetooth;
      rig.engine.audioRouter = router;
      expect(rig.engine.routes.value, router.routes);
      expect(rig.call?.route, AudioKind.bluetooth);

      // Система сама увела звук (например, гарнитуру сняли).
      router.announce(current: AudioKind.earpiece);
      expect(rig.call?.route, AudioKind.earpiece);

      rig.platform.calls.clear();
      rig.engine.setSpeaker(true);
      rig.engine.setRoute(const AudioRoute(AudioKind.bluetooth));
      await tester.pump();
      expect(router.selected, [AudioKind.speaker, AudioKind.bluetooth]);
      expect(rig.platform.selected, isEmpty, reason: 'два хозяина звука мешали бы друг другу');
      expect(rig.platform.speakerphone, isEmpty);

      // Систему отключили — движок снова ведёт звук сам и больше её не слушает.
      rig.engine.audioRouter = null;
      await tester.pump();
      expect(rig.engine.routes.value, const [AudioRoute(AudioKind.earpiece), AudioRoute(AudioKind.speaker)]);
      // Гарнитуры в собственном списке движка нет — звук вернулся в трубку.
      expect(rig.call?.route, AudioKind.earpiece);
      router.announce(current: AudioKind.bluetooth);
      expect(rig.call?.route, AudioKind.earpiece);
      rig.engine.setRoute(const AudioRoute(AudioKind.speaker));
      await tester.pump();
      expect(rig.platform.selected, ['earpiece', 'speaker']);
      expect(router.selected, hasLength(2));
    });

    engineTest('второй разговор при системе звонков: звук остаётся там, где его выбрала система', (tester, rig) async {
      final router = FakeRouter()..current = AudioKind.speaker;
      rig.engine.audioRouter = router;
      await rig.online();
      await rig.talkOut(tester);
      router.announce(current: AudioKind.speaker);
      expect(rig.call?.route, AudioKind.speaker);
      rig.platform.calls.clear();

      final second = rig.helper.incoming('1005');
      rig.engine.acceptOther();
      rig.helper.confirm(second);
      await tester.pump();
      expect(rig.call?.route, AudioKind.speaker);
      expect(rig.platform.selected, isEmpty);
      expect(rig.platform.speakerphone, isEmpty);
      expect(router.selected, isEmpty, reason: 'система уже ведёт звук — повторять выбор незачем');
    });

    engineTest('объединение в конференцию при системе звонков: куда вести звук в комнате, решает система', (
      tester,
      rig,
    ) async {
      final router = FakeRouter();
      rig.engine.audioRouter = router;
      await rig.online();
      final legs = await rig.twoCalls(tester);
      router.announce(current: AudioKind.speaker);
      expect(rig.call?.route, AudioKind.speaker);

      rig.engine.conference('8100');
      legs.held.session.referAccepted();
      await tester.pump();
      legs.current.session.referAccepted();
      await tester.pump();
      expect(rig.call?.number, '8100');
      expect(router.selected, isEmpty, reason: 'новый звонок система устраивает сама — движок с ней не спорит');
      expect(rig.platform.selected, isEmpty);
    });

    engineTest('звонок кончился раньше, чем телефон настроил звук, — за гарнитурами следить не начинаем', (
      tester,
      rig,
    ) async {
      await rig.online();
      rig.engine.dial('1002');
      rig.engine.hangUp();
      await tester.pump();
      expect(rtc.navigator.mediaDevices.ondevicechange, isNull, reason: 'слежение осталось бы включённым без звонка');
      expect(rig.platform.names, isNot(contains('getSources')), reason: 'список устройств спрашивать не для кого');

      // Следующий звонок ведёт звук как обычно.
      await rig.talkOut(tester);
      expect(rtc.navigator.mediaDevices.ondevicechange, isNotNull);
      expect(rig.engine.routes.value, isNotEmpty);
    });

    for (final (name, device, kind) in [
      ('Bluetooth', 'bluetooth', AudioKind.bluetooth),
      ('проводная', 'wired-headset', AudioKind.wired),
    ]) {
      engineTest('ответили с гарнитурой ($name): звук остаётся в гарнитуре, а не уходит в трубку', (tester, rig) async {
        rig.platform.outputs = {'earpiece': 'Трубка', 'speaker': 'Динамик', device: 'Гарнитура'};
        await rig.online();
        final call = rig.helper.incoming('1001');
        rig.engine.accept();
        // Телефон назвал устройства — звук ушёл в гарнитуру ещё до того, как АТС подтвердила ответ.
        await tester.pump();
        expect(rig.call?.route, kind);
        rig.platform.calls.clear();

        rig.helper.confirm(call);
        await tester.pump();
        expect(rig.platform.speakerphone, isEmpty, reason: '«громкая связь выкл» увела бы звук из гарнитуры в трубку');
        expect(rig.platform.selected, [device], reason: 'повторяем телефону выбранное устройство');
        expect(rig.call?.route, kind);
      });
    }

    engineTest('ответили без гарнитуры: звук, как и раньше, «в ухо» старым способом', (tester, rig) async {
      await rig.online();
      final call = rig.helper.incoming('1001');
      rig.engine.accept();
      await tester.pump();
      rig.platform.calls.clear();

      rig.helper.confirm(call);
      await tester.pump();
      expect(rig.platform.speakerphone, [false]);
      expect(rig.platform.selected, isEmpty);
    });

    engineTest('первый разговор (на громкой связи) закончился, ответили на второй — громкая не выключается', (
      tester,
      rig,
    ) async {
      await rig.online();
      final first = await rig.talkOut(tester);
      rig.engine.setSpeaker(true);
      await tester.pump();
      final second = rig.helper.incoming('1005');
      rig.helper.end(first);
      await tester.pump();
      expect(rig.call?.number, '1005');
      expect(rig.call?.phase, CallPhase.incoming);
      expect(rig.call?.route, AudioKind.speaker, reason: 'звук остаётся там, куда его вывел человек');
      rig.platform.calls.clear();

      rig.engine.accept();
      await tester.pump();
      rig.helper.confirm(second);
      await tester.pump();
      // Раньше ответ готовил звук «в ухо»: громкая связь на миг выключалась, а соединение включало её снова.
      expect(rig.platform.speakerphone, isNot(contains(false)));
      expect(rig.call?.route, AudioKind.speaker);
    });

    engineTest('после звонка громкая связь выключается, список устройств пуст', (tester, rig) async {
      await rig.online();
      final call = await rig.talkOut(tester);
      rig.engine.setSpeaker(true);
      await tester.pump();
      rig.platform.calls.clear();

      rig.helper.end(call);
      await tester.pump();
      expect(rig.platform.speakerphone, [false]);
      expect(rig.engine.routes.value, isEmpty);
    });
  });
}

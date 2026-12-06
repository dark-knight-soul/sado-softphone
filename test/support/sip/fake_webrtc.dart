// Подделка «звуковой части телефона» (плагина flutter_webrtc): тест видит, что движок просил у телефона
// (выбрать динамик, перечислить гарнитуры), и сам решает, что телефон ответит.
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeWebRtcPlatform {
  /// Все обращения к телефону, по порядку.
  final calls = <MethodCall>[];

  /// Устройства вывода звука, которые «есть» у телефона: код (earpiece, speaker, bluetooth, wired-headset) → название.
  Map<String, String> outputs = {'earpiece': 'Earpiece', 'speaker': 'Speaker'};

  /// Какие обращения телефон отклоняет ошибкой.
  final failing = <String>{};

  /// Номер «экрана» для видео, который выдаёт телефон (у подделки он один).
  static const texture = 7;

  /// Телефон заводит «экран» для видео не сразу, а когда тест позовёт [finishRenderer].
  bool slowRenderer = false;
  final _renderers = <Completer<void>>[];

  /// Телефон закончил заводить «экран» (самый давний из ожидающих).
  void finishRenderer() => _renderers.removeAt(0).complete();

  static const _methods = MethodChannel('FlutterWebRTC.Method');
  static const _events = MethodChannel('FlutterWebRTC.Event');
  static const _texture = MethodChannel('FlutterWebRTC/Texture$texture');

  /// Названия обращений без служебного «initialize».
  List<String> get names => [
    for (final c in calls)
      if (c.method != 'initialize') c.method,
  ];

  /// Какие устройства просили выбрать, по порядку.
  List<String> get selected => [
    for (final c in calls)
      if (c.method == 'selectAudioOutput') (c.arguments as Map)['deviceId'] as String,
  ];

  /// Как переключали громкую связь старым способом, по порядку.
  List<bool> get speakerphone => [
    for (final c in calls)
      if (c.method == 'enableSpeakerphone') (c.arguments as Map)['enable'] as bool,
  ];

  void install() {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_methods, (call) async {
      calls.add(call);
      if (failing.contains(call.method)) throw PlatformException(code: 'fail', message: call.method);
      if (call.method == 'createVideoRenderer') {
        if (slowRenderer) {
          final gate = Completer<void>();
          _renderers.add(gate);
          await gate.future;
        }
        return <String, dynamic>{'textureId': texture};
      }
      if (call.method == 'getSources') {
        return <String, dynamic>{
          'sources': [
            for (final e in outputs.entries)
              <String, dynamic>{'deviceId': e.key, 'groupId': '', 'kind': 'audiooutput', 'label': e.value},
          ],
        };
      }
      return null;
    });
    // Канал событий телефона («подключили гарнитуру»): подписка просто принимается.
    messenger.setMockMethodCallHandler(_events, (call) async => null);
    // Канал событий «экрана» для видео (размер картинки, поворот): подписка тоже просто принимается.
    messenger.setMockMethodCallHandler(_texture, (call) async => null);
  }

  void uninstall() {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_methods, null);
    messenger.setMockMethodCallHandler(_events, null);
    messenger.setMockMethodCallHandler(_texture, null);
  }
}

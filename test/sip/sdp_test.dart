// Принято ли видео в ответе другой стороны (описание звонка, SDP).
import 'package:flutter_test/flutter_test.dart';
import 'package:sado/sip/demo_engine.dart';
import 'package:sado/sip/models/call_info.dart';
import 'package:sado/sip/real/sdp.dart';

String _sdp(List<String> lines) => lines.join('\r\n');

const _audio = ['m=audio 14000 UDP/TLS/RTP/SAVPF 9 0 8', 'a=mid:0', 'a=sendrecv'];

void main() {
  test('видео принято: у видеочасти настоящий порт', () {
    expect(
      sdpAcceptsVideo(_sdp(['v=0', ..._audio, 'm=video 14002 UDP/TLS/RTP/SAVPF 96', 'a=mid:1', 'a=sendrecv'])),
      isTrue,
    );
  });

  test('нас видят, но сами не показываются — всё равно видео', () {
    expect(sdpAcceptsVideo(_sdp(['v=0', ..._audio, 'm=video 9 UDP/TLS/RTP/SAVPF 96', 'a=recvonly'])), isTrue);
  });

  test('видео отклонено: порт 0', () {
    expect(sdpAcceptsVideo(_sdp(['v=0', ..._audio, 'm=video 0 UDP/TLS/RTP/SAVPF 96', 'a=mid:1'])), isFalse);
  });

  test('видео отклонено: направление «никуда»', () {
    expect(sdpAcceptsVideo(_sdp(['v=0', ..._audio, 'm=video 9 UDP/TLS/RTP/SAVPF 96', 'a=inactive'])), isFalse);
  });

  test('посреди разговора «никуда» у видео — это удержание, а не отказ: видео остаётся', () {
    for (final direction in ['a=inactive', 'a=sendonly', 'a=recvonly', 'a=sendrecv']) {
      expect(
        sdpAcceptsVideo(_sdp(['v=0', ..._audio, 'm=video 9 UDP/TLS/RTP/SAVPF 96', direction]), midCall: true),
        isTrue,
        reason: direction,
      );
    }
  });

  test('посреди разговора отказ от видео — только порт 0 (или видеочасти нет вовсе)', () {
    expect(
      sdpAcceptsVideo(_sdp(['v=0', ..._audio, 'm=video 0 UDP/TLS/RTP/SAVPF 96', 'a=inactive']), midCall: true),
      isFalse,
    );
    expect(sdpAcceptsVideo(_sdp(['v=0', ..._audio, 'a=inactive']), midCall: true), isFalse);
  });

  test('видеочасти нет вовсе', () {
    expect(sdpAcceptsVideo(_sdp(['v=0', ..._audio])), isFalse);
    expect(sdpAcceptsVideo(''), isFalse);
  });

  test('«никуда» у звука не отменяет видео, и порядок частей не важен', () {
    expect(
      sdpAcceptsVideo(
        _sdp(['v=0', 'm=video 14002 UDP/TLS/RTP/SAVPF 96', 'a=sendrecv', 'm=audio 14000 RTP/AVP 0', 'a=inactive']),
      ),
      isTrue,
    );
    expect(
      sdpAcceptsVideo(_sdp(['v=0', 'm=video 0 UDP/TLS/RTP/SAVPF 96', 'm=audio 14000 RTP/AVP 0', 'a=sendrecv'])),
      isFalse,
    );
  });

  test('переводы строк без возврата каретки тоже разбираются', () {
    expect(sdpAcceptsVideo(['v=0', ..._audio, 'm=video 14002 UDP/TLS/RTP/SAVPF 96'].join('\n')), isTrue);
  });

  test('признак видео живёт вместе со звонком и сравнивается', () {
    final engine = DemoEngine();
    addTearDown(engine.dispose);
    engine.dial('1002', video: true);
    final call = engine.call.value!;
    expect(call.video, isTrue);
    expect(call.withName('Анна').video, isTrue);
    expect(call.copyWith(phase: CallPhase.active).video, isTrue);
    expect(call.copyWith(video: false).video, isFalse);
    expect(call.copyWith(video: false), isNot(call));
    engine.hangUp();
    engine.dial('1002');
    expect(engine.call.value!.video, isFalse, reason: 'обычный вызов — без видео');
  });
}

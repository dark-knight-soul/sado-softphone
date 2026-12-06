// Имитация звонков (DemoEngine) должна вести себя как настоящий движок там, где экраны на это опираются:
// иначе то, что работает в демонстрации и в тестах приложения, на настоящей АТС поведёт себя иначе.
import 'package:flutter_test/flutter_test.dart';
import 'package:sado/sip/demo_engine.dart';
import 'package:sado/sip/models/call_info.dart';

void main() {
  late DemoEngine engine;

  setUp(() => engine = DemoEngine(answerAfter: Duration.zero));
  tearDown(() => engine.dispose());

  /// Мы позвонили, там ответили — идёт разговор.
  Future<void> talk() async {
    engine.dial('1002');
    await Future<void>.delayed(Duration.zero);
    expect(engine.call.value?.phase, CallPhase.active);
  }

  group('reject: «Не беспокоить»', () {
    test('отклоняет неотвеченный входящий', () {
      engine.simulateIncoming(number: '1001');
      engine.reject();
      expect(engine.call.value, isNull);
    });

    test('идущий разговор и свой вызов не трогает — как настоящий движок', () async {
      engine.dial('1002');
      engine.reject();
      expect(engine.call.value?.phase, CallPhase.outgoing);

      await Future<void>.delayed(Duration.zero);
      engine.reject();
      expect(engine.call.value?.phase, CallPhase.active);
    });

    test('при двух звонках текущий разговор остаётся на месте', () async {
      await talk();
      engine.simulateIncoming(number: '1005');
      engine.reject();
      expect(engine.call.value?.number, '1002');
      expect(engine.other.value?.number, '1005');
    });
  });

  group('setHeld: «Удержать»', () {
    test('удерживает и возвращает соединённый разговор', () async {
      await talk();
      engine.setHeld(true);
      expect(engine.call.value?.held, isTrue);
      engine.setHeld(false);
      expect(engine.call.value?.held, isFalse);
    });

    test('вызов и неотвеченный входящий удержать нельзя — как в настоящем движке', () {
      engine.setHeld(true);
      expect(engine.call.value, isNull);

      engine.dial('1002');
      engine.setHeld(true);
      expect(engine.call.value?.held, isFalse);
      engine.hangUp();

      engine.simulateIncoming(number: '1001');
      engine.setHeld(true);
      expect(engine.call.value?.held, isFalse);
    });
  });
}

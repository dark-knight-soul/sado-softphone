// Настоящий движок (SipEngine): удержание и два звонка там, где легко ошибиться со временем, — АТС отвечает
// на re-INVITE не сразу, сокет до сервера переподключается, человек жмёт «Завершить» дважды.
import 'package:flutter_test/flutter_test.dart';
import 'package:sado/sip/models/call_failure.dart';
import 'package:sado/sip/models/call_info.dart';
import 'package:sado/sip/models/link_status.dart';
import 'package:sip_ua/sip_ua.dart' as sip;

import '../support/sip/engine_rig.dart';
import '../support/sip/fake_sip.dart';

/// Ответ «медленной АТС» на re-INVITE: дольше паузы между повторами движка (0,5 с), но в пределах их срока (5 с).
const _slow = Duration(milliseconds: 1200);

/// Ни в какой момент оба разговора не идут вживую: собеседники не должны слышать друг друга.
void _notBothLive(List<FakeCall> legs) {
  final live = legs.where((c) => c.session.established && !c.session.ended && !c.session.localHold);
  expect(live.length, lessThanOrEqualTo(1), reason: 'оба разговора вживую');
}

/// Даём АТС и повторам движка доделать начатое (3 с), каждые 0,1 с проверяя [_notBothLive].
Future<void> _settle(WidgetTester tester, [List<FakeCall> legs = const []]) async {
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 100));
    _notBothLive(legs);
  }
}

void main() {
  // Одни и те же сценарии на обычной АТС и на медленной: итог должен быть одинаковым, меняется только время.
  for (final (pbx, delay) in <(String, Duration?)>[('АТС отвечает сразу', null), ('медленная АТС', _slow)]) {
    group('два звонка — $pbx', () {
      engineTest('ответ на второй и «Поменять» дважды подряд — в итоге как было, оба вживую — никогда', (
        tester,
        rig,
      ) async {
        await rig.online();
        final legs = await rig.twoCalls(tester);
        final all = [legs.held, legs.current];
        _notBothLive(all);

        rig.engine.swap();
        _notBothLive(all);
        rig.engine.swap();
        _notBothLive(all);
        await _settle(tester, all);

        expect(rig.call?.number, '1005');
        expect(rig.call?.held, isFalse);
        expect(rig.other?.number, '1002');
        expect(rig.other?.held, isTrue);
        expect(legs.current.session.localHold, isFalse);
        expect(legs.held.session.localHold, isTrue);
        expect(rig.failures, isEmpty);
      }, reofferDelay: delay);

      engineTest('«Удержать» и сразу «Вернуть» — разговор в итоге идёт, без сбоя', (tester, rig) async {
        await rig.online();
        final call = await rig.talkOut(tester);
        rig.engine.setHeld(true);
        rig.engine.setHeld(false);
        await _settle(tester);

        expect(call.log, ['hold', 'unhold']);
        expect(rig.call?.held, isFalse);
        expect(rig.failures, isEmpty);
      }, reofferDelay: delay);

      engineTest('ответили на второй, а он сразу кончился — первый сам возвращается в разговор', (tester, rig) async {
        await rig.online();
        final first = await rig.talkOut(tester);
        final second = rig.helper.incoming('1005');
        rig.engine.acceptOther();
        rig.helper.confirm(second);
        // АТС ещё не ответила на удержание первого — снимать его библиотека пока не даёт.
        rig.helper.end(second);
        expect(rig.call?.number, '1002');
        await _settle(tester, [first, second]);

        expect(rig.call?.held, isFalse);
        expect(first.session.localHold, isFalse);
        expect(rig.failures, isEmpty);
      }, reofferDelay: delay);

      engineTest('двойное «Завершить» при двух разговорах: второе нажатие не кладёт удержанного', (tester, rig) async {
        await rig.online();
        final legs = await rig.twoCalls(tester);
        legs.held.log.clear();

        rig.engine.hangUp();
        // Библиотека объявила конец разговора — удержанный встал на место текущего.
        await tester.pump(const Duration(milliseconds: 200));
        expect(rig.call?.number, '1002');
        rig.engine.hangUp();
        expect(legs.held.log, isNot(contains('terminate')), reason: 'второе нажатие относилось к ушедшему звонку');

        await _settle(tester, [legs.held]);
        expect(rig.call?.held, isFalse);
        expect(legs.held.log, ['unhold']);
        expect(rig.failures, isEmpty);

        // Через 0,7 с «Завершить» снова действует — уже на этом звонке.
        rig.engine.hangUp();
        await tester.pump();
        expect(legs.held.log, ['unhold', 'terminate']);
        expect(rig.call, isNull);
      }, reofferDelay: delay);

      engineTest('удержанный встал на место и тут же закончился, начат новый вызов — «Завершить» отменяет его сразу', (
        tester,
        rig,
      ) async {
        await rig.online();
        final legs = await rig.twoCalls(tester);
        rig.engine.hangUp();
        await tester.pump();
        expect(rig.call?.number, '1002');
        rig.helper.end(legs.held);
        expect(rig.call, isNull);

        rig.engine.dial('1003');
        await tester.pump();
        final next = rig.helper.outgoing();
        // Пауза двойного клика относится только к вставшему звонку: раньше «Завершить» здесь 0,7 с молчало.
        rig.engine.hangUp();
        expect(next.log, ['terminate']);
        expect(rig.call, isNull);
        expect(rig.failures, isEmpty);
      }, reofferDelay: delay);

      engineTest('двойное «Завершить», а второй ещё звонит — его не отклоняем', (tester, rig) async {
        await rig.online();
        await rig.talkOut(tester);
        final waiting = rig.helper.incoming('1005');

        rig.engine.hangUp();
        await tester.pump(const Duration(milliseconds: 200));
        expect(rig.call?.phase, CallPhase.incoming);
        rig.engine.hangUp();
        expect(waiting.log, isEmpty, reason: 'раньше звонящий получал «отклонено» (603)');

        rig.engine.accept();
        expect(waiting.log, ['answer']);
      }, reofferDelay: delay);

      engineTest('двойное «Завершить» в «Сначала поговорить»: вызов отменён, удержанный остаётся', (tester, rig) async {
        await rig.online();
        final first = await rig.talkOut(tester);
        rig.engine.consult('1003');
        await tester.pump();
        final second = rig.helper.outgoing();
        first.log.clear();

        // Оба нажатия — в один миг: отмена вызова срабатывает сразу, и удержанный встаёт на место тут же.
        rig.engine.hangUp();
        rig.engine.hangUp();
        expect(second.log, ['terminate']);
        expect(first.log, isNot(contains('terminate')));
        await _settle(tester, [first]);
        expect(rig.call?.number, '1002');
        expect(rig.call?.held, isFalse);
        expect(rig.failures, isEmpty);
      }, reofferDelay: delay);
    });
  }

  group('удержание, пока сокет до сервера переподключается', () {
    engineTest('подделка, как sip_ua: удержание без связи завершает разговор «Connection Error»', (tester, rig) async {
      await rig.online();
      final call = await rig.talkOut(tester);
      rig.helper.transport(sip.TransportStateEnum.DISCONNECTED);

      // Сама библиотека соглашается (re-INVITE ещё только готовится), а потом не может его отправить.
      expect(call.session.hold(), isTrue);
      await tester.pump();
      expect(call.session.ended, isTrue);
      expect(rig.call, isNull);
      expect(rig.failures, [CallFailure.offline]);
    });

    engineTest('подделка, как sip_ua: обрыв сокета, пока АТС не ответила на удержание, завершает разговор', (
      tester,
      rig,
    ) async {
      await rig.online();
      rig.helper.pbxAnswersReoffers = false;
      final call = await rig.talkOut(tester);
      rig.engine.setHeld(true);
      expect(call.log, ['hold']);

      // re-INVITE ждал ответа — обрыв сокета даёт ему ошибку связи, и библиотека завершает разговор.
      rig.helper.transport(sip.TransportStateEnum.DISCONNECTED);
      await tester.pump();
      expect(call.session.ended, isTrue);
      expect(rig.call, isNull);
      expect(rig.failures, [CallFailure.offline]);
    });

    engineTest('«Удержать»: библиотеку не зовём, а когда связь вернулась — удерживаем', (tester, rig) async {
      await rig.online();
      final call = await rig.talkOut(tester);
      rig.helper.transport(sip.TransportStateEnum.DISCONNECTED);

      rig.engine.setHeld(true);
      expect(call.log, isEmpty, reason: 'иначе библиотека завершила бы разговор');
      expect(rig.call?.held, isFalse);
      // Библиотека пробует переподключиться (CONNECTING) — запросы всё ещё не уходят.
      await tester.pump(FakeHelper.reconnectGap);
      expect(call.log, isEmpty);

      rig.helper.transport(sip.TransportStateEnum.CONNECTED);
      await tester.pump(const Duration(milliseconds: 500));
      expect(call.log, ['hold']);
      expect(rig.call?.held, isTrue);
      expect(call.session.ended, isFalse);
      expect(rig.failures, isEmpty);
    });

    engineTest('связь так и не вернулась — через несколько секунд «нет связи», разговор цел', (tester, rig) async {
      await rig.online();
      final call = await rig.talkOut(tester);
      rig.helper.transport(sip.TransportStateEnum.DISCONNECTED);

      rig.engine.setHeld(true);
      await tester.pump(const Duration(seconds: 4));
      expect(rig.failures, isEmpty, reason: 'пока движок ждёт связь');
      await tester.pump(const Duration(seconds: 2));
      expect(rig.failures, [CallFailure.offline]);
      expect(call.log, isEmpty);
      expect(rig.call?.phase, CallPhase.active);
      expect(call.session.ended, isFalse);
    });

    engineTest('«Вернуть» ждёт связь; не дождался — «нет связи»', (tester, rig) async {
      await rig.online();
      final call = await rig.talkOut(tester);
      rig.engine.setHeld(true);
      await tester.pump();
      rig.helper.transport(sip.TransportStateEnum.DISCONNECTED);

      rig.engine.setHeld(false);
      expect(call.log, ['hold']);
      expect(rig.call?.held, isTrue);
      await tester.pump(FakeHelper.reconnectGap);
      rig.helper.transport(sip.TransportStateEnum.CONNECTED);
      await tester.pump(const Duration(milliseconds: 500));
      expect(call.log, ['hold', 'unhold']);
      expect(rig.call?.held, isFalse);
      expect(rig.failures, isEmpty);

      // Снова обрыв, и на этот раз связь не вернулась.
      rig.engine.setHeld(true);
      await tester.pump();
      rig.helper.transport(sip.TransportStateEnum.DISCONNECTED);
      rig.engine.setHeld(false);
      await tester.pump(const Duration(seconds: 6));
      expect(rig.failures, [CallFailure.offline]);
      expect(rig.call?.held, isTrue);
      expect(call.session.ended, isFalse);
    });

    engineTest('текущий положили — удержанный встаёт на место и снимается с удержания, когда связь вернулась', (
      tester,
      rig,
    ) async {
      await rig.online();
      final legs = await rig.twoCalls(tester);
      legs.held.log.clear();
      rig.helper.transport(sip.TransportStateEnum.DISCONNECTED);

      rig.engine.hangUp();
      await tester.pump();
      expect(rig.call?.number, '1002');
      expect(rig.call?.held, isTrue);
      expect(legs.held.log, isEmpty);

      await tester.pump(FakeHelper.reconnectGap);
      rig.helper.transport(sip.TransportStateEnum.CONNECTED);
      await tester.pump(const Duration(milliseconds: 500));
      expect(legs.held.log, ['unhold']);
      expect(rig.call?.held, isFalse);
      expect(legs.held.session.ended, isFalse);
      expect(rig.failures, isEmpty);
    });

    engineTest('сокет оборвался, пока шёл вызов «Сначала поговорить», — «нет связи», удержанный встаёт на место '
        'и снимается с удержания, когда связь вернулась', (tester, rig) async {
      await rig.online();
      final first = await rig.talkOut(tester);
      rig.engine.consult('1003');
      await tester.pump();
      final consult = rig.helper.outgoing();
      first.log.clear();

      // Как в sip_ua: обрыв сначала срывает вызов («Canceled», 500), и только потом приходит DISCONNECTED.
      rig.helper.transport(sip.TransportStateEnum.DISCONNECTED);
      await tester.pump();
      expect(consult.session.ended, isTrue);
      expect(rig.failures, [CallFailure.offline]);
      expect(rig.call?.number, '1002');
      expect(rig.other, isNull);
      // Снять с удержания по мёртвому сокету — библиотека завершила бы и этот разговор («Connection Error»).
      expect(rig.call?.held, isTrue);
      expect(first.log, isEmpty);

      await tester.pump(FakeHelper.reconnectGap);
      expect(first.log, isEmpty, reason: 'сокет ещё соединяется');
      rig.helper.transport(sip.TransportStateEnum.CONNECTED);
      await tester.pump(const Duration(milliseconds: 500));
      expect(first.log, ['unhold']);
      expect(rig.call?.held, isFalse);
      expect(first.session.ended, isFalse);
      expect(rig.failures, [CallFailure.offline]);
    });

    engineTest('«Поменять» и ответ на второй ждут связь, а не рвут разговор', (tester, rig) async {
      await rig.online();
      final first = await rig.talkOut(tester);
      final second = rig.helper.incoming('1005');
      rig.helper.transport(sip.TransportStateEnum.DISCONNECTED);

      rig.engine.acceptOther();
      expect(first.log, isEmpty);
      expect(second.log, isEmpty);
      expect(rig.other?.phase, CallPhase.incoming, reason: 'второй продолжает звонить');
      await tester.pump(FakeHelper.reconnectGap);
      rig.helper.transport(sip.TransportStateEnum.CONNECTED);
      await tester.pump(const Duration(milliseconds: 500));
      expect(first.log, ['hold']);
      expect(second.log, ['answer']);
      rig.helper.confirm(second);
      await tester.pump();

      first.log.clear();
      second.log.clear();
      rig.helper.transport(sip.TransportStateEnum.DISCONNECTED);
      rig.engine.swap();
      expect(second.log, isEmpty);
      expect(first.log, isEmpty);
      expect(rig.call?.number, '1005');
      await tester.pump(FakeHelper.reconnectGap);
      rig.helper.transport(sip.TransportStateEnum.CONNECTED);
      await tester.pump(const Duration(milliseconds: 500));
      expect(second.log, ['hold']);
      expect(first.log, ['unhold']);
      expect(rig.call?.number, '1002');
      expect(first.session.ended || second.session.ended, isFalse);
      expect(rig.failures, isEmpty);
    });

    engineTest('вход не приняли посреди разговора, а сокет жив — удерживать можно сразу', (tester, rig) async {
      await rig.online(keepTrying: true);
      final call = await rig.talkOut(tester);
      rig.helper.registration(sip.RegistrationStateEnum.REGISTRATION_FAILED, code: 403);
      expect(rig.engine.link.value.isOnline, isFalse);

      // «На связи» нет, но сокет жив: удержание к регистрации не привязано.
      rig.engine.setHeld(true);
      expect(call.log, ['hold']);
      expect(rig.call?.held, isTrue);
      await tester.pump();
      rig.engine.setHeld(false);
      expect(call.log, ['hold', 'unhold']);
      expect(rig.failures, isEmpty);
      expect(rig.engine.link.value, const LinkStatus(LinkState.failed, LinkError.auth));
    });
  });
}

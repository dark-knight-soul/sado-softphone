// Настоящий движок (SipEngine): связь с АТС — вход, отказ, повтор регистрации с растущей паузой,
// переподключение, уход со связи. Сети нет: события «от библиотеки звонков» присылает тест, а время идёт
// только по команде `tester.pump(…)`, поэтому минуты ожидания проходят мгновенно.
//
// То же самое на настоящей сети (учебный SIP-сервер на этом компьютере) — в sip_engine_test.dart.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sado/core/models/account.dart';
import 'package:sado/core/models/contact.dart';
import 'package:sado/core/models/push_info.dart';
import 'package:sado/sip/models/call_failure.dart';
import 'package:sado/sip/models/link_status.dart';
import 'package:sip_ua/sip_ua.dart' as sip;

import '../support/sip/engine_rig.dart';
import '../support/sip/fake_sip.dart';

const _failed = sip.RegistrationStateEnum.REGISTRATION_FAILED;
const _disconnected = sip.TransportStateEnum.DISCONNECTED;

void main() {
  group('вход', () {
    engineTest('настройки подключения и первый итог «на связи»', (tester, rig) async {
      final statuses = <LinkStatus>[];
      rig.engine.link.addListener(() => statuses.add(rig.engine.link.value));

      final result = rig.engine.connect(Rig.account, 'secret');
      expect(rig.engine.link.value, LinkStatus.connecting);
      final settings = rig.helper.settings!;
      expect(settings.webSocketUrl, 'ws://pbx.test/ws');
      expect(settings.uri, 'sip:1007@pbx.test');
      expect(settings.authorizationUser, '1007');
      expect(settings.password, 'secret');
      expect(settings.register, isTrue);
      expect(settings.register_expires, 300);
      expect(settings.userAgent, startsWith('Sado-Mobile/'));
      expect(settings.dtmfMode, sip.DtmfMode.RFC2833);
      expect(settings.iceServers, isEmpty, reason: 'посторонние STUN-серверы не используем');
      expect(settings.registerParams.extraContactUriParams, isEmpty, reason: 'без режима «будить по звонку»');

      rig.helper.transport(sip.TransportStateEnum.CONNECTING);
      rig.helper.transport(sip.TransportStateEnum.CONNECTED);
      rig.helper.confirmRegistration();
      expect(await result, LinkStatus.online);
      expect(statuses, [LinkStatus.connecting, LinkStatus.online]);
      expect(rig.helper.starts, 1);
    });

    engineTest('домен SIP может отличаться от адреса подключения', (tester, rig) async {
      const account = Account(server: 'ws://127.0.0.1:8080/ws', number: '1003', sipDomain: 'pbx.example.com');
      final result = rig.engine.connect(account, 'secret');
      expect(rig.helper.settings!.uri, 'sip:1003@pbx.example.com');
      expect(rig.helper.settings!.webSocketUrl, 'ws://127.0.0.1:8080/ws');
      rig.helper.confirmRegistration();
      await result;
    });

    engineTest('режим «будить по звонку»: сведения о push уезжают в регистрацию (RFC 8599)', (tester, rig) async {
      await rig.online(
        push: const PushInfo(provider: 'fcm', project: 'sado-app', token: 'device-token'),
      );
      expect(rig.helper.settings!.registerParams.extraContactUriParams, {
        'pn-provider': 'fcm',
        'pn-param': 'sado-app',
        'pn-prid': 'device-token',
      });
    });

    engineTest('сервер молчит 12 секунд — отказ «сеть», при входе с экрана входа библиотека остановлена', (
      tester,
      rig,
    ) async {
      final result = rig.engine.connect(Rig.account, 'secret');
      await tester.pump(const Duration(seconds: 11));
      expect(rig.engine.link.value, LinkStatus.connecting);
      await tester.pump(const Duration(seconds: 2));
      expect(await result, const LinkStatus(LinkState.failed, LinkError.network));
      expect(rig.helper.stops, 1, reason: 'неудача окончательна: в фоне не переподключаемся');

      // Запоздавшая регистрация остановленного подключения ничего не меняет.
      rig.helper.confirmRegistration();
      expect(rig.engine.link.value.state, LinkState.failed);
    });

    engineTest('при запуске с сохранённой учётной записью не сдаёмся: сервер появился позже — выходим на связь', (
      tester,
      rig,
    ) async {
      final result = rig.engine.connect(Rig.account, 'secret', keepTrying: true);
      rig.helper.transport(_disconnected);
      expect(rig.engine.link.value, LinkStatus.connecting, reason: 'библиотека переподключается сама');
      await tester.pump(const Duration(seconds: 13));
      expect(await result, const LinkStatus(LinkState.failed, LinkError.network));
      expect(rig.helper.stops, 0);

      rig.helper.confirmRegistration();
      expect(rig.engine.link.value, LinkStatus.online);
    });

    engineTest('соединение не установилось — отказ «сеть» сразу, без ожидания срока', (tester, rig) async {
      final result = rig.engine.connect(Rig.account, 'secret');
      rig.helper.transport(_disconnected);
      expect(await result, const LinkStatus(LinkState.failed, LinkError.network));
      expect(rig.helper.stops, 1);
      // Таймер ожидания первого ответа снят вместе с итогом.
      await tester.pump(const Duration(seconds: 13));
      expect(rig.engine.link.value, const LinkStatus(LinkState.failed, LinkError.network));
    });

    for (final code in [401, 403, 404]) {
      engineTest('АТС ответила $code — отказ «вход», повторов нет', (tester, rig) async {
        final result = rig.engine.connect(Rig.account, 'wrong', keepTrying: true);
        rig.helper.registration(_failed, code: code);
        expect(await result, const LinkStatus(LinkState.failed, LinkError.auth));
        expect(rig.helper.stops, 1, reason: 'за перебор пароля сервер может заблокировать адрес');
        await tester.pump(const Duration(minutes: 5));
        expect(rig.helper.registers, 0);
      });
    }

    engineTest('библиотека не запустилась — отказ «другое»', (tester, rig) async {
      rig.helper.startError = StateError('не запустилась');
      final result = rig.engine.connect(Rig.account, 'secret');
      expect(await result, const LinkStatus(LinkState.failed, LinkError.other));
    });

    engineTest('без связи звонок не начинается, человек видит причину', (tester, rig) async {
      rig.engine.dial('1002');
      await tester.pump();
      expect(rig.call, isNull);
      expect(rig.failures, [CallFailure.offline]);
      expect(rig.helper.dials, isEmpty);
    });
  });

  group('повтор регистрации после сбоя', () {
    engineTest('пауза растёт от 5 до 60 секунд и сбрасывается после успеха', (tester, rig) async {
      final result = rig.engine.connect(Rig.account, 'secret', keepTrying: true);
      rig.helper.registration(_failed, code: 503);
      expect(await result, const LinkStatus(LinkState.failed, LinkError.network));
      expect(rig.helper.stops, 0);

      // Сколько ждём перед каждой следующей попыткой: 5, 10, 20, 40, 60, 60…
      var attempts = 0;
      for (final seconds in [5, 10, 20, 40, 60, 60]) {
        await tester.pump(Duration(seconds: seconds - 1));
        expect(rig.helper.registers, attempts, reason: 'раньше $seconds с не повторяем');
        await tester.pump(const Duration(seconds: 1));
        expect(rig.helper.registers, ++attempts, reason: 'через $seconds с — повтор');
        rig.helper.registration(_failed, code: 503);
      }

      // Удачная попытка сбрасывает паузу: следующий сбой снова повторяется через 5 секунд.
      await tester.pump(const Duration(seconds: 60));
      rig.helper.confirmRegistration();
      expect(rig.engine.link.value, LinkStatus.online);
      rig.helper.registration(_failed, code: 503);
      expect(rig.engine.link.value, const LinkStatus(LinkState.failed, LinkError.network));
      await tester.pump(const Duration(seconds: 5));
      expect(rig.helper.registers, attempts + 2);
    });

    engineTest('сбой без кода ответа (ответ не дошёл) тоже повторяем', (tester, rig) async {
      await rig.online();
      rig.helper.registration(_failed);
      expect(rig.engine.link.value, const LinkStatus(LinkState.failed, LinkError.network));
      await tester.pump(const Duration(seconds: 5));
      expect(rig.helper.registers, 1);
    });

    engineTest('регистрация прошла раньше срока повтора — лишний повтор не уходит', (tester, rig) async {
      await rig.online(keepTrying: true);
      rig.helper.registration(_failed, code: 503);
      rig.helper.confirmRegistration();
      await tester.pump(const Duration(minutes: 2));
      expect(rig.helper.registers, 0);
    });

    engineTest('при входе с экрана входа первый же сбой окончателен — повторов нет', (tester, rig) async {
      final result = rig.engine.connect(Rig.account, 'secret');
      rig.helper.registration(_failed, code: 503);
      expect(await result, const LinkStatus(LinkState.failed, LinkError.network));
      expect(rig.helper.stops, 1);
      await tester.pump(const Duration(minutes: 2));
      expect(rig.helper.registers, 0);
    });

    engineTest('отказ во входе посреди работы (пароль сменили) останавливает повторы', (tester, rig) async {
      await rig.online(keepTrying: true);
      rig.helper.registration(_failed, code: 503);
      rig.helper.registration(_failed, code: 403);
      expect(rig.engine.link.value, const LinkStatus(LinkState.failed, LinkError.auth));
      expect(rig.helper.stops, 1);
      await tester.pump(const Duration(minutes: 2));
      expect(rig.helper.registers, 0);
    });
  });

  group('обрыв и возвращение связи', () {
    engineTest('соединение оборвалось — «подключаемся», после новой регистрации снова на связи', (tester, rig) async {
      await rig.online();
      rig.helper.transport(_disconnected);
      expect(rig.engine.link.value, LinkStatus.connecting);
      expect(rig.helper.stops, 0, reason: 'библиотека переподключается сама');

      // Новую попытку (CONNECTING) подделка, как sip_ua, начинает сама через 2 секунды.
      await tester.pump(FakeHelper.reconnectGap);
      expect(rig.engine.link.value, LinkStatus.connecting);
      rig.helper.transport(sip.TransportStateEnum.CONNECTED);
      expect(rig.engine.link.value, LinkStatus.connecting);
      rig.helper.confirmRegistration();
      expect(rig.engine.link.value, LinkStatus.online);
    });

    engineTest('сбой регистрации показан — «регистрация снята» вслед за ним его не затирает', (tester, rig) async {
      await rig.online();
      // Как в sip_ua: у зарегистрированного отказ при продлении сопровождается снятием регистрации
      // (registrator.dart, _registrationFailure()) — подделка присылает его сама.
      rig.helper.registration(_failed, code: 503);
      expect(
        rig.engine.link.value,
        const LinkStatus(LinkState.failed, LinkError.network),
        reason: 'человек видит причину, а не «подключаемся»',
      );
    });

    engineTest('пока мы на связи, «подключаюсь» от библиотеки состояние не портит', (tester, rig) async {
      await rig.online();
      rig.helper.transport(sip.TransportStateEnum.CONNECTING);
      expect(rig.engine.link.value, LinkStatus.online);
    });

    engineTest('АТС сняла регистрацию — «подключаемся»', (tester, rig) async {
      await rig.online();
      rig.helper.registration(sip.RegistrationStateEnum.UNREGISTERED);
      expect(rig.engine.link.value, LinkStatus.connecting);
      rig.helper.registration(sip.RegistrationStateEnum.NONE);
      expect(rig.engine.link.value, LinkStatus.connecting);
    });

    engineTest('статусы номеров: связь пропала — забыты, вернулась — подписки оформлены заново', (tester, rig) async {
      await rig.online();
      rig.engine.watchPresence({'1001', '1002'});
      await tester.pump(const Duration(seconds: 2));
      expect(rig.helper.subscriptions, ['sip:1001@pbx.test', 'sip:1002@pbx.test']);
      rig.helper.notify(notifyAbout('1001', body: pidf(open: true)));
      expect(rig.engine.presence.value, {'1001': Presence.free});

      rig.helper.transport(_disconnected);
      expect(rig.engine.presence.value, isEmpty, reason: 'подписки пропали вместе с соединением');
      await tester.pump(const Duration(seconds: 2));
      expect(rig.helper.subscriptions, hasLength(2), reason: 'без регистрации подписки не шлём');

      rig.helper.confirmRegistration();
      await tester.pump(const Duration(seconds: 2));
      expect(rig.helper.subscriptions, hasLength(4));
    });

    engineTest('просьба следить за номерами до входа выполняется после регистрации', (tester, rig) async {
      rig.engine.watchPresence({'1001'});
      await tester.pump(const Duration(seconds: 2));
      expect(rig.helper.subscriptions, isEmpty);
      await rig.online();
      expect(rig.helper.subscriptions, ['sip:1001@pbx.test']);
    });

    engineTest('сбой регистрации при живом соединении подписок не трогает', (tester, rig) async {
      await rig.online(keepTrying: true);
      rig.engine.watchPresence({'1001'});
      rig.helper.notify(notifyAbout('1001', body: pidf(open: true)));
      rig.helper.registration(_failed, code: 503);
      expect(rig.engine.presence.value, {'1001': Presence.free});
      rig.helper.confirmRegistration();
      await tester.pump(const Duration(seconds: 2));
      expect(rig.helper.subscriptions, hasLength(1), reason: 'подписка жива — второй раз не оформляем');
    });

    engineTest('отказ во входе посреди работы: статусы забыты, а после нового входа оформлены заново', (
      tester,
      rig,
    ) async {
      await rig.online(keepTrying: true);
      rig.engine.watchPresence({'1001'});
      rig.helper.notify(notifyAbout('1001', body: pidf(open: true)));
      rig.helper.registration(_failed, code: 403);
      expect(rig.engine.presence.value, isEmpty);

      await rig.online();
      expect(rig.helpers, hasLength(2));
      expect(rig.helper.subscriptions, ['sip:1001@pbx.test']);
    });
  });

  group('новое подключение поверх прежнего', () {
    engineTest('прежнее остановлено, его запоздавшие события до движка не доходят', (tester, rig) async {
      await rig.online();
      final old = rig.helper;

      final result = rig.engine.connect(Rig.account, 'secret');
      expect(rig.helpers, hasLength(2));
      expect(old.stops, 1);
      expect(rig.helper.starts, 1);
      expect(rig.engine.link.value, LinkStatus.connecting);

      // События остановленного подключения (за обрывом подделка сама присылает «регистрация снята»).
      old.transport(_disconnected);
      old.confirmRegistration();
      old.incoming('1001');
      expect(rig.engine.link.value, LinkStatus.connecting);
      expect(rig.call, isNull, reason: 'звонок остановленного подключения движку не нужен');

      rig.helper.confirmRegistration();
      expect(await result, LinkStatus.online);
    });

    engineTest('первое подключение ещё не дало итога — его ждавший узнаёт об отмене сразу', (tester, rig) async {
      final first = rig.engine.connect(Rig.account, 'secret');
      final second = rig.engine.connect(Rig.account, 'secret');
      expect(await first, LinkStatus.offline);
      rig.helper.confirmRegistration();
      expect(await second, LinkStatus.online);
      // Таймер первого подключения не объявит позже «сбой сети».
      await tester.pump(const Duration(seconds: 13));
      expect(rig.engine.link.value, LinkStatus.online);
    });

    engineTest('запоздавший сбой запуска прежнего подключения новое не срывает', (tester, rig) async {
      rig.helper.startError = StateError('не запустилась');
      final first = rig.engine.connect(Rig.account, 'secret');
      // Библиотека ещё не успела сообщить о сбое, а человек уже подключается заново.
      final second = rig.engine.connect(Rig.account, 'secret');
      expect(await first, LinkStatus.offline);
      await tester.pump();
      expect(rig.engine.link.value, LinkStatus.connecting, reason: 'сбой относится к подключению, которого уже нет');
      expect(rig.helper.stops, 0);

      rig.helper.confirmRegistration();
      expect(await second, LinkStatus.online);
    });

    engineTest('таймер повтора прежнего подключения на новом не срабатывает', (tester, rig) async {
      await rig.online(keepTrying: true);
      rig.helper.registration(_failed, code: 503);
      // Повтор назначен через 5 секунд — но раньше начинается новое подключение, и оно ещё не дало итога.
      final result = rig.engine.connect(Rig.account, 'secret', keepTrying: true);
      await tester.pump(const Duration(seconds: 6));
      expect(rig.helpers[0].registers, 0);
      expect(rig.helper.registers, 0, reason: 'лишний REGISTER от имени прежнего подключения');

      rig.helper.confirmRegistration();
      expect(await result, LinkStatus.online);
    });

    engineTest('пауза повтора начинается заново с 5 секунд', (tester, rig) async {
      await rig.online(keepTrying: true);
      // Прежнее подключение успело «вырастить» паузу до 20 секунд.
      rig.helper.registration(_failed, code: 503);
      await tester.pump(const Duration(seconds: 5));
      rig.helper.registration(_failed, code: 503);
      await tester.pump(const Duration(seconds: 10));
      expect(rig.helper.registers, 2);

      final result = rig.engine.connect(Rig.account, 'secret', keepTrying: true);
      rig.helper.registration(_failed, code: 503);
      await result;
      await tester.pump(const Duration(seconds: 5));
      expect(rig.helper.registers, 1, reason: 'новое подключение повторяет с короткой паузы, а не с выросшей');
    });

    engineTest('подписки на статусы оформляются заново, прежние статусы забыты', (tester, rig) async {
      await rig.online();
      rig.engine.watchPresence({'1001', '1002'});
      await tester.pump(const Duration(seconds: 2));
      rig.helper.notify(notifyAbout('1001', body: pidf(open: true)));
      expect(rig.engine.presence.value, isNotEmpty);

      final result = rig.engine.connect(Rig.account, 'secret');
      expect(rig.engine.presence.value, isEmpty, reason: 'новое соединение о прежних подписках не знает');
      rig.helper.confirmRegistration();
      await result;
      await tester.pump(const Duration(seconds: 2));
      expect(rig.helper.subscriptions, ['sip:1001@pbx.test', 'sip:1002@pbx.test']);
    });
  });

  group('sleep: уход со связи', () {
    engineTest('останавливает подключение и дожидается, пока АТС подтвердит снятие регистрации', (tester, rig) async {
      await rig.online();
      var done = false;
      final sleeping = rig.engine.sleep().then((_) => done = true);
      expect(rig.helper.stops, 1);
      expect(rig.engine.link.value, LinkStatus.offline);

      await tester.pump(const Duration(seconds: 1));
      expect(done, isFalse, reason: 'иначе службу могли бы остановить раньше, чем запрос уйдёт на АТС');
      rig.helper.registration(sip.RegistrationStateEnum.UNREGISTERED);
      await sleeping;
      expect(done, isTrue);
      expect(rig.engine.link.value, LinkStatus.offline, reason: 'событие остановленного подключения связь не меняет');
    });

    engineTest('обрыв соединения тоже считается подтверждением', (tester, rig) async {
      await rig.online();
      final sleeping = rig.engine.sleep();
      rig.helper.transport(_disconnected);
      await sleeping;
      expect(rig.engine.link.value, LinkStatus.offline);
    });

    engineTest('АТС молчит — ждём не дольше 5 секунд', (tester, rig) async {
      await rig.online();
      var done = false;
      final sleeping = rig.engine.sleep().then((_) => done = true);
      await tester.pump(const Duration(seconds: 4));
      expect(done, isFalse);
      await tester.pump(const Duration(seconds: 2));
      await sleeping;
      expect(done, isTrue);
    });

    engineTest('два «уснуть» подряд дожидаются одного и того же подтверждения АТС', (tester, rig) async {
      await rig.online();
      var first = false;
      var second = false;
      final sleeping = [rig.engine.sleep().then((_) => first = true), rig.engine.sleep().then((_) => second = true)];
      expect(rig.helper.stops, 1);

      await tester.pump(const Duration(seconds: 1));
      expect(first, isFalse);
      expect(second, isFalse, reason: 'второй вызвавший тоже может остановить службу — рано, запрос ещё не ушёл');

      rig.helper.registration(sip.RegistrationStateEnum.UNREGISTERED);
      await tester.pump();
      expect(first, isTrue, reason: 'раньше первый ждал все 5 секунд: второй затирал его ожидание');
      expect(second, isTrue);
      await Future.wait(sleeping);
    });

    engineTest('второй «уснуть» ждёт не дольше, чем осталось первому', (tester, rig) async {
      await rig.online();
      var second = false;
      final first = rig.engine.sleep();
      await tester.pump(const Duration(seconds: 3));
      final late = rig.engine.sleep().then((_) => second = true);

      await tester.pump(const Duration(seconds: 3));
      expect(second, isTrue, reason: 'срок общий: 5 секунд с первого «уснуть»');
      await first;
      await late;
    });

    engineTest('«уснуть», вернуться на связь и снова «уснуть»: первое ожидание не повисает', (tester, rig) async {
      await rig.online();
      var first = false;
      var second = false;
      unawaited(rig.engine.sleep().then((_) => first = true));
      await rig.online();
      unawaited(rig.engine.sleep().then((_) => second = true));
      await tester.pump();
      // Первое ожидание относилось к подключению, которого уже нет, — его отпускаем сразу.
      expect(first, isTrue);
      expect(second, isFalse);

      rig.helper.registration(sip.RegistrationStateEnum.UNREGISTERED);
      await tester.pump();
      expect(second, isTrue);
      expect(rig.engine.link.value, LinkStatus.offline);
    });

    engineTest('запоздавший обрыв прежнего подключения не отпускает «уснуть» нового раньше времени', (
      tester,
      rig,
    ) async {
      await rig.online();
      final old = rig.helper;
      unawaited(rig.engine.sleep());
      await rig.online();
      var done = false;
      unawaited(rig.engine.sleep().then((_) => done = true));
      await tester.pump();

      // Соединение первого подключения закрылось только сейчас. К снятию регистрации второго это не относится:
      // если отпустить ожидание, вызвавший остановит фоновую службу раньше, чем запрос дойдёт до АТС.
      // Вслед за обрывом подделка, как sip_ua, сама присылает и «регистрация снята».
      old.transport(_disconnected);
      await tester.pump();
      expect(done, isFalse);

      rig.helper.registration(sip.RegistrationStateEnum.UNREGISTERED);
      await tester.pump();
      expect(done, isTrue);
    });

    engineTest('если не были на связи, ждать нечего', (tester, rig) async {
      await rig.engine.sleep();
      expect(rig.engine.link.value, LinkStatus.offline);
      expect(rig.helper.stops, 0);

      // Посреди подключения: ожидавший итога получает ответ, таймер подключения снят.
      final pending = rig.engine.connect(Rig.account, 'secret', keepTrying: true);
      await rig.engine.sleep();
      expect(await pending, LinkStatus.offline);
      expect(rig.helper.stops, 1);
      await tester.pump(const Duration(seconds: 13));
      expect(rig.engine.link.value, LinkStatus.offline);
    });

    engineTest('статусы номеров забываются раньше, чем связь становится «не на связи»', (tester, rig) async {
      await rig.online();
      rig.engine.watchPresence({'1001'});
      rig.helper.notify(notifyAbout('1001', body: pidf(open: true)));
      // Что видит тот, кто слушает связь, в момент её изменения.
      final seen = <String>[];
      rig.engine.link.addListener(
        () => seen.add('${rig.engine.link.value.state.name}, статусов: ${rig.engine.presence.value.length}'),
      );

      final sleeping = rig.engine.sleep();
      rig.helper.registration(sip.RegistrationStateEnum.UNREGISTERED);
      await sleeping;
      expect(seen, ['offline, статусов: 0']);
    });

    engineTest('повторы регистрации отменяются; вернуться на связь можно тем же движком', (tester, rig) async {
      await rig.online(keepTrying: true);
      rig.engine.watchPresence({'1001'});
      rig.helper.registration(_failed, code: 503);
      await rig.engine.sleep();
      await tester.pump(const Duration(minutes: 2));
      expect(rig.helper.registers, 0);

      await rig.online();
      expect(rig.helpers, hasLength(2), reason: 'на каждое подключение — свой экземпляр библиотеки');
      expect(rig.helper.subscriptions, ['sip:1001@pbx.test']);
    });
  });

  group('закрытие движка', () {
    engineTest('посреди подключения: ждавший итога получает ответ сразу, а не висит вечно', (tester, rig) async {
      LinkStatus? result;
      unawaited(rig.engine.connect(Rig.account, 'secret').then((status) => result = status));
      rig.disposeEngine();
      await tester.pump();
      expect(result, LinkStatus.offline);
      // Таймер ожидания первого ответа снят вместе с ожиданием.
      await tester.pump(const Duration(seconds: 13));
    });

    engineTest('посреди ухода со связи: ждавший подтверждения АТС тоже получает ответ сразу', (tester, rig) async {
      await rig.online();
      var done = false;
      unawaited(rig.engine.sleep().then((_) => done = true));
      rig.disposeEngine();
      await tester.pump();
      expect(done, isTrue, reason: 'иначе он ждал бы ответа АТС, который закрытый движок уже не получит');
    });

    engineTest('после первого итога: таймеры сняты, запоздавшие итоги ничего не пишут', (tester, rig) async {
      final helper = rig.helper;
      final pending = rig.engine.connect(Rig.account, 'secret', keepTrying: true);
      helper.registration(_failed, code: 503);
      expect(await pending, const LinkStatus(LinkState.failed, LinkError.network));
      rig.disposeEngine();
      expect(helper.stops, 1);

      helper.confirmRegistration();
      helper.transport(_disconnected);
      await tester.pump(const Duration(minutes: 2));
      expect(helper.registers, 0);
    });

    engineTest('библиотека сообщила о сбое запуска уже после закрытия — ничего не ломается', (tester, rig) async {
      rig.helper.startError = StateError('не запустилась');
      LinkStatus? result;
      unawaited(rig.engine.connect(Rig.account, 'secret').then((status) => result = status));
      rig.disposeEngine();
      await tester.pump();
      expect(result, LinkStatus.offline, reason: 'ответ — «не на связи», а не запоздавший сбой запуска');
    });

    engineTest('во время очереди подписок: очередь остановлена', (tester, rig) async {
      await rig.online();
      rig.engine.watchPresence({'1001', '1002', '1003'});
      final helper = rig.helper;
      rig.disposeEngine();
      await tester.pump(const Duration(seconds: 5));
      expect(helper.subscriptions, hasLength(1));
      helper.notify(notifyAbout('1001', body: pidf(open: true)));
    });
  });
}

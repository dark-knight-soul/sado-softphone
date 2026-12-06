// Статусы номеров (SipPresence): очередь подписок с паузой, предел числа подписок и разбор уведомлений АТС.
// Сети нет: «отправку подписки» тест записывает сам, а время идёт только по команде `tester.pump(…)`.
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sado/core/models/contact.dart';
import 'package:sado/sip/real/sip_presence.dart';
import 'package:sip_ua/sip_ua.dart' as sip;

import '../support/sip/fake_sip.dart';

/// SipPresence и всё, что вокруг него: связь «есть/нет» и список отправленных подписок.
class _Bench {
  _Bench() {
    presence = SipPresence(
      statuses: statuses,
      ready: () => ready,
      send: (number) {
        if (failing.contains(number)) throw StateError('не отправилось');
        sent.add(number);
      },
    );
  }

  final statuses = ValueNotifier<Map<String, Presence>>(const {});
  late final SipPresence presence;
  bool ready = true;
  final sent = <String>[];
  final failing = <String>{};
}

const _gap = SipPresence.subscribeGap;

void _presenceTest(String name, Future<void> Function(WidgetTester tester, _Bench bench) body) {
  testWidgets(name, (tester) async {
    final bench = _Bench();
    try {
      await body(tester, bench);
    } finally {
      bench.presence.stopQueue();
    }
  });
}

void main() {
  group('очередь подписок', () {
    _presenceTest('первая подписка уходит сразу, остальные — по одной с паузой', (tester, bench) async {
      bench.presence.watch({'1001', '1002', '1003'});
      expect(bench.sent, ['1001']);

      await tester.pump(_gap - const Duration(milliseconds: 1));
      expect(bench.sent, ['1001'], reason: 'пачку запросов сервер перед АТС может принять за атаку');
      await tester.pump(const Duration(milliseconds: 1));
      expect(bench.sent, ['1001', '1002']);
      await tester.pump(_gap);
      expect(bench.sent, ['1001', '1002', '1003']);

      // Очередь кончилась — больше ничего не уходит.
      await tester.pump(_gap * 10);
      expect(bench.sent, hasLength(3));
    });

    _presenceTest('следим только за внутренними номерами', (tester, bench) async {
      bench.presence.watch({'1001', '+998901234567', 'reception', '5', '12345678', '77'});
      await tester.pump(_gap * 10);
      expect(bench.sent, ['1001', '77']);
    });

    _presenceTest('больше ${SipPresence.limit} подписок не держим', (tester, bench) async {
      bench.presence.watch({for (var i = 0; i < 100; i++) '${2000 + i}'});
      await tester.pump(_gap * 200);
      expect(bench.sent, hasLength(SipPresence.limit));
      expect(bench.sent.first, '2000');
      expect(bench.sent.last, '${2000 + SipPresence.limit - 1}');
    });

    _presenceTest('без регистрации на АТС подписки не уходят; появилась связь — уходят', (tester, bench) async {
      bench.ready = false;
      bench.presence.watch({'1001', '1002'});
      await tester.pump(_gap * 5);
      expect(bench.sent, isEmpty);

      bench.ready = true;
      bench.presence.subscribeMissing();
      await tester.pump(_gap);
      expect(bench.sent, ['1001', '1002']);
    });

    _presenceTest('связь пропала посреди очереди — очередь останавливается сама', (tester, bench) async {
      bench.presence.watch({'1001', '1002', '1003'});
      bench.ready = false;
      await tester.pump(_gap * 5);
      expect(bench.sent, ['1001']);
    });

    _presenceTest('повторная просьба следить за теми же номерами новых подписок не порождает', (tester, bench) async {
      bench.presence.watch({'1001', '1002'});
      await tester.pump(_gap * 3);
      bench.presence.watch({'1002', '1001'});
      bench.presence.subscribeMissing();
      await tester.pump(_gap * 3);
      expect(bench.sent, ['1001', '1002']);
    });

    _presenceTest('новый номер в списке: идущая очередь сама до него дойдёт, темп не сбивается', (tester, bench) async {
      bench.presence.watch({'1001', '1002'});
      bench.presence.watch({'1001', '1002', '1003'});
      expect(bench.sent, ['1001'], reason: 'вторая просьба не отправляет подписку вне очереди');
      await tester.pump(_gap);
      await tester.pump(_gap);
      expect(bench.sent, ['1001', '1002', '1003']);
    });

    _presenceTest('подписка не отправилась — очередь идёт дальше, а этот номер до переподключения не спрашиваем', (
      tester,
      bench,
    ) async {
      bench.failing.add('1001');
      bench.presence.watch({'1001', '1002'});
      await tester.pump(_gap * 5);
      expect(bench.sent, ['1002']);

      bench.failing.clear();
      bench.presence.subscribeMissing();
      await tester.pump(_gap * 5);
      expect(bench.sent, ['1002'], reason: 'иначе очередь спрашивала бы его без конца');

      // После пропажи связи всё оформляется заново — теперь и он.
      bench.presence.forget();
      bench.presence.subscribeMissing();
      await tester.pump(_gap * 5);
      expect(bench.sent, ['1002', '1001', '1002']);
    });

    _presenceTest('остановленная очередь продолжается со следующего номера', (tester, bench) async {
      bench.presence.watch({'1001', '1002', '1003'});
      bench.presence.stopQueue();
      await tester.pump(_gap * 5);
      expect(bench.sent, ['1001']);

      bench.presence.subscribeMissing();
      await tester.pump(_gap * 5);
      expect(bench.sent, ['1001', '1002', '1003']);
    });
  });

  group('уведомления АТС', () {
    _presenceTest('статус номера: свободен, говорит, не в сети', (tester, bench) async {
      bench.presence.watch({'1001', '1002', '1003'});
      bench.presence.onNotify(notifyAbout('1001', body: pidf(open: true)));
      bench.presence.onNotify(notifyAbout('1002', body: pidf(open: true, busy: true)));
      bench.presence.onNotify(notifyAbout('1003', body: pidf(open: false)));
      expect(bench.statuses.value, {'1001': Presence.free, '1002': Presence.busy, '1003': Presence.offline});

      bench.presence.onNotify(notifyAbout('1001', body: pidf(open: true, busy: true)));
      expect(bench.statuses.value['1001'], Presence.busy);
    });

    _presenceTest('тот же статус повторно слушателей не будит', (tester, bench) async {
      bench.presence.watch({'1001'});
      var changes = 0;
      bench.statuses.addListener(() => changes++);
      bench.presence.onNotify(notifyAbout('1001', body: pidf(open: true)));
      bench.presence.onNotify(notifyAbout('1001', body: pidf(open: true)));
      expect(changes, 1);
    });

    _presenceTest('название события может идти с параметрами и в любом регистре', (tester, bench) async {
      bench.presence.watch({'1001'});
      bench.presence.onNotify(notifyAbout('1001', event: 'Presence;id=7', body: pidf(open: true)));
      expect(bench.statuses.value, {'1001': Presence.free});
    });

    _presenceTest('тело уведомления не разобрать — статус больше не известен', (tester, bench) async {
      bench.presence.watch({'1001'});
      bench.presence.onNotify(notifyAbout('1001', body: pidf(open: true)));
      bench.presence.onNotify(notifyAbout('1001', body: 'что-то не то'));
      expect(bench.statuses.value, isEmpty);
    });

    _presenceTest('уведомление о номере, за которым не следим, пропускаем', (tester, bench) async {
      bench.presence.watch({'1001'});
      bench.presence.onNotify(notifyAbout('1009', body: pidf(open: true)));
      expect(bench.statuses.value, isEmpty);
    });

    _presenceTest('перестали следить — статус убран, запоздавшие уведомления о номере пропускаем', (
      tester,
      bench,
    ) async {
      bench.presence.watch({'1001', '1002'});
      bench.presence.onNotify(notifyAbout('1001', body: pidf(open: true)));
      bench.presence.onNotify(notifyAbout('1002', body: pidf(open: true)));

      bench.presence.watch({'1002'});
      expect(bench.statuses.value, {'1002': Presence.free});
      // Отписаться от одного номера библиотека не даёт — уведомления о нём ещё придут.
      bench.presence.onNotify(notifyAbout('1001', body: pidf(open: false)));
      expect(bench.statuses.value, {'1002': Presence.free});
    });

    _presenceTest('чужие уведомления (не о статусах) пропускаем', (tester, bench) async {
      bench.presence.watch({'1001'});
      bench.presence.onNotify(notifyAbout('1001', event: 'message-summary', body: pidf(open: true)));
      bench.presence.onNotify(notifyAbout('1001', event: 'dialog', body: pidf(open: true)));
      bench.presence.onNotify(notifyAbout('1001', event: '', body: pidf(open: true)));
      // Уведомление без запроса или без отправителя — тоже не наше.
      bench.presence.onNotify(sip.Notify());
      bench.presence.onNotify(notifyAbout(null, body: pidf(open: true)));
      expect(bench.statuses.value, isEmpty);
    });

    _presenceTest('АТС закрыла подписку — статус убран, после новой регистрации подписываемся снова', (
      tester,
      bench,
    ) async {
      bench.presence.watch({'1001', '1002'});
      await tester.pump(_gap * 3);
      bench.presence.onNotify(notifyAbout('1001', body: pidf(open: true)));
      bench.presence.onNotify(notifyAbout('1002', body: pidf(open: true)));

      bench.presence.onNotify(notifyAbout('1001', state: 'terminated;reason=timeout', body: pidf(open: true)));
      expect(bench.statuses.value, {'1002': Presence.free});

      bench.presence.subscribeMissing();
      await tester.pump(_gap * 3);
      expect(bench.sent, ['1001', '1002', '1001'], reason: 'заново подписываемся только на закрытую');
    });

    _presenceTest('закрытие подписки на номер, за которым не следим, ничего не ломает', (tester, bench) async {
      bench.presence.watch({'1001'});
      bench.presence.onNotify(notifyAbout('1001', body: pidf(open: true)));
      bench.presence.onNotify(notifyAbout('1009', state: 'Terminated'));
      expect(bench.statuses.value, {'1001': Presence.free});
    });

    _presenceTest('убрали номер из списка и вернули — его статус виден сразу, без новой подписки', (
      tester,
      bench,
    ) async {
      bench.presence.watch({'1001', '1002'});
      await tester.pump(_gap * 3);
      bench.presence.onNotify(notifyAbout('1001', body: pidf(open: true)));
      bench.presence.onNotify(notifyAbout('1002', body: pidf(open: true)));

      bench.presence.watch({'1002'});
      // Номера нет в списке, а подписка на него жива (отписаться от одного номера нельзя): уведомления идут.
      bench.presence.onNotify(notifyAbout('1001', body: pidf(open: true, busy: true)));
      expect(bench.statuses.value, {'1002': Presence.free});

      // Вернули — новой подписки не будет (а значит, и нового уведомления), статус нужен сразу.
      bench.presence.watch({'1001', '1002'});
      expect(bench.statuses.value, {'1001': Presence.busy, '1002': Presence.free});
      await tester.pump(_gap * 3);
      expect(bench.sent, ['1001', '1002']);
    });

    _presenceTest('после переподключения закрытие прежней подписки не стирает статус, который ведёт новая', (
      tester,
      bench,
    ) async {
      bench.presence.watch({'1001'});
      bench.presence.onNotify(notifyAbout('1001', callId: 'old', body: pidf(open: true)));

      // Связь пропала и вернулась: подписываемся заново, у новой подписки свой диалог (свой Call-ID).
      // Прежнюю библиотека не завершила, а завершить её сами мы не можем.
      bench.presence.forget();
      bench.presence.subscribeMissing();
      await tester.pump(_gap);
      expect(bench.sent, ['1001', '1001']);
      bench.presence.onNotify(notifyAbout('1001', callId: 'new', body: pidf(open: true, busy: true)));
      expect(bench.statuses.value, {'1001': Presence.busy});

      // Прежняя подписка закрылась, ничего не прислав после переподключения.
      bench.presence.onNotify(notifyAbout('1001', callId: 'old', state: 'terminated;reason=timeout'));
      expect(bench.statuses.value, {'1001': Presence.busy});

      // Прежняя ожила (её продление ушло уже по новому соединению), прислала статус и закрылась — новая жива.
      bench.presence.onNotify(notifyAbout('1001', callId: 'old', body: pidf(open: true, busy: true)));
      bench.presence.onNotify(notifyAbout('1001', callId: 'old', state: 'terminated;reason=timeout'));
      expect(bench.statuses.value, {'1001': Presence.busy});
      bench.presence.subscribeMissing();
      await tester.pump(_gap * 3);
      expect(bench.sent, ['1001', '1001'], reason: 'новая подписка жива — третья не нужна');

      // Закрылась и новая — статус больше не известен, подписываемся снова.
      bench.presence.onNotify(notifyAbout('1001', callId: 'new', state: 'terminated;reason=timeout'));
      expect(bench.statuses.value, isEmpty);
      bench.presence.subscribeMissing();
      await tester.pump(_gap * 3);
      expect(bench.sent, ['1001', '1001', '1001']);
    });
  });

  group('связь пропала', () {
    _presenceTest('статусы забываются, очередь останавливается; после регистрации всё оформляется заново', (
      tester,
      bench,
    ) async {
      bench.presence.watch({'1001', '1002', '1003'});
      await tester.pump(_gap);
      bench.presence.onNotify(notifyAbout('1001', body: pidf(open: true)));
      expect(bench.sent, ['1001', '1002']);

      bench.presence.forget();
      expect(bench.statuses.value, isEmpty);
      await tester.pump(_gap * 5);
      expect(bench.sent, ['1001', '1002'], reason: 'без связи очередь стоит');

      bench.presence.subscribeMissing();
      await tester.pump(_gap * 5);
      expect(bench.sent, ['1001', '1002', '1001', '1002', '1003']);
    });

    _presenceTest('если статусов не было, слушателей зря не будим', (tester, bench) async {
      var changes = 0;
      bench.statuses.addListener(() => changes++);
      bench.presence.forget();
      bench.presence.forget();
      expect(changes, 0);
    });
  });
}

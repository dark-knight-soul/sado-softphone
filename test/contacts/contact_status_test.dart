// Статусы контактов: разбор уведомления АТС и показ в списке контактов.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sado/core/models/contact.dart';
import 'package:sado/features/contacts/ui/widgets/contact_row.dart';
import 'package:sado/sip/real/pidf.dart';

import '../support/actions.dart';
import '../support/pump_app.dart';
import '../support/spy_engine.dart';
import '../support/widget_host.dart';

/// Тело уведомления в том виде, как его присылает Asterisk (снято со стенда).
String _asterisk(String note, String basic) =>
    '''<?xml version="1.0" encoding="UTF-8"?>
<presence entity="sip:1002@pbx.example.com" xmlns="urn:ietf:params:xml:ns:pidf" xmlns:dm="urn:ietf:params:xml:ns:pidf:data-model" xmlns:rpid="urn:ietf:params:xml:ns:pidf:rpid">
 <note>$note</note>
 <tuple id="1002">
  <status>
   <basic>$basic</basic>
  </status>
  <contact priority="1">sip:1003@pbx.example.com</contact>
 </tuple>
 <dm:person />
</presence>''';

String _contacts() => jsonEncode([
  {'name': 'Азиз Каримов', 'number': '1002'},
  {'name': 'Склад', 'number': '1010'},
  {'name': 'Поставщик', 'number': '+998901234567'},
]);

void main() {
  test('подозрительно большое или нарочно запутанное уведомление приложение не подвешивает', () {
    // Раньше на 64 КБ таких «<note» уходило около шести секунд.
    final evil = '<basic>open</basic>${'<note' * 3200}';
    expect(evil.length, lessThan(maxPidfLength));
    final watch = Stopwatch()..start();
    expect(presenceFromPidf(evil), Presence.free);
    expect(presenceFromPidf('<basic>open</basic>${'<note' * 200000}'), isNull, reason: 'такое большое не разбираем');
    expect(watch.elapsedMilliseconds, lessThan(200));
  });

  test('разбор статуса: свободен, говорит, не в сети', () {
    expect(presenceFromPidf(_asterisk('Ready', 'open')), Presence.free);
    expect(presenceFromPidf(_asterisk('On the phone', 'open')), Presence.busy);
    expect(presenceFromPidf(_asterisk('Ringing', 'open')), Presence.busy);
    expect(presenceFromPidf(_asterisk('On hold', 'open')), Presence.busy);
    expect(presenceFromPidf(_asterisk('Unavailable', 'closed')), Presence.offline);
  });

  test('разбор статуса: значки занятости из RFC 4480 и тело с приставками', () {
    const body =
        '<pidf:presence xmlns:pidf="urn:ietf:params:xml:ns:pidf"><pidf:tuple id="a"><pidf:status>'
        '<pidf:basic>open</pidf:basic></pidf:status></pidf:tuple>'
        '<dm:person><rpid:activities><rpid:on-the-phone/></rpid:activities></dm:person></pidf:presence>';
    expect(presenceFromPidf(body), Presence.busy);
    expect(presenceFromPidf(body.replaceAll('<rpid:on-the-phone/>', '<rpid:busy />')), Presence.busy);
    expect(presenceFromPidf(body.replaceAll('<rpid:on-the-phone/>', '')), Presence.free);
  });

  test('разбор статуса: непонятное тело статуса не даёт', () {
    expect(presenceFromPidf(null), isNull);
    expect(presenceFromPidf(''), isNull);
    expect(presenceFromPidf('<presence></presence>'), isNull);
    expect(presenceFromPidf('not xml at all'), isNull);
  });

  test('следим только за короткими номерами из цифр', () {
    expect(isExtensionLike('1002'), isTrue);
    expect(isExtensionLike('22'), isTrue);
    expect(isExtensionLike('+998901234567'), isFalse);
    expect(isExtensionLike('901234567'), isFalse);
    expect(isExtensionLike('reception'), isFalse);
    expect(isExtensionLike('*43'), isFalse);
    expect(isExtensionLike(''), isFalse);
  });

  testWidgets('список контактов показывает статус от АТС и обновляет его', (tester) async {
    final engine = SpyEngine();
    await pumpApp(
      tester,
      saved: {...realAccount, 'contacts': _contacts()},
      savedPassword: 'secret',
      engine: (_) => engine,
    );
    await tester.tap(find.byKey(tabKey(AppTab.contacts)));
    await tester.pumpAndSettle();

    // За статусами просим следить по всем своим контактам; какие из них годятся, решает движок.
    expect(engine.watchedNumbers, {'1002', '1010', '+998901234567'});
    // Пока АТС ничего не сообщила — под именем просто номер.
    expect(find.text('1002'), findsOneWidget);

    engine.presenceState.value = {'1002': Presence.busy, '1010': Presence.free};
    await tester.pump();
    expect(find.text('разговаривает · 1002'), findsOneWidget);
    expect(find.text('свободен · 1010'), findsOneWidget);

    engine.presenceState.value = {'1002': Presence.offline};
    await tester.pump();
    expect(find.text('не в сети · 1002'), findsOneWidget);
    expect(find.text('1010'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('номер под статусом записан так же, как без статуса: «90 123 45 67», а не слитно', (tester) async {
    const contact = Contact(name: 'Поставщик', number: '901234567');
    await pumpWidgetIn(tester, ContactRow(contact: contact, onCall: () {}));
    expect(find.text('90 123 45 67'), findsOneWidget);
    await pumpWidgetIn(tester, ContactRow(contact: contact, presence: Presence.free, onCall: () {}));
    expect(find.text('свободен · 90 123 45 67'), findsOneWidget);
  });

  testWidgets('новый контакт сразу попадает под наблюдение', (tester) async {
    final engine = SpyEngine();
    await pumpApp(
      tester,
      saved: {...realAccount, 'contacts': _contacts()},
      savedPassword: 'secret',
      engine: (_) => engine,
    );
    await tester.tap(find.byKey(tabKey(AppTab.contacts)));
    await tester.pumpAndSettle();
    expect(engine.watchedNumbers, isNot(contains('1020')));

    await tester.tap(find.byKey(const Key('contacts.add')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('contact.name')), 'Бухгалтерия');
    await tester.enterText(find.byKey(const Key('contact.number')), '1020');
    await tester.tap(find.byKey(const Key('contact.save')));
    await tester.pumpAndSettle();

    expect(engine.watchedNumbers, contains('1020'));
  });
}

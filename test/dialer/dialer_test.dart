// Экран набора: строка связи, клавиши, звонок и повтор последнего номера.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sado/core/models/contact.dart';
import 'package:sado/core/theme/sado_style.dart';
import 'package:sado/features/calls/state/call_controller.dart';
import 'package:sado/features/calls/ui/widgets/dtmf_pad.dart';
import 'package:sado/features/contacts/state/directory_client.dart';
import 'package:sado/platform/phone_book.dart';
import 'package:sado/platform/phone_book_provider.dart';
import 'package:sado/session/session_controller.dart';
import 'package:sado/sip/models/link_status.dart';

import '../support/actions.dart';
import '../support/fakes.dart';
import '../support/pump_app.dart';
import '../support/widget_host.dart';

void main() {
  testWidgets('нет связи с АТС: строка состояния говорит об этом честно', (tester) async {
    await pumpApp(
      tester,
      saved: realAccount,
      savedPassword: 'secret',
      engine: (_) => FixedLinkEngine(const LinkStatus(LinkState.failed, LinkError.network)),
    );
    expect(find.text('1003 · нет связи'), findsOneWidget);
    expect(find.text('1003 · на связи'), findsNothing);
  });

  testWidgets('набор: цифры, стирание, звонок, удержание, донабор и завершение', (tester) async {
    await pumpApp(tester, saved: realAccount, savedPassword: 'secret');

    for (final d in '901234567'.split('')) {
      await tester.tap(find.byKey(Key('key.$d')));
    }
    await tester.pump();
    expect(tester.widget<Text>(find.byKey(const Key('dialer.number'))).data, '90 123 45 67');

    await tester.tap(find.byKey(const Key('dialer.backspace')));
    await tester.pump();
    expect(tester.widget<Text>(find.byKey(const Key('dialer.number'))).data, '90123456');

    await tester.tap(find.byKey(const Key('dialer.call')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Вызов…'), findsOneWidget);

    // Имитация «отвечает» — появляется таймер разговора.
    await waitForDemoAnswer(tester);
    expect(find.text('Вызов…'), findsNothing);
    expect(find.textContaining(RegExp(r'^\d\d:\d\d$')), findsOneWidget);

    await tester.tap(find.byKey(const Key('call.hold')));
    await tester.pump();
    expect(find.text('На удержании'), findsOneWidget);

    await tester.tap(find.byKey(const Key('call.keypad')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('dtmf.1')));
    await tester.tap(find.byKey(const Key('dtmf.#')));
    await tester.pump();
    expect(tester.widget<Text>(find.byKey(const Key('call.tones'))).data, '1#');
    await tester.tap(find.byKey(const Key('call.keypadClose')));
    await tester.pump();

    await tester.tap(find.byKey(const Key('call.hangup')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('call.hangup')), findsNothing);
    expect(find.text('1003 · на связи'), findsOneWidget);
  });

  testWidgets('набор: кнопка вызова при пустом поле подставляет последний номер, второе нажатие звонит', (
    tester,
  ) async {
    await pumpApp(tester, saved: realAccount, savedPassword: 'secret');
    // Раньше не звонили — подставлять нечего, кнопка ничего не делает.
    await tester.tap(find.byKey(const Key('dialer.call')));
    await tester.pump();
    expect(tester.widget<Text>(find.byKey(const Key('dialer.number'))).data, '');

    await callAndAnswer(tester, '1002');
    await tester.tap(find.byKey(const Key('call.hangup')));
    await tester.pumpAndSettle();
    // После вызова поле набора уже пустое — стирать нечего.
    expect(tester.widget<Text>(find.byKey(const Key('dialer.number'))).data, '');

    await tester.tap(find.byKey(const Key('dialer.call')));
    await tester.pump();
    expect(tester.widget<Text>(find.byKey(const Key('dialer.number'))).data, '1002');
    expect(find.byKey(const Key('call.hangup')), findsNothing);

    await tester.tap(find.byKey(const Key('dialer.call')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Вызов…'), findsOneWidget);
    await tester.tap(find.byKey(const Key('call.hangup')));
    await tester.pumpAndSettle();
  });

  testWidgets('озвучка: пока поле пустое и есть последний номер, «Позвонить» подсказывает, что подставит его', (
    tester,
  ) async {
    await pumpApp(tester, saved: realAccount, savedPassword: 'secret');
    // Описание для озвучки — у нажимаемого места внутри кнопки (у широкой кнопки ключ стоит на её рамке).
    final button = find.descendant(of: find.byKey(const Key('dialer.call')), matching: find.byType(InkWell));
    String? hint() => tester.getSemantics(button).hintOverrides?.onTapHint;
    // Раньше не звонили — нажатие ничего не подставит, подсказки нет.
    expect(hint(), isNull);

    // Звонок начали не с набора (например, из истории): подсказка появляется и без нажатий на наборе.
    final calls = containerOf(tester).read(callProvider.notifier);
    calls.dial('1002');
    await tester.pump(const Duration(milliseconds: 300));
    calls.hangUp();
    await tester.pumpAndSettle();
    expect(hint(), 'Подставить последний номер');

    // Номер подставлен — дальше «Позвонить» звонит, подсказка не нужна.
    await tester.tap(find.byKey(const Key('dialer.call')));
    await tester.pump();
    expect(tester.widget<Text>(find.byKey(const Key('dialer.number'))).data, '1002');
    expect(hint(), isNull);
  });

  testWidgets('вышли и вошли другим номером: кнопка вызова не подставляет номер, набранный прежним человеком', (
    tester,
  ) async {
    await pumpApp(tester, saved: realAccount, savedPassword: 'secret');
    await callAndAnswer(tester, '1002');
    await tester.tap(find.byKey(const Key('call.hangup')));
    await tester.pumpAndSettle();

    final session = containerOf(tester).read(sessionProvider.notifier);
    await session.signOut();
    await tester.pumpAndSettle();
    await session.signIn(server: 'sado.test', number: '1004', password: 'secret2');
    await tester.pumpAndSettle();
    expect(find.text('1004 · на связи'), findsOneWidget);

    await tester.tap(find.byKey(const Key('dialer.call')));
    await tester.pump();
    expect(tester.widget<Text>(find.byKey(const Key('dialer.number'))).data, '', reason: 'чужой номер не подставлен');
    expect(containerOf(tester).read(callProvider.notifier).lastDialed, isNull);
    expect(find.byKey(const Key('call.hangup')), findsNothing);
  });

  testWidgets('«Материал»: «Новый контакт» не предлагается для коллеги из справочника и контакта телефона', (
    tester,
  ) async {
    final directory = jsonEncode({
      'self': '1003',
      'entries': [
        {'number': '1001', 'name': 'Анна Ким', 'department': 'Продажи'},
      ],
    });
    await pumpApp(
      tester,
      saved: {
        ...realAccount,
        'style': 'material',
        'phoneContacts': true,
        'contacts': jsonEncode([
          {'name': 'Свой', 'number': '1002'},
        ]),
      },
      savedPassword: 'secret',
      directory: FakeDirectory(reply: DirectoryLoaded(directory, '"v1"')),
      overrides: [
        phoneBookProvider.overrideWithValue(_PhoneBook([const Contact(name: 'Таня', number: '55-55')])),
      ],
    );
    await tester.tap(find.byKey(tabKey(AppTab.dial)));
    await tester.pumpAndSettle();
    final save = find.byKey(const Key('dialer.saveContact'));

    Future<void> dial(String digits) async {
      // Долгое нажатие «стереть» убирает весь прежний номер (пока номера нет, кнопки не видно).
      if (tester.widget<Text>(find.byKey(const Key('dialer.number'))).data!.isNotEmpty) {
        await tester.longPress(find.byKey(const Key('dialer.backspace')));
      }
      for (final d in digits.split('')) {
        await tester.tap(find.byKey(Key('key.$d')));
      }
      await tester.pumpAndSettle();
    }

    // Незнакомый номер — предлагаем сохранить.
    await dial('777');
    expect(save, findsOneWidget);
    // Свой контакт, коллега из справочника, контакт телефона (записан с дефисом) — уже знакомы, как в истории.
    for (final known in ['1002', '1001', '5555']) {
      await dial(known);
      expect(save, findsNothing, reason: known);
    }
  });

  testWidgets('донабор: длинная строка тонов показывает последние нажатые цифры, короткая — посередине', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Future<void> show(String tones) => pumpWidgetIn(
      tester,
      Builder(
        builder: (context) =>
            DtmfPad(palette: SadoStyle.of(context).palette.call, tones: tones, onKey: (_) {}, onClose: () {}),
      ),
    );

    await show('1234567890' * 4);
    final box = tester.getRect(find.byKey(const Key('call.tonesBox')));
    final text = tester.getRect(find.byKey(const Key('call.tones')));
    expect(text.width, greaterThan(box.width), reason: 'строка длиннее места');
    expect(text.right, moreOrLessEquals(box.right), reason: 'конец строки на виду');
    expect(text.left, lessThan(box.left), reason: 'начало ушло за левый край');
    expect(tester.takeException(), isNull);

    await show('12#');
    final short = tester.getRect(find.byKey(const Key('call.tones')));
    expect(short.center.dx, moreOrLessEquals(195, epsilon: 2), reason: 'короткая строка посередине');
  });
}

/// Адресная книга телефона из памяти: разрешение уже дано.
class _PhoneBook extends PhoneBook {
  _PhoneBook(this.items);

  final List<Contact> items;

  @override
  Future<bool> granted() async => true;

  @override
  Future<bool> request() async => true;

  @override
  Future<List<Contact>> list() async => items;
}

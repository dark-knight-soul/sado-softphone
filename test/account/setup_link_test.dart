import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sado/core/l10n/strings.dart';
import 'package:sado/core/models/account.dart';
import 'package:sado/core/models/push_info.dart';
import 'package:sado/features/account/state/setup_link.dart';
import 'package:sado/features/account/state/setup_request_controller.dart';
import 'package:sado/platform/phone_links.dart';
import 'package:sado/session/session_controller.dart';
import 'package:sado/sip/demo_engine.dart';
import 'package:sado/sip/dial_target.dart';
import 'package:sado/sip/models/link_status.dart';

import '../support/fakes.dart';
import '../support/pump_app.dart';

/// Текст в поле формы входа.
String _field(WidgetTester tester, String key) => tester.widget<TextFormField>(find.byKey(Key(key))).controller!.text;

/// Что приложение записало в буфер обмена (см. [_mockClipboard]).
final _clipboardWrites = <String>[];

/// Подменяет буфер обмена: Clipboard.getData вернёт [text] (null — буфер пуст).
void _mockClipboard(WidgetTester tester, String? text) {
  _clipboardWrites.clear();
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'Clipboard.getData') return text == null ? null : {'text': text};
    if (call.method == 'Clipboard.setData') _clipboardWrites.add((call.arguments as Map)['text'] as String);
    return null;
  });
  addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
}

const _full = 'sado://login?server=wss%3A%2F%2Fpbx.example.com%3A8089%2Fws&number=1004&password=p%2Bss%20w%25rd';

/// Движок, у которого подключение ждёт, пока тест откроет [gate]: так видно, что происходит во время входа.
/// [result] — чем кончится вход (null — как у обычной имитации: «на связи»).
class _GatedEngine extends DemoEngine {
  _GatedEngine(this.gate, [this.result]);

  final Completer<void> gate;
  final LinkStatus? result;

  @override
  Future<LinkStatus> connect(Account account, String password, {bool keepTrying = false, PushInfo? push}) async {
    await gate.future;
    final fixed = result;
    if (fixed == null) return super.connect(account, password, keepTrying: keepTrying, push: push);
    linkState.value = fixed;
    return fixed;
  }
}

/// Движок, который отклоняет каждый вход («неверный номер или пароль»), но не раньше, чем тест откроет [gate].
/// Ворота у каждой попытки свои: тест ставит новые перед следующим «Войти».
class _RefusingEngine extends DemoEngine {
  Completer<void> gate = Completer<void>();

  @override
  Future<LinkStatus> connect(Account account, String password, {bool keepTrying = false, PushInfo? push}) async {
    await gate.future;
    const refused = LinkStatus(LinkState.failed, LinkError.auth);
    linkState.value = refused;
    return refused;
  }
}

/// Заполняет форму и нажимает «Войти»; вход остаётся «в пути», пока тест не откроет ворота движка.
Future<void> _startSignIn(WidgetTester tester) async {
  await tester.enterText(find.byKey(const Key('login.server')), 'sado.test');
  await tester.enterText(find.byKey(const Key('login.number')), '1003');
  await tester.enterText(find.byKey(const Key('login.password')), 'typed');
  await tester.tap(find.byKey(const Key('login.submit')));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  group('parseSetupLink', () {
    test('минимальная ссылка: сервер и номер', () {
      final link = parseSetupLink('sado://login?server=pbx.example.com&number=1003')!;
      expect(link.server, 'pbx.example.com');
      expect(link.number, '1003');
      expect(link.password, isNull);
    });

    test('с паролем и полным адресом wss://, значения раскодированы', () {
      final link = parseSetupLink(_full)!;
      expect(link.server, 'wss://pbx.example.com:8089/ws');
      expect(link.number, '1004');
      // «+» остаётся плюсом, %20 — пробел, %25 — знак процента.
      expect(link.password, 'p+ss w%rd');
    });

    test('регистр схемы и имени не важен, лишние параметры не мешают', () {
      final link = parseSetupLink('SADO://Login?x=1&server=WSS://pbx.test&number=7&utm=qr')!;
      expect(link.server, 'wss://pbx.test');
      expect(link.number, '7');
    });

    test('имя сервера с портом и путём, ws:// тоже допустим', () {
      expect(parseSetupLink('sado://login?server=pbx.test:8089/ws&number=1')!.server, 'pbx.test:8089/ws');
      expect(parseSetupLink('sado://login?server=ws://192.0.2.10:8080/ws&number=1')!.server, 'ws://192.0.2.10:8080/ws');
    });

    test('без сервера или номера ссылка недействительна', () {
      expect(parseSetupLink('sado://login?number=1003'), isNull);
      expect(parseSetupLink('sado://login?server=pbx.test'), isNull);
      expect(parseSetupLink('sado://login?server=&number=1003'), isNull);
      expect(parseSetupLink('sado://login?server=%20%20&number=1003'), isNull);
      expect(parseSetupLink('sado://login'), isNull);
    });

    test('чужая схема или чужое имя — не наша ссылка', () {
      expect(parseSetupLink('https://login?server=pbx.test&number=1'), isNull);
      expect(parseSetupLink('sado://dial?server=pbx.test&number=1'), isNull);
      expect(parseSetupLink('sado:login?server=pbx.test&number=1'), isNull);
      expect(parseSetupLink(''), isNull);
      expect(parseSetupLink('просто текст'), isNull);
    });

    test('адрес, который показывает одно имя сервера, а ведёт на другое, отвергается', () {
      for (final server in [
        'wss://pbx.example.com@evil.test/ws',
        r'wss://pbx.example.com\@evil.test/ws',
        r'pbx.example.com\evil.test',
        'pbx.example.com@evil.test',
        'pbx.example.com:443@evil.test',
        'wss://evil.test?pbx.example.com/ws',
        'wss://evil.test#pbx.example.com',
        'wss://user:pass@evil.test/ws',
        'wss://pbx%2eexample.com/ws',
        'wss://рbx.example.com/ws', // первая буква — русская
      ]) {
        final raw = 'sado://login?server=${Uri.encodeComponent(server)}&number=1';
        expect(parseSetupLink(raw), isNull, reason: server);
      }
    });

    test('сервер с другой схемой отвергается', () {
      for (final server in [
        'http://pbx.test',
        'https://pbx.test',
        'javascript:alert(1)',
        'file:///etc/passwd',
        'wss://',
        'ws:///ws',
        '/ws',
      ]) {
        final raw = 'sado://login?server=${Uri.encodeComponent(server)}&number=1';
        expect(parseSetupLink(raw), isNull, reason: server);
      }
    });

    test('слишком длинные значения отвергаются', () {
      final server = 'a' * 201;
      expect(parseSetupLink('sado://login?server=$server&number=1'), isNull);
      expect(parseSetupLink('sado://login?server=${'a' * 200}&number=1'), isNotNull);
      expect(parseSetupLink('sado://login?server=pbx.test&number=${'1' * 33}'), isNull);
      expect(parseSetupLink('sado://login?server=pbx.test&number=${'1' * 32}'), isNotNull);
      expect(parseSetupLink('sado://login?server=pbx.test&number=1&password=${'p' * 129}'), isNull);
      expect(parseSetupLink('sado://login?server=pbx.test&number=1&password=${'p' * 128}'), isNotNull);
      // Вся ссылка длиннее 1000 знаков — даже не разбираем.
      expect(parseSetupLink('sado://login?server=pbx.test&number=1&x=${'y' * 1000}'), isNull);
    });

    test('управляющие знаки и пробелы отвергаются', () {
      expect(parseSetupLink('sado://login?server=pbx.test%0Aevil&number=1'), isNull);
      expect(parseSetupLink('sado://login?server=pbx%20test&number=1'), isNull);
      expect(parseSetupLink('sado://login?server=pbx.test&number=1&password=a%00b'), isNull);
      expect(parseSetupLink('sado://login?server=pbx.test&number=1&password=a%0Db'), isNull);
      // Испорченное %-кодирование и повтор поля — тоже мимо.
      expect(parseSetupLink('sado://login?server=pbx.test&number=1&password=%E0%A4'), isNull);
      expect(parseSetupLink('sado://login?server=a.test&server=b.test&number=1'), isNull);
    });

    test('номер очищается так же, как при наборе', () {
      const raw = '100@evil.example;x=1';
      final link = parseSetupLink('sado://login?server=pbx.test&number=${Uri.encodeComponent(raw)}')!;
      expect(link.number, dialTarget(raw));
      expect(parseSetupLink('sado://login?server=pbx.test&number=%3C%3E'), isNull, reason: 'после очистки пусто');
    });

    test('пароль не печатается вместе с объектом', () {
      expect(parseSetupLink(_full).toString(), isNot(contains('p+ss')));
    });
  });

  testWidgets('ссылка при запуске без входа заполняет форму, но не входит', (tester) async {
    await pumpApp(tester, saved: {'lang': 'ru'}, keeper: RecordingKeeper()..pendingSetup = _full);
    expect(_field(tester, 'login.server'), 'wss://pbx.example.com:8089/ws');
    expect(_field(tester, 'login.number'), '1004');
    expect(_field(tester, 'login.password'), 'p+ss w%rd');
    expect(find.byKey(const Key('login.fromLink')), findsOneWidget);
    expect(find.text('Данные получены по ссылке. Проверьте адрес сервера и нажмите «Войти».'), findsOneWidget);
    expect(find.byKey(const Key('login.insecure')), findsNothing);
    // Вход не выполнен: кнопка на месте, учётной записи нет, запрос стёрт.
    expect(find.byKey(const Key('login.submit')), findsOneWidget);
    expect(containerOf(tester).read(sessionProvider), isNull);
    expect(containerOf(tester).read(setupRequestProvider), isNull);
  });

  testWidgets('после ссылки видно, куда приложение подключится на самом деле', (tester) async {
    final keeper = (await pumpApp(tester, saved: {'lang': 'ru'})).keeper;
    String? host() {
      final found = find.byKey(const Key('login.fromLink.host'));
      return found.evaluate().isEmpty ? null : tester.widget<Text>(found).data;
    }

    final long = 'pbx.example.com.${'a' * 60}.evil.test';
    keeper.onSetupRequest.emit(
      'sado://login?server=${Uri.encodeComponent('wss://$long:8089/pbx.example.com/ws')}&number=1',
    );
    await tester.pumpAndSettle();
    expect(host(), 'Сервер: $long:8089');

    // Адрес поправили руками — подпись говорит уже о новом, а о негодном не говорит ничего.
    await tester.enterText(find.byKey(const Key('login.server')), 'pbx.test');
    await tester.pump();
    expect(host(), 'Сервер: pbx.test');
    await tester.enterText(find.byKey(const Key('login.server')), 'pbx.test@evil.test');
    await tester.pump();
    expect(host(), isNull);
  });

  testWidgets('негодный адрес, набранный руками, не принимается', (tester) async {
    await pumpApp(tester, saved: {'lang': 'ru'});
    await tester.enterText(find.byKey(const Key('login.server')), r'pbx.example.com\@evil.test');
    await tester.enterText(find.byKey(const Key('login.number')), '1003');
    await tester.enterText(find.byKey(const Key('login.password')), 'x');
    await tester.tap(find.byKey(const Key('login.submit')));
    await tester.pumpAndSettle();
    expect(find.text('Неверный адрес сервера'), findsOneWidget);
    expect(containerOf(tester).read(sessionProvider), isNull);

    // Схема большими буквами — тот же адрес: дальше он идёт строчными.
    await tester.enterText(find.byKey(const Key('login.server')), ' WSS://pbx.test/ws ');
    await tester.tap(find.byKey(const Key('login.submit')));
    await tester.pumpAndSettle();
    expect(containerOf(tester).read(sessionProvider)?.server, 'wss://pbx.test/ws');
  });

  testWidgets('открытый пароль прячется, когда приложение свернули, и не попадает на снимки экрана', (tester) async {
    final keeper = (await pumpApp(tester, saved: {'lang': 'ru'})).keeper;
    Iterable<String> asked() => keeper.log.where((e) => e.startsWith('capture hidden'));
    bool hidden() => tester
        .widget<EditableText>(
          find.descendant(of: find.byKey(const Key('login.password')), matching: find.byType(EditableText)),
        )
        .obscureText;
    final eye = find.descendant(of: find.byKey(const Key('login.password')), matching: find.byType(IconButton));
    expect(asked(), isEmpty);
    await tester.tap(eye);
    await tester.pump();
    expect(hidden(), isFalse);
    expect(asked(), ['capture hidden: true']);

    for (final state in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump();
    expect(hidden(), isTrue);
    expect(asked(), ['capture hidden: true'], reason: 'пока окно не вернулось, защиту не снимаем');
    for (final state in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump();
    expect(hidden(), isTrue);
    expect(asked(), ['capture hidden: true', 'capture hidden: false']);
  });

  testWidgets('ссылка при открытом экране входа заполняет форму', (tester) async {
    final keeper = (await pumpApp(tester, saved: {'lang': 'ru'})).keeper;
    expect(find.byKey(const Key('login.fromLink')), findsNothing);
    keeper.onSetupRequest.emit('sado://login?server=pbx.test&number=1005');
    await tester.pumpAndSettle();
    expect(_field(tester, 'login.server'), 'pbx.test');
    expect(_field(tester, 'login.number'), '1005');
    expect(_field(tester, 'login.password'), '');
    expect(find.byKey(const Key('login.fromLink')), findsOneWidget);
    expect(find.byKey(const Key('login.submit')), findsOneWidget);
    expect(containerOf(tester).read(sessionProvider), isNull);
    expect(containerOf(tester).read(setupRequestProvider), isNull);
  });

  testWidgets('подсказку «данные из ссылки» озвучка произносит сама («живая область»), отдельно от полей', (
    tester,
  ) async {
    final keeper = (await pumpApp(tester, saved: {'lang': 'ru'})).keeper;
    keeper.onSetupRequest.emit('sado://login?server=pbx.test&number=1005');
    await tester.pumpAndSettle();
    final text = tester.widget<Text>(find.byKey(const Key('login.fromLink'))).data!;
    // Вместе с просьбой проверить адрес звучит и само имя сервера.
    expect(
      tester.getSemantics(find.byKey(const Key('login.fromLink'))),
      isSemantics(label: 'Сервер: pbx.test\n$text', isLiveRegion: true),
    );
    // Адрес правят — прежнее имя сервера подсказка больше не называет.
    await tester.enterText(find.byKey(const Key('login.server')), 'pbx2.test');
    await tester.pump();
    expect(tester.getSemantics(find.byKey(const Key('login.fromLink'))), isSemantics(label: text, isLiveRegion: true));
  });

  // Две живые области подряд — ошибка входа и «данные из ссылки». Без своих ключей Flutter, убрав ошибку, отдавал
  // её узел подсказке: номер узла подсказки менялся, а узел ошибки начинал читать её текст — лишние объявления.
  testWidgets('повторный «Войти»: ошибка и «данные из ссылки» остаются своими узлами озвучки', (tester) async {
    final semantics = tester.ensureSemantics();
    final engine = _RefusingEngine();
    final keeper = (await pumpApp(tester, saved: {'lang': 'ru'}, engine: (_) => engine)).keeper;
    keeper.onSetupRequest.emit('sado://login?server=pbx.test&number=1005&password=x');
    await tester.pumpAndSettle();
    int id(String key) => tester.getSemantics(find.byKey(Key(key))).id;
    // Тексты всех узлов озвучки с номером [node] (их ноль или один).
    List<String> labels(int node) => [
      for (final n in find.semantics.byPredicate((n) => n.id == node).evaluate()) n.label,
    ];

    // Первая попытка: отказ, под полями ошибка, ниже — подсказка про ссылку.
    await tester.tap(find.byKey(const Key('login.submit')));
    await tester.pump();
    engine.gate.complete();
    await tester.pumpAndSettle();
    final error = id('login.error');
    final errorText = tester.widget<Text>(find.byKey(const Key('login.error'))).data!;
    final link = id('login.fromLink');

    // Вторая попытка в пути: ошибка пропала, подсказка — тот же узел, а узел ошибки чужой текст не читает.
    engine.gate = Completer<void>();
    await tester.tap(find.byKey(const Key('login.submit')));
    await tester.pump();
    expect(find.byKey(const Key('login.error')), findsNothing);
    expect(id('login.fromLink'), link);
    expect(labels(error), everyElement(errorText));

    // Снова отказ: ошибка вернулась, подсказка всё тот же узел.
    engine.gate.complete();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('login.error')), findsOneWidget);
    expect(id('login.fromLink'), link);
    expect(labels(error), everyElement(errorText));
    semantics.dispose();
  });

  test('ответ сканера: понятный разбирается, непонятный считается «сканера нет»', () {
    expect(QrScan.fromMap({'status': 'ok', 'text': 'abc'}).status, QrScanStatus.ok);
    expect(QrScan.fromMap({'status': 'ok', 'text': 'abc'}).text, 'abc');
    // «Прочитано», но текста нет — считаем, что человек ничего не отсканировал.
    expect(QrScan.fromMap({'status': 'ok', 'text': ''}).status, QrScanStatus.cancelled);
    expect(QrScan.fromMap({'status': 'ok'}).status, QrScanStatus.cancelled);
    expect(QrScan.fromMap({'status': 'cancelled'}).status, QrScanStatus.cancelled);
    expect(QrScan.fromMap({'status': 'denied'}).status, QrScanStatus.denied);
    expect(QrScan.fromMap(null).status, QrScanStatus.unavailable);
    expect(QrScan.fromMap('ok').status, QrScanStatus.unavailable);
    expect(QrScan.fromMap({'status': 'что-то новое'}).status, QrScanStatus.unavailable);
  });

  Future<void> scan(WidgetTester tester, RecordingKeeper keeper, QrScan answer) async {
    keeper.scanAnswer = answer;
    await tester.ensureVisible(find.byKey(const Key('login.qr')));
    await tester.tap(find.byKey(const Key('login.qr')));
    await tester.pumpAndSettle();
  }

  testWidgets('сканер: QR-код со ссылкой настройки заполняет форму, но не входит', (tester) async {
    final keeper = (await pumpApp(tester, saved: {'lang': 'ru'})).keeper;
    await scan(tester, keeper, const QrScan(QrScanStatus.ok, _full));
    // Сканеру переданы подсказка и надпись кнопки на языке приложения.
    expect(keeper.log, contains('scan: Наведите камеру на QR-код от администратора | Отмена'));
    expect(_field(tester, 'login.server'), 'wss://pbx.example.com:8089/ws');
    expect(_field(tester, 'login.number'), '1004');
    expect(_field(tester, 'login.password'), 'p+ss w%rd');
    expect(find.byKey(const Key('login.fromLink')), findsOneWidget);
    expect(find.byKey(const Key('login.submit')), findsOneWidget);
    expect(containerOf(tester).read(sessionProvider), isNull);
  });

  testWidgets('сканер: посторонний QR-код ничего не заполняет и объясняет почему', (tester) async {
    final keeper = (await pumpApp(tester, saved: {'lang': 'ru'})).keeper;
    for (final text in [
      'https://example.com/promo',
      'sado://login?server=http://evil.test&number=1',
      'WIFI:S:office;;',
    ]) {
      await scan(tester, keeper, QrScan(QrScanStatus.ok, text));
      expect(find.text('В этом QR-коде нет ссылки настройки SADO'), findsOneWidget, reason: text);
      expect(_field(tester, 'login.server'), '', reason: text);
      expect(find.byKey(const Key('login.fromLink')), findsNothing, reason: text);
    }
  });

  testWidgets('сканер: отказ в камере, отмена и отсутствие сканера', (tester) async {
    final keeper = (await pumpApp(tester, saved: {'lang': 'ru'})).keeper;
    await scan(tester, keeper, const QrScan(QrScanStatus.denied));
    expect(find.textContaining('Нет доступа к камере'), findsOneWidget);

    // Человек просто закрыл сканер — ничего не говорим и не меняем.
    ScaffoldMessenger.of(tester.element(find.byKey(const Key('login.qr')))).clearSnackBars();
    await tester.pumpAndSettle();
    await scan(tester, keeper, const QrScan(QrScanStatus.cancelled));
    expect(find.byType(SnackBar), findsNothing);
    expect(_field(tester, 'login.server'), '');

    // Сканера нет (не Android) — прежняя подсказка про обычную камеру телефона.
    await scan(tester, keeper, const QrScan(QrScanStatus.unavailable));
    expect(find.textContaining('Наведите камеру телефона на QR-код'), findsOneWidget);
  });

  testWidgets('недействительная ссылка ничего не меняет', (tester) async {
    final keeper = (await pumpApp(tester, saved: {'lang': 'ru'})).keeper;
    keeper.onSetupRequest.emit('sado://login?server=http://evil.test&number=1');
    await tester.pumpAndSettle();
    expect(_field(tester, 'login.server'), '');
    expect(find.byKey(const Key('login.fromLink')), findsNothing);
  });

  testWidgets('адрес ws:// из ссылки — показано предупреждение', (tester) async {
    final keeper = (await pumpApp(tester, saved: {'lang': 'ru'})).keeper;
    keeper.onSetupRequest.emit('sado://login?server=ws%3A%2F%2F192.0.2.10%3A8080%2Fws&number=1003');
    await tester.pumpAndSettle();
    expect(_field(tester, 'login.server'), 'ws://192.0.2.10:8080/ws');
    expect(find.byKey(const Key('login.insecure')), findsOneWidget);
  });

  testWidgets('после входа ссылка не меняет учётную запись', (tester) async {
    final keeper = (await pumpApp(tester, saved: demoAccount)).keeper;
    final before = containerOf(tester).read(sessionProvider)!;
    keeper.onSetupRequest.emit('sado://login?server=other.test&number=2000&password=x');
    await tester.pumpAndSettle();
    expect(find.text('Вы уже вошли. Чтобы применить ссылку, сначала выйдите из учётной записи.'), findsOneWidget);
    final after = containerOf(tester).read(sessionProvider)!;
    expect(after.server, before.server);
    expect(after.number, before.number);
    expect(containerOf(tester).read(setupRequestProvider), isNull);
  });

  testWidgets('ссылка во время входа ждёт: вход не удался — данные ссылки переносятся в поля', (tester) async {
    final gate = Completer<void>();
    final keeper = (await pumpApp(
      tester,
      saved: {'lang': 'ru'},
      engine: (_) => _GatedEngine(gate, const LinkStatus(LinkState.failed, LinkError.auth)),
    )).keeper;
    await _startSignIn(tester);

    keeper.onSetupRequest.emit('sado://login?server=pbx.test&number=1005&password=fromlink');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    // Пока идёт вход, поля не подменяются, но ссылка не потеряна.
    expect(_field(tester, 'login.server'), 'sado.test');
    expect(find.byKey(const Key('login.fromLink')), findsNothing);
    expect(containerOf(tester).read(setupRequestProvider), isNotNull);

    gate.complete();
    await tester.pumpAndSettle();
    expect(_field(tester, 'login.server'), 'pbx.test');
    expect(_field(tester, 'login.number'), '1005');
    expect(_field(tester, 'login.password'), 'fromlink');
    expect(find.byKey(const Key('login.fromLink')), findsOneWidget);
    expect(containerOf(tester).read(sessionProvider), isNull);
    // Запрос с паролем забыт.
    expect(containerOf(tester).read(setupRequestProvider), isNull);
  });

  testWidgets('ссылка во время входа ждёт: вход удался — как со всякой ссылкой после входа', (tester) async {
    final gate = Completer<void>();
    final keeper = (await pumpApp(tester, saved: {'lang': 'ru'}, engine: (_) => _GatedEngine(gate))).keeper;
    await _startSignIn(tester);

    keeper.onSetupRequest.emit('sado://login?server=pbx.test&number=1005&password=fromlink');
    await tester.pump();
    gate.complete();
    await tester.pumpAndSettle();
    // Вошли с тем, что ввели руками; про ссылку — то же сообщение, что при ссылке после входа.
    expect(containerOf(tester).read(sessionProvider)!.number, '1003');
    expect(find.text('Вы уже вошли. Чтобы применить ссылку, сначала выйдите из учётной записи.'), findsOneWidget);
    expect(containerOf(tester).read(setupRequestProvider), isNull);
  });

  testWidgets('ссылка при запуске после входа — только сообщение', (tester) async {
    await pumpApp(
      tester,
      saved: demoAccount,
      keeper: RecordingKeeper()..pendingSetup = 'sado://login?server=other.test&number=2000',
    );
    expect(find.text('Вы уже вошли. Чтобы применить ссылку, сначала выйдите из учётной записи.'), findsOneWidget);
    expect(containerOf(tester).read(sessionProvider)!.number, '1003');
    expect(containerOf(tester).read(setupRequestProvider), isNull);
  });

  testWidgets('«Вставить ссылку настройки» берёт ссылку из буфера обмена', (tester) async {
    await pumpApp(tester, saved: {'lang': 'ru'});
    _mockClipboard(tester, '  sado://login?server=pbx.test&number=1006&password=secret\n');
    await tester.ensureVisible(find.byKey(const Key('login.paste')));
    await tester.tap(find.byKey(const Key('login.paste')));
    await tester.pumpAndSettle();
    expect(_field(tester, 'login.server'), 'pbx.test');
    expect(_field(tester, 'login.number'), '1006');
    expect(_field(tester, 'login.password'), 'secret');
    expect(find.byKey(const Key('login.fromLink')), findsOneWidget);
    expect(containerOf(tester).read(sessionProvider), isNull);
    expect(_clipboardWrites, [''], reason: 'в ссылке был пароль — в буфере обмена ему не место');
  });

  testWidgets('ссылка без пароля остаётся в буфере обмена: прятать в ней нечего', (tester) async {
    await pumpApp(tester, saved: {'lang': 'ru'});
    _mockClipboard(tester, 'sado://login?server=pbx.test&number=1006');
    await tester.ensureVisible(find.byKey(const Key('login.paste')));
    await tester.tap(find.byKey(const Key('login.paste')));
    await tester.pumpAndSettle();
    expect(_field(tester, 'login.server'), 'pbx.test');
    expect(_clipboardWrites, isEmpty);
  });

  testWidgets('в буфере обмена не ссылка — сообщение, поля не тронуты', (tester) async {
    await pumpApp(tester, saved: {'lang': 'ru'});
    _mockClipboard(tester, 'какой-то текст');
    await tester.ensureVisible(find.byKey(const Key('login.paste')));
    await tester.tap(find.byKey(const Key('login.paste')));
    await tester.pumpAndSettle();
    expect(find.text('В буфере обмена нет ссылки настройки'), findsOneWidget);
    expect(_clipboardWrites, isEmpty, reason: 'чужое в буфере не трогаем');
    expect(_field(tester, 'login.server'), '');
    expect(find.byKey(const Key('login.fromLink')), findsNothing);
  });

  testWidgets('пустой буфер обмена — то же сообщение', (tester) async {
    await pumpApp(tester, saved: {'lang': 'ru'});
    _mockClipboard(tester, null);
    await tester.ensureVisible(find.byKey(const Key('login.paste')));
    await tester.tap(find.byKey(const Key('login.paste')));
    await tester.pumpAndSettle();
    expect(find.text('В буфере обмена нет ссылки настройки'), findsOneWidget);
  });

  testWidgets('экран входа со ссылкой помещается на маленьком телефоне на всех языках', (tester) async {
    for (final lang in S.languageNames.keys) {
      // ws:// — чтобы на экране было и предупреждение: самый длинный вариант формы.
      await pumpApp(
        tester,
        saved: {'lang': lang},
        size: const Size(320, 568),
        keeper: RecordingKeeper()
          ..pendingSetup = 'sado://login?server=ws%3A%2F%2Fpbx.example.com%2Fws&number=1003&password=x',
      );
      expect(tester.takeException(), isNull, reason: 'язык $lang');
      expect(find.byKey(const Key('login.fromLink')), findsOneWidget, reason: 'язык $lang');
      expect(find.byKey(const Key('login.insecure')), findsOneWidget, reason: 'язык $lang');
      expect(find.byKey(const Key('login.paste')), findsOneWidget, reason: 'язык $lang');
    }
  });
}

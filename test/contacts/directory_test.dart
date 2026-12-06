// Справочник сотрудников с АТС: разбор ответа, когда и с чем приложение ходит на сервер, показ в контактах.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sado/core/models/account.dart';
import 'package:sado/core/models/pbx_features.dart';
import 'package:sado/features/calls/state/call_controller.dart';
import 'package:sado/features/calls/state/pbx_features_controller.dart';
import 'package:sado/features/contacts/state/contact_names.dart';
import 'package:sado/features/contacts/state/directory_client.dart';
import 'package:sado/features/contacts/state/directory_controller.dart';
import 'package:sado/features/contacts/state/directory_data.dart';
import 'package:sado/session/session_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/actions.dart';
import '../support/fakes.dart';
import '../support/pump_app.dart';
import '../support/spy_engine.dart';

/// Ответ сервера в том виде, как его отдаёт АТС (снят со стенда, имена выдуманы).
String _body({String? record}) => jsonEncode({
  'self': '1003',
  'entries': [
    {'number': '1001', 'name': 'Анна Ким', 'department': 'Продажи', 'webrtc': false},
    {'number': '1002', 'name': 'Борис Ли', 'department': 'Продажи', 'webrtc': true},
    {'number': '1003', 'name': 'Это я', 'department': 'Продажи', 'webrtc': true},
    {'number': '1010', 'name': 'Склад', 'department': '', 'webrtc': false},
    {'number': '1020', 'name': 'Вера Пак', 'department': 'Бухгалтерия', 'webrtc': true},
  ],
  'features': {'conference': '*3', 'conference_digits': 6, 'record': record},
});

/// Запускает приложение с настоящей учётной записью и справочником, который отвечает [reply].
/// Возвращает движок и подделку справочника. [offline] — сервер справочника при запуске недоступен.
Future<(SpyEngine, FakeDirectory)> _start(
  WidgetTester tester, {
  DirectoryReply? reply,
  bool offline = false,
  Map<String, Object> saved = const {},
}) async {
  final engine = SpyEngine();
  final app = await pumpApp(
    tester,
    saved: {...realAccount, ...saved},
    savedPassword: 'secret',
    engine: (_) => engine,
    directory: FakeDirectory(reply: reply, offline: offline),
  );
  await tester.pump(const Duration(milliseconds: 100));
  return (engine, app.directory);
}

Future<void> _openContacts(WidgetTester tester) async {
  await tester.tap(find.byKey(tabKey(AppTab.contacts)));
  await tester.pumpAndSettle();
}

void main() {
  group('разбор ответа сервера', () {
    test('обычный ответ: записи по порядку, без самого себя, с возможностями', () {
      final data = parseDirectory(
        _body(record: '*1'),
        self: '1003',
        etag: '"v1"',
      )!;
      expect([for (final e in data.entries) e.number], ['1001', '1002', '1010', '1020']);
      expect(data.entries.first.name, 'Анна Ким');
      expect(data.entries.first.department, 'Продажи');
      expect(data.etag, '"v1"');
      expect(data.features.conferencePrefix, '*3');
      expect(data.features.conferenceDigits, 6);
      expect(data.features.recordCode, '*1');
    });

    test('запись этому номеру не разрешена — кода записи нет', () {
      expect(parseDirectory(_body(), self: '1003')!.features.recordCode, isNull);
    });

    test('не справочник — null', () {
      expect(parseDirectory('<html>404</html>', self: '1003'), isNull);
      expect(parseDirectory('[]', self: '1003'), isNull);
      expect(parseDirectory('{"entries": "нет"}', self: '1003'), isNull);
    });

    test('кривые записи пропускаются, длинные строки обрезаются, повторы не берутся', () {
      final body = jsonEncode({
        'entries': [
          {'number': '1001', 'name': 'Анна'},
          {'number': '1001', 'name': 'Анна ещё раз'},
          {'number': '', 'name': 'Без номера'},
          {'number': '1002', 'name': ''},
          'мусор',
          {'number': 1005, 'name': 'Номер числом'},
          {'number': '1006', 'name': 'Я' * 500, 'department': 7},
        ],
      });
      final data = parseDirectory(body, self: '1003')!;
      expect([for (final e in data.entries) e.number], ['1001', '1006']);
      expect(data.entries.last.name.length, 80);
      expect(data.entries.last.department, '');
      expect(data.features, PbxFeatures.none);
    });

    test('служебные коды принимаются, только если похожи на коды', () {
      expect(featuresFrom({'conference': '*3', 'conference_digits': 6, 'record': '*1'}).canConference, isTrue);
      // Не код, а что-то постороннее — набирать такое приложение не станет.
      expect(featuresFrom({'conference': '+79001234567@evil.example'}).canConference, isFalse);
      expect(featuresFrom({'conference': '*3', 'record': 'sip:spy@evil.example'}).recordCode, isNull);
      expect(featuresFrom({'conference': '*3', 'conference_digits': 99}).conferenceDigits, 6);
      expect(featuresFrom(null), PbxFeatures.none);
      expect(featuresFrom('*3'), PbxFeatures.none);
    });

    test('адрес справочника: тот же сервер, всегда HTTPS; у учебной записи его нет', () {
      expect(
        directoryUrl(const Account(server: 'pbx.example.com', number: '1003')).toString(),
        'https://pbx.example.com/api/v1/directory',
      );
      expect(
        directoryUrl(const Account(server: 'wss://pbx.example.com:8089/ws', number: '1003')).toString(),
        'https://pbx.example.com/api/v1/directory',
      );
      // Даже если звонки идут без шифрования, пароль в справочник — только по HTTPS.
      expect(
        directoryUrl(const Account(server: 'ws://192.0.2.10:5066', number: '1003')).toString(),
        'https://192.0.2.10/api/v1/directory',
      );
      expect(directoryUrl(const Account(server: 'demo', number: '1003')), isNull);
    });
  });

  testWidgets('справочник есть: отделы в контактах, свои контакты сверху, себя и повторов нет', (tester) async {
    final (_, directory) = await _start(
      tester,
      reply: DirectoryLoaded(_body(), '"v1"'),
      saved: {
        'contacts': jsonEncode([
          {'name': 'Боря (мой)', 'number': '1002'},
          {'name': 'Поставщик', 'number': '+998901234567'},
        ]),
      },
    );
    // Пароль отправлен только после пробы без входа, и ровно один раз.
    expect(directory.probes, 1);
    expect(directory.fetches, [(number: '1003', password: 'secret', etag: null)]);

    await _openContacts(tester);
    expect(find.text('Свои контакты'), findsOneWidget);
    expect(find.text('Продажи'), findsOneWidget);
    expect(find.text('Бухгалтерия'), findsOneWidget);
    // Номер без отдела — под общим заголовком.
    expect(find.text('Сотрудники'), findsOneWidget);
    expect(find.text('Анна Ким'), findsOneWidget);
    expect(find.text('Вера Пак'), findsOneWidget);
    expect(find.text('Склад'), findsOneWidget);
    // 1002 уже есть в своих контактах под своим именем — из справочника его не повторяем; себя не показываем.
    expect(find.text('Боря (мой)'), findsOneWidget);
    expect(find.text('Борис Ли'), findsNothing);
    expect(find.text('Это я'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('свой контакт с тем же номером, но записанным с пробелом, тоже прячет коллегу из справочника', (
    tester,
  ) async {
    // Тот же способ сравнения, что для контактов телефона: без пробелов, скобок и дефисов.
    await _start(
      tester,
      reply: DirectoryLoaded(_body(), '"v1"'),
      saved: {
        'contacts': jsonEncode([
          {'name': 'Боря (мой)', 'number': '10 02'},
          {'name': 'Вера (моя)', 'number': '10-20'},
        ]),
      },
    );
    await _openContacts(tester);
    expect(find.text('Боря (мой)'), findsOneWidget);
    expect(find.text('Вера (моя)'), findsOneWidget);
    expect(find.text('Борис Ли'), findsNothing);
    expect(find.text('Вера Пак'), findsNothing);
    expect(find.text('Анна Ким'), findsOneWidget);
  });

  testWidgets('свой контакт «*1001» (служебный код) не прячет коллегу «1001» и не отдаёт ему своё имя', (tester) async {
    await _start(
      tester,
      reply: DirectoryLoaded(_body(), '"v1"'),
      saved: {
        'contacts': jsonEncode([
          {'name': 'Код записи', 'number': '*1001'},
        ]),
      },
    );
    await _openContacts(tester);
    expect(find.text('Код записи'), findsOneWidget);
    expect(find.text('Анна Ким'), findsOneWidget);
    final nameOf = containerOf(tester).read(contactNamesProvider).nameOf;
    expect(nameOf('1001'), 'Анна Ким');
    expect(nameOf('*1001'), 'Код записи');
  });

  testWidgets('справочник сохраняется и показывается без сети; с меткой версии список не качается заново', (
    tester,
  ) async {
    await _start(tester, reply: DirectoryLoaded(_body(), '"v1"'));
    final saved = (await SharedPreferences.getInstance()).getString('directory.cache');
    expect(saved, isNotNull);

    // Следующий запуск: сервер недоступен, но список виден из сохранённого.
    final engine = SpyEngine();
    final app = await pumpApp(
      tester,
      saved: {...realAccount, 'directory.cache': saved!, 'directory.known': 'sado.test'},
      savedPassword: 'secret',
      engine: (_) => engine,
      directory: FakeDirectory(reply: const DirectoryUnreachable()),
    );
    final directory = app.directory;
    await tester.pump(const Duration(milliseconds: 100));
    // Сервер уже известен как справочник — пробы нет; метка версии отправлена.
    expect(directory.probes, 0);
    expect(directory.fetches.single.etag, '"v1"');
    await _openContacts(tester);
    expect(find.text('Анна Ким'), findsOneWidget);
    expect(containerOf(tester).read(pbxFeaturesProvider).canConference, isTrue);
  });

  testWidgets('на сервере нет справочника: пароль туда не отправляется, сутки не спрашиваем', (tester) async {
    final (_, directory) = await _start(tester);
    expect(directory.probes, 1);
    expect(directory.fetches, isEmpty);
    expect(containerOf(tester).read(directoryProvider), isNull);
    expect(containerOf(tester).read(pbxFeaturesProvider), PbxFeatures.none);

    // Открыли контакты — повторной пробы нет.
    await _openContacts(tester);
    await tester.pump(const Duration(minutes: 5));
    expect(directory.probes, 1);
    expect(directory.fetches, isEmpty);
  });

  testWidgets('сеть недоступна при пробе: пароль не отправлен, позже приложение пробует снова', (tester) async {
    final (_, directory) = await _start(tester, reply: DirectoryLoaded(_body(), '"v1"'), offline: true);
    expect(directory.probes, 1);
    expect(directory.fetches, isEmpty);
    // «Не знаю» — не то же, что «справочника нет»: суточная пауза не начинается.
    expect((await SharedPreferences.getInstance()).getInt('directory.absentAt'), isNull);

    // Сеть появилась: при следующем обращении (не раньше чем через десять минут) приложение пробует снова.
    directory.isDirectory = true;
    await tester.pump(const Duration(minutes: 11));
    await containerOf(tester).read(directoryProvider.notifier).refresh();
    await tester.pump(const Duration(milliseconds: 100));
    expect(directory.probes, 2);
    expect(directory.fetches, hasLength(1));
    expect(containerOf(tester).read(directoryProvider)!.entries, hasLength(4));
  });

  testWidgets('сервер не принял пароль: больше не спрашиваем — за повторы он блокирует адрес', (tester) async {
    final (_, directory) = await _start(tester, reply: const DirectoryDenied());
    expect(directory.fetches, hasLength(1));
    await _openContacts(tester);
    await tester.pump(const Duration(minutes: 30));
    unawaited(containerOf(tester).read(directoryProvider.notifier).refresh(force: true));
    await tester.pump(const Duration(milliseconds: 100));
    expect(directory.fetches, hasLength(1));
  });

  testWidgets('сервер заблокировал адрес: молчим четверть часа, потом спрашиваем снова', (tester) async {
    final (_, directory) = await _start(tester, reply: const DirectoryBlocked());
    expect(directory.fetches, hasLength(1));
    await tester.pump(const Duration(minutes: 5));
    await containerOf(tester).read(directoryProvider.notifier).refresh(force: true);
    expect(directory.fetches, hasLength(1));

    directory.reply = DirectoryLoaded(_body(), '"v1"');
    await tester.pump(const Duration(minutes: 11));
    await containerOf(tester).read(directoryProvider.notifier).refresh(force: true);
    await tester.pump(const Duration(milliseconds: 100));
    expect(directory.fetches, hasLength(2));
    expect(containerOf(tester).read(directoryProvider)!.entries, hasLength(4));
  });

  testWidgets('имя коллеги из справочника видно на экране звонка', (tester) async {
    final (engine, _) = await _start(tester, reply: DirectoryLoaded(_body(), '"v1"'));
    engine.simulateIncoming(number: '1020');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Вера Пак'), findsWidgets);
    engine.hangUp();
    await tester.pumpAndSettle();
  });

  testWidgets('АТС сообщила про конференции — при двух разговорах появляется «Объединить»', (tester) async {
    final (engine, _) = await _start(tester, reply: DirectoryLoaded(_body(), '"v1"'));
    await tester.tap(find.byKey(tabKey(AppTab.dial)));
    await tester.pumpAndSettle();
    await callAndAnswer(tester, '1002');
    engine.simulateIncoming(number: '1020');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const Key('call.waiting.accept')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('call.merge')), findsOneWidget);
    await tester.tap(find.byKey(const Key('call.merge')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(engine.conferenceRoom, matches(RegExp(r'^\*3\d{6}$')));
    engine.hangUp();
    await tester.pumpAndSettle();
  });

  testWidgets('выход из учётной записи стирает справочник с телефона', (tester) async {
    await _start(tester, reply: DirectoryLoaded(_body(), '"v1"'));
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('directory.cache'), isNotNull);
    await containerOf(tester).read(sessionProvider.notifier).signOut();
    await tester.pumpAndSettle();
    expect(prefs.getString('directory.cache'), isNull);
    expect(prefs.getString('directory.known'), isNull);
    expect(containerOf(tester).read(directoryProvider), isNull);
    expect(containerOf(tester).read(pbxFeaturesProvider), PbxFeatures.none);
  });

  testWidgets('ответ справочника, пришедший во время выхода, на телефон не записывается', (tester) async {
    final hold = Completer<void>();
    final app = await pumpApp(
      tester,
      saved: realAccount,
      savedPassword: 'secret',
      directory: FakeDirectory(reply: DirectoryLoaded(_body(), '"v1"'))..hold = hold,
    );
    final prefs = await SharedPreferences.getInstance();
    expect(app.directory.fetches, hasLength(1), reason: 'запрос ушёл, ответ ещё в пути');

    // Выход начался и застрял на стирании пароля: сохранённый справочник уже стёрт, учётная запись ещё объявлена.
    final clear = app.passwords.clearGate = Completer<void>();
    final leaving = containerOf(tester).read(sessionProvider.notifier).signOut();
    await tester.pump();
    expect(prefs.getString('directory.cache'), isNull);

    // Именно сейчас пришёл ответ — он уже ничей.
    hold.complete();
    await tester.pump();
    expect(prefs.getString('directory.cache'), isNull, reason: 'чужой список не вернулся на телефон');
    expect(containerOf(tester).read(directoryProvider), isNull);

    clear.complete();
    await tester.pumpAndSettle();
    await leaving;
    expect(prefs.getString('directory.cache'), isNull);
  });

  testWidgets('старый запрос завис, а человек вышел и вошёл другим номером: новый номер спрашивает сам, '
      'поздний старый ответ отброшен', (tester) async {
    final oldReply = Completer<void>();
    final app = await pumpApp(
      tester,
      saved: realAccount,
      savedPassword: 'secret',
      directory: FakeDirectory(reply: DirectoryLoaded(_body(), '"v1"'))..hold = oldReply,
    );
    final directory = app.directory;
    expect(directory.fetches.single.number, '1003');

    final session = containerOf(tester).read(sessionProvider.notifier);
    await session.signOut();
    await tester.pumpAndSettle();

    // Новый номер: справочник отвечает сразу и другим списком.
    directory
      ..hold = null
      ..reply = DirectoryLoaded(
        jsonEncode({
          'self': '1004',
          'entries': [
            {'number': '1004', 'name': 'Это я', 'department': '', 'webrtc': true},
            {'number': '1030', 'name': 'Гуля Ан', 'department': 'Склад', 'webrtc': true},
          ],
        }),
        '"v9"',
      );
    await session.signIn(server: 'sado.test', number: '1004', password: 'secret2');
    await tester.pumpAndSettle();
    expect([for (final f in directory.fetches) f.number], ['1003', '1004'], reason: 'старый запрос не мешает новому');
    expect([for (final e in containerOf(tester).read(directoryProvider)!.entries) e.name], ['Гуля Ан']);

    // Ответ на старый запрос пришёл последним — его не показываем и не сохраняем.
    oldReply.complete();
    await tester.pumpAndSettle();
    expect([for (final e in containerOf(tester).read(directoryProvider)!.entries) e.name], ['Гуля Ан']);
    final saved = (await SharedPreferences.getInstance()).getString('directory.cache')!;
    expect(saved, contains('|1004'));
    expect(saved, isNot(contains('Анна Ким')));
  });

  testWidgets('учебная запись: на сервер за справочником не ходим вовсе', (tester) async {
    final directory = FakeDirectory(reply: DirectoryLoaded(_body(), '"v1"'));
    await pumpApp(tester, saved: demoAccount, directory: directory);
    await _openContacts(tester);
    expect(directory.probes, 0);
    expect(directory.fetches, isEmpty);
    // Пользуемся провайдером звонков, чтобы убедиться, что приложение живо.
    expect(containerOf(tester).read(callProvider), isNull);
  });
}

// Как части состояния связаны между собой и с телефоном: подписки на события телефона снимаются,
// имена в истории обновляются сами, снимок живых звонков не «теряет» звонок, выход не оставляет следов.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sado/core/diagnostics/diagnostics_log.dart';
import 'package:sado/core/models/contact.dart';
import 'package:sado/core/models/history_entry.dart';
import 'package:sado/core/models/push_info.dart';
import 'package:sado/features/calls/state/call_controller.dart';
import 'package:sado/features/calls/state/live_calls.dart';
import 'package:sado/features/calls/state/live_calls_controller.dart';
import 'package:sado/features/calls/state/other_call_controller.dart';
import 'package:sado/features/calls/state/system_audio.dart';
import 'package:sado/features/contacts/state/contact_names.dart';
import 'package:sado/features/contacts/state/contacts_controller.dart';
import 'package:sado/features/contacts/state/directory_client.dart';
import 'package:sado/features/contacts/state/directory_controller.dart';
import 'package:sado/features/history/state/history_controller.dart';
import 'package:sado/platform/noop_call_keeper.dart';
import 'package:sado/platform/phone_event.dart';
import 'package:sado/session/session_controller.dart';
import 'package:sado/sip/demo_engine.dart';
import 'package:sado/sip/models/audio_route.dart';
import 'package:sado/sip/models/call_info.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/actions.dart';
import '../support/fakes.dart';
import '../support/pump_app.dart';

/// Все события телефона у «сторожа» — с названиями, чтобы в сообщении теста было видно, какое подвело.
Map<String, PhoneEvent<Object?>> _events(NoopCallKeeper phone) => {
  'onHangUp': phone.onHangUp,
  'onAccept': phone.onAccept,
  'onMissedSeen': phone.onMissedSeen,
  'onDialRequest': phone.onDialRequest,
  'onSetupRequest': phone.onSetupRequest,
  'onHistoryRequest': phone.onHistoryRequest,
  'onPushWake': phone.onPushWake,
  'onPushTokenChanged': phone.onPushTokenChanged,
  'onSystemCall': phone.onSystemCall,
  'onSystemRoutes': phone.onSystemRoutes,
  'onSystemCallGone': phone.onSystemCallGone,
};

List<String> _listened(NoopCallKeeper phone) => [
  for (final e in _events(phone).entries)
    if (e.value.hasListeners) e.key,
];

/// Ответ справочника: один сотрудник; [video] — АТС разрешает этому номеру видео.
String _directoryBody({bool video = false}) => jsonEncode({
  'self': '1003',
  'entries': [
    {'number': '1020', 'name': 'Вера Пак', 'department': 'Бухгалтерия', 'webrtc': true},
  ],
  'features': {'conference': null, 'conference_digits': 6, 'record': null, 'video': video ? 'vp8' : null},
});

/// История на телефоне: один звонок с номера 1020, имени при звонке не было.
String _historyWithoutName() => jsonEncode([
  HistoryEntry(number: '1020', kind: CallKind.incoming, at: DateTime(2026, 1, 15, 10), seconds: 42).toJson(),
]);

/// Имитация, у которой отказ доходит до АТС не сразу: отклонённый звонок ещё числится у движка.
class _SlowReject extends DemoEngine {
  int rejects = 0;

  @override
  void reject() => rejects++;
}

void main() {
  group('событие телефона (PhoneEvent)', () {
    test('подписчик получает событие, после отписки — нет', () {
      final event = PhoneEvent<String>();
      final got = <String>[];
      final unsubscribe = event.listen(got.add);
      expect(event.hasListeners, isTrue);
      event.emit('раз');
      unsubscribe();
      event.emit('два');
      expect(got, ['раз']);
      expect(event.hasListeners, isFalse);
    });

    test('подписчиков может быть несколько, и отписка одного не задевает другого', () {
      final event = PhoneEvent<int>();
      final first = <int>[];
      final second = <int>[];
      final unsubscribeFirst = event.listen(first.add);
      event.listen(second.add);
      event.emit(1);
      unsubscribeFirst();
      // Повторная отписка ничего не ломает.
      unsubscribeFirst();
      event.emit(2);
      expect(first, [1]);
      expect(second, [1, 2]);
    });

    test('подписчик может отписаться прямо во время события', () {
      final event = PhoneEvent<void>();
      var calls = 0;
      late final VoidCallback unsubscribe;
      unsubscribe = event.listen((_) {
        calls++;
        unsubscribe();
      });
      var other = 0;
      event.listen((_) => other++);
      event.emit(null);
      event.emit(null);
      expect(calls, 1);
      expect(other, 2);
    });

    test('один подписчик упал — остальные всё равно получают событие, сбой записан в журнал', () {
      diagnosticsLog.clear();
      addTearDown(diagnosticsLog.clear);
      // В отладочной сборке сбой ещё и печатается — здесь печать не нужна.
      final print = debugPrint;
      debugPrint = (message, {wrapWidth}) {};
      addTearDown(() => debugPrint = print);
      final event = PhoneEvent<String>();
      final before = <String>[];
      final after = <String>[];
      event.listen(before.add);
      // Номер в тексте ошибки нарочно: в журнал он попасть не должен.
      event.listen((value) => throw StateError('сломался на $value'));
      event.listen(after.add);

      event.emit('1002');

      expect(before, ['1002']);
      expect(after, ['1002'], reason: 'ошибка одного подписчика не мешает следующим');
      final entries = diagnosticsLog.entries;
      expect(entries, hasLength(1));
      expect(entries.single.place, 'PhoneEvent.emit');
      expect(entries.single.errorType, 'StateError');
      final written = [entries.single.text, entries.single.codeLine].join(' ');
      expect(written, isNot(contains('1002')), reason: 'номера в журнале нет');
      expect(written, isNot(contains('сломался')), reason: 'текста ошибки в журнале нет');
    });
  });

  test('устройства звука системы звонков: после закрытия на события телефона никто не подписан', () {
    final phone = NoopCallKeeper();
    final audio = SystemAudio(phone);
    expect(_listened(phone), ['onSystemRoutes', 'onSystemCallGone']);

    phone.onSystemRoutes.emit((id: 7, routes: const [AudioRoute(AudioKind.speaker)], current: AudioKind.speaker));
    expect(audio.current, AudioKind.speaker);

    audio.dispose();
    expect(_listened(phone), isEmpty);
    // Событие, пришедшее после закрытия, никого не зовёт (иначе закрытый объект бросил бы ошибку).
    phone.onSystemCallGone.emit(7);
  });

  testWidgets('приложение закрыто — на события телефона никто не подписан', (tester) async {
    final keeper = (await pumpApp(
      tester,
      saved: {...realAccount, 'pushWake': true},
      savedPassword: 'secret',
      keeper: RecordingKeeper()..push = const PushInfo(provider: 'fcm', project: 'p', token: 't'),
    )).keeper;
    // Пока приложение работает, слушают все: уведомление, журнал, ссылки, push, система звонков. За адресом push
    // следим, только когда выбран режим «будить по звонку».
    expect(_listened(keeper), _events(keeper).keys.toList());

    await tester.pumpWidget(const SizedBox());
    expect(_listened(keeper), isEmpty);
    // «Телефон» продолжает слать события закрытому приложению — никто не откликается и ничего не падает.
    keeper.onAccept.emit(null);
    keeper.onHangUp.emit(null);
    keeper.onMissedSeen.emit(null);
    keeper.onDialRequest.emit('1002');
    keeper.onHistoryRequest.emit(null);
    keeper.onPushWake.emit(null);
    keeper.onPushTokenChanged.emit(null);
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  for (final pushWake in [false, true]) {
    testWidgets('вход в учётную запись${pushWake ? ' в режиме «будить по звонку»' : ''}: звонки, имена, справочник '
        'и связь с АТС строятся разом, без ошибки', (tester) async {
      // Вход за один шаг строит звонки, а с ними имена из контактов и справочник, тот — связь с АТС, а она
      // зовёт своих слушателей (уведомления, сон в режиме «будить по звонку»), и те читают звонки. Если бы
      // звонки сами зависели от справочника (например, читали возможности АТС), такое чтение посреди первой
      // сборки справочника кончилось бы ошибкой Riverpod «circular dependency». Поэтому разрешение видео
      // движку передаёт отдельная связка (video_permission_bridge.dart).
      final directory = FakeDirectory(reply: DirectoryLoaded(_directoryBody(video: true), '"v1"'));
      final engine = DemoEngine();
      await pumpApp(
        tester,
        saved: {'lang': 'ru', 'pushWake': pushWake},
        directory: directory,
        engine: (_) => engine,
        keeper: RecordingKeeper()..push = const PushInfo(provider: 'fcm', project: 'p', token: 't'),
      );
      final container = containerOf(tester);
      await container.read(sessionProvider.notifier).signIn(server: 'sado.test', number: '1003', password: 'secret');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('dialer.call')), findsOneWidget, reason: 'после входа виден набор номера');
      // Справочник загрузился сразу после входа, и всё, что от него зависит, это узнало.
      expect(container.read(directoryProvider)!.entries, hasLength(1));
      expect(container.read(contactNamesProvider).nameOf('1020'), 'Вера Пак');
      expect(engine.videoAllowed, isTrue, reason: 'АТС разрешила видео — движок узнал об этом без экрана звонка');
      // И звонок без имени получает имя из справочника.
      engine.simulateIncoming(number: '1020');
      await tester.pump();
      expect(container.read(callProvider)!.name, 'Вера Пак');
      engine.hangUp();
      await tester.pumpAndSettle();
    });
  }

  testWidgets('выход и новый вход: кнопка «Ответить» в уведомлении срабатывает один раз, а не дважды', (tester) async {
    // Каждый вход создаёт свой движок: прежний закрыт вместе с выходом.
    final engines = <_CountingEngine>[];
    final app = await pumpApp(
      tester,
      saved: realAccount,
      savedPassword: 'secret',
      engine: (_) {
        engines.add(_CountingEngine());
        return engines.last;
      },
    );
    await containerOf(tester).read(sessionProvider.notifier).signOut();
    await tester.pumpAndSettle();
    await containerOf(tester).read(sessionProvider.notifier).signIn(server: 'sado.test', number: '1003', password: 'x');
    await tester.pumpAndSettle();

    await ringIn(tester);
    app.keeper.onAccept.emit(null);
    await tester.pump();
    expect([for (final e in engines) e.accepts].fold<int>(0, (a, b) => a + b), 1);
    expect(engines.last.accepts, 1);
    engines.last.hangUp();
    await tester.pumpAndSettle();
  });

  group('имена по номерам (contactNamesProvider)', () {
    testWidgets('имя в истории появляется, когда справочник догрузился, — экран открывать заново не нужно', (
      tester,
    ) async {
      // При запуске сервер справочника недоступен: история показывает голый номер.
      final directory = FakeDirectory(reply: DirectoryLoaded(_directoryBody(), '"v1"'), offline: true);
      await pumpApp(
        tester,
        saved: {...realAccount, 'history': _historyWithoutName()},
        savedPassword: 'secret',
        directory: directory,
      );
      await tester.tap(find.byKey(tabKey(AppTab.history)));
      await tester.pumpAndSettle();
      expect(find.text('1020'), findsOneWidget);
      expect(find.text('Вера Пак'), findsNothing);

      // Сеть появилась, справочник загрузился — на том же открытом экране вместо номера имя.
      directory.isDirectory = true;
      await tester.pump(const Duration(minutes: 11));
      await containerOf(tester).read(directoryProvider.notifier).refresh();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump();
      expect(containerOf(tester).read(directoryProvider)!.entries, hasLength(1));
      expect(find.text('Вера Пак'), findsOneWidget);
    });

    testWidgets('тот, кто следит за именами, узнаёт о догрузке справочника и о новом своём контакте', (tester) async {
      final directory = FakeDirectory(reply: DirectoryLoaded(_directoryBody(), '"v1"'), offline: true);
      await pumpApp(tester, saved: realAccount, savedPassword: 'secret', directory: directory);
      final container = containerOf(tester);
      final seen = <String?>[];
      final sub = container.listen(contactNamesProvider, (_, names) => seen.add(names.nameOf('1020')));
      addTearDown(sub.close);
      expect(container.read(contactNamesProvider).nameOf('1020'), isNull);

      directory.isDirectory = true;
      await tester.pump(const Duration(minutes: 11));
      await container.read(directoryProvider.notifier).refresh();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump();
      expect(seen, ['Вера Пак']);
    });
  });

  group('имя звонящего догружается во время звонка', () {
    testWidgets('справочник загрузился, когда звонок уже идёт, — на экране и в уведомлении вместо номера имя', (
      tester,
    ) async {
      // Как при запуске по push: звонок уже есть, а справочник ещё не прочитан.
      final directory = FakeDirectory(reply: DirectoryLoaded(_directoryBody(), '"v1"'), offline: true);
      final engine = DemoEngine();
      final app = await pumpApp(
        tester,
        saved: realAccount,
        savedPassword: 'secret',
        directory: directory,
        engine: (_) => engine,
      );
      final container = containerOf(tester);
      engine.simulateIncoming(number: '1020');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(container.read(callProvider)!.name, isNull);
      expect(tester.widget<Text>(find.byKey(const Key('call.title'))).data, '1020');

      directory.isDirectory = true;
      await tester.pump(const Duration(minutes: 11));
      await container.read(directoryProvider.notifier).refresh();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump();
      expect(container.read(callProvider)!.name, 'Вера Пак');
      expect(container.read(callProvider)!.phase, CallPhase.incoming, reason: 'звонок тот же, сменилось только имя');
      expect(tester.widget<Text>(find.byKey(const Key('call.title'))).data, 'Вера Пак');
      expect(app.keeper.log.where((e) => e.startsWith('ring:')).last, contains('Вера Пак'));

      // Имя из справочника главнее присланного: присланное звонящий выбирает сам.
      engine.hangUp();
      await tester.pumpAndSettle();
      engine.simulateIncoming(number: '1020', name: 'Бухгалтерия');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(container.read(callProvider)!.name, 'Вера Пак');
      engine.hangUp();
      await tester.pumpAndSettle();
    });

    testWidgets('контакт сохранили во время разговора — имя появляется и у текущего, и у второго звонка', (
      tester,
    ) async {
      final engine = DemoEngine();
      await pumpApp(tester, saved: realAccount, savedPassword: 'secret', engine: (_) => engine);
      final container = containerOf(tester);
      await callAndAnswer(tester, '1002');
      engine.simulateIncoming(number: '1005');
      await tester.pump();
      expect(container.read(callProvider)!.name, isNull);
      expect(container.read(otherCallProvider)!.name, isNull);

      const stock = Contact(name: 'Склад', number: '1005');
      container.read(contactsProvider.notifier)
        ..add(const Contact(name: 'Азиз', number: '1002'))
        ..add(stock);
      await tester.pump();
      expect(container.read(callProvider)!.name, 'Азиз');
      expect(container.read(otherCallProvider)!.name, 'Склад');
      // Второй звонок по-прежнему ждёт ответа: смена имён никого не отклонила и не приняла.
      expect(container.read(otherCallProvider)!.phase, CallPhase.incoming);
      expect(engine.other.value, isNotNull);

      // Контакт удалили — имя уходит вместе с ним.
      container.read(contactsProvider.notifier).remove(stock);
      await tester.pump();
      expect(container.read(otherCallProvider)!.name, isNull);

      engine.rejectOther();
      engine.hangUp();
      await tester.pumpAndSettle();
    });

    testWidgets('«Не беспокоить»: смена имён не показывает звонок, который уже отклонён', (tester) async {
      final engine = _SlowReject();
      await pumpApp(tester, saved: {...realAccount, 'dnd': true}, savedPassword: 'secret', engine: (_) => engine);
      final container = containerOf(tester);
      engine.simulateIncoming(number: '1005');
      await tester.pump();
      // Движок звонок ещё держит (отказ идёт до АТС), но человек его не видит.
      expect(engine.call.value, isNotNull);
      expect(container.read(callProvider), isNull);

      container.read(contactsProvider.notifier).add(const Contact(name: 'Склад', number: '1005'));
      await tester.pump();
      expect(container.read(callProvider), isNull);
      expect(engine.rejects, 1, reason: 'отклоняем один раз');
    });
  });

  group('снимок живых звонков (liveCallsProvider)', () {
    testWidgets('два разговора меняются местами — ни в одном снимке звонок не пропадает', (tester) async {
      final engine = DemoEngine();
      await pumpApp(tester, saved: realAccount, savedPassword: 'secret', engine: (_) => engine);
      await callAndAnswer(tester, '1002');
      engine.simulateIncoming(number: '1005', name: 'Склад');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      engine.acceptOther();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final ids = {engine.call.value!.id, engine.other.value!.id};
      expect(ids, hasLength(2));

      final container = containerOf(tester);
      final snapshots = <LiveCalls>[];
      final sub = container.listen(liveCallsProvider, (_, live) => snapshots.add(live));
      addTearDown(sub.close);

      engine.swap();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(snapshots, isNotEmpty);
      for (final live in snapshots) {
        expect({for (final c in live.all) c.id}, ids, reason: 'в снимке должны быть оба звонка');
      }
      // И в истории за это время ничего не появилось: оба разговора ещё идут.
      expect(container.read(historyProvider), isEmpty);

      engine.hangUp();
      await tester.pumpAndSettle();
      if (engine.call.value != null) {
        engine.hangUp();
        await tester.pumpAndSettle();
      }
    });

    testWidgets('последний звонок закончился — снимок пуст сразу, без ожидания', (tester) async {
      final engine = DemoEngine();
      await pumpApp(tester, saved: realAccount, savedPassword: 'secret', engine: (_) => engine);
      await callAndAnswer(tester, '1002');
      final container = containerOf(tester);
      expect(container.read(liveCallsProvider).current, isNotNull);

      engine.hangUp();
      // Ни одного pump: история и «звонок идёт» должны узнать об этом в тот же миг.
      expect(container.read(liveCallsProvider).isEmpty, isTrue);
      expect(container.read(historyProvider), hasLength(1));
      await tester.pumpAndSettle();
    });
  });

  testWidgets('выход из учётной записи посреди разговора: в истории на телефоне ничего не остаётся', (tester) async {
    final engine = DemoEngine();
    await pumpApp(tester, saved: realAccount, savedPassword: 'secret', engine: (_) => engine);
    await callAndAnswer(tester, '1002');
    expect(engine.call.value, isNotNull);

    await containerOf(tester).read(sessionProvider.notifier).signOut();
    await tester.pumpAndSettle();
    final prefs = await SharedPreferences.getInstance();
    // Недописанный звонок не должен записаться уже после того, как история стёрта.
    expect(prefs.getString('history'), isNull);
    expect(containerOf(tester).read(historyProvider), isEmpty);
  });
}

/// Имитация, которая считает, сколько раз её попросили ответить на звонок.
class _CountingEngine extends DemoEngine {
  int accepts = 0;

  @override
  void accept() {
    accepts++;
    super.accept();
  }
}

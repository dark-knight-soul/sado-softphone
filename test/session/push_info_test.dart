// Push-уведомления: разбор сведений, которые телефон отдаёт приложению для АТС, и вопрос о них
// (pushInfoProvider), когда телефон отвечает не сразу.
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sado/core/models/account.dart';
import 'package:sado/core/models/push_info.dart';
import 'package:sado/core/settings/settings_controller.dart';
import 'package:sado/core/storage/prefs_provider.dart';
import 'package:sado/platform/noop_call_keeper.dart';
import 'package:sado/platform/phone_event.dart';
import 'package:sado/platform/phone_push.dart';
import 'package:sado/platform/phone_push_provider.dart';
import 'package:sado/session/push_info_controller.dart';
import 'package:sado/session/session_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _real = Account(server: 'sado.test', number: '1003');
const _demo = Account(server: Account.demoServer, number: '1003');
const _info = PushInfo(provider: 'fcm', project: 'my-pbx', token: 'device-token-1');

/// «Телефон», который отвечает на вопрос о push только тогда, когда скажет тест: каждый вопрос ждёт своего ответа.
class _SlowPush implements PhonePush {
  final questions = <Completer<PushInfo?>>[];

  int stops = 0;

  @override
  Future<bool> pushAvailable() async => true;

  @override
  Future<void> pushStop() async => stops++;

  @override
  Future<PushInfo?> pushInfo() => (questions..add(Completer<PushInfo?>())).last.future;

  @override
  Future<bool> takePushWake() async => false;

  @override
  final PhoneEvent<void> onPushWake = PhoneEvent<void>();

  @override
  final PhoneEvent<void> onPushTokenChanged = PhoneEvent<void>();
}

/// Вход и выход без экранов: тест сам говорит, кто вошёл.
class _Session extends SessionController {
  @override
  Account? build() => _real;

  void become(Account? account) => state = account;
}

void main() {
  test('полный ответ телефона разбирается', () {
    final info = PushInfo.fromMap({'provider': 'fcm', 'project': 'my-pbx', 'token': 'abc:123'});
    expect(info, isNotNull);
    expect(info!.provider, 'fcm');
    expect(info.project, 'my-pbx');
    expect(info.token, 'abc:123');
  });

  test('неполный или непонятный ответ значит «push нет»', () {
    expect(PushInfo.fromMap(null), isNull);
    expect(PushInfo.fromMap('fcm'), isNull);
    expect(PushInfo.fromMap(<String, String>{}), isNull);
    expect(PushInfo.fromMap({'provider': 'fcm', 'project': 'my-pbx'}), isNull);
    expect(PushInfo.fromMap({'provider': 'fcm', 'project': 'my-pbx', 'token': ''}), isNull);
    expect(PushInfo.fromMap({'provider': 'fcm', 'project': '', 'token': 'abc'}), isNull);
    expect(PushInfo.fromMap({'provider': 1, 'project': 'my-pbx', 'token': 'abc'}), isNull);
  });

  test('там, где push нет (не Android, сборка без Google), сторож так и отвечает', () async {
    final keeper = NoopCallKeeper();
    expect(await keeper.pushInfo(), isNull);
    expect(await keeper.takePushWake(), isFalse);
  });

  test('режим не выбран — адрес у Google не просим; включили — просим, выключили — отзываем', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final phone = _SlowPush();
    final container = ProviderContainer(
      overrides: [
        prefsProvider.overrideWithValue(prefs),
        sessionProvider.overrideWith(_Session.new),
        phonePushProvider.overrideWithValue(phone),
      ],
    );
    addTearDown(container.dispose);
    container.listen(pushInfoProvider, (_, _) {});
    expect(await container.read(pushAvailableProvider.future), isTrue, reason: 'настройку показываем и до включения');
    phone.onPushTokenChanged.emit(null);
    await pumpEventQueue();
    expect(phone.questions, isEmpty);

    final settings = container.read(settingsProvider.notifier);
    settings.setPushWake(true);
    await pumpEventQueue();
    phone.questions.single.complete(_info);
    await pumpEventQueue();
    expect(container.read(pushInfoProvider), _info);

    // Адрес сменился, а пока спрашивали новый, режим выключили: запоздавший ответ уже не нужен.
    phone.onPushTokenChanged.emit(null);
    await pumpEventQueue();
    settings.setPushWake(false);
    await pumpEventQueue();
    phone.questions.last.complete(_info);
    await pumpEventQueue();
    expect(container.read(pushInfoProvider), isNull);
    expect(phone.stops, 1);
  });

  testWidgets('вход в демонстрацию и выход из неё, пока телефон медлит: прежние ответы не записываются, '
      'а повтор вопроса один', (tester) async {
    // Режим «будить по звонку» выбран: если телефон ответит «push нет», приложение спросит снова через 15 секунд.
    SharedPreferences.setMockInitialValues({'pushWake': true});
    final prefs = await SharedPreferences.getInstance();
    final phone = _SlowPush();
    final container = ProviderContainer(
      overrides: [
        prefsProvider.overrideWithValue(prefs),
        sessionProvider.overrideWith(_Session.new),
        phonePushProvider.overrideWithValue(phone),
      ],
    );
    final watch = container.listen(pushInfoProvider, (_, _) {});
    final session = container.read(sessionProvider.notifier) as _Session;
    Future<void> become(Account account) async {
      session.become(account);
      container.read(pushInfoProvider); // пересборка — сразу, а не когда-нибудь
      await tester.pump();
    }

    // Первый вопрос висит. Вошли в демонстрацию (у неё push нет) и вышли — снова вопрос, и он тоже висит.
    // И так дважды: два прежних вопроса без ответа и один нынешний.
    expect(phone.questions, hasLength(1));
    await become(_demo);
    await become(_real);
    await become(_demo);
    await become(_real);
    expect(phone.questions, hasLength(3));

    // Ответ на самый первый вопрос пришёл поздно: он от прежней сборки, его не записываем.
    phone.questions[0].complete(_info);
    await tester.pump();
    expect(container.read(pushInfoProvider), isNull, reason: 'ответ прежней сборки не записан');
    // Ответ на второй — «push нет»: от прежней сборки повтор не заводится.
    phone.questions[1].complete(null);
    await tester.pump();
    // Ответ на нынешний — тоже «push нет»: повтор заводится, и он один.
    phone.questions[2].complete(null);
    await tester.pump();
    expect(container.read(pushInfoProvider), isNull);

    await tester.pump(const Duration(seconds: 16));
    expect(phone.questions, hasLength(4), reason: 'через 15 секунд телефон спросили снова — один раз, а не дважды');
    phone.questions[3].complete(_info);
    await tester.pump();
    expect(container.read(pushInfoProvider), _info, reason: 'ответ нынешней сборки записан');
    // Сведения есть — больше не спрашиваем. Лишний таймер от прежней сборки спросил бы ещё раз.
    await tester.pump(const Duration(minutes: 10));
    expect(phone.questions, hasLength(4), reason: 'второго таймера повтора нет');

    watch.close();
    container.dispose();
  });
}

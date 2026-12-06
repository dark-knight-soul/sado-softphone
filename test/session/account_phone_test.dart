// Телефон для учётной записи (session/account_phone.dart): у настоящей — сам телефон, у демонстрации —
// заменители. Остальной код про демонстрацию не знает и берёт то, что ему дали.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sado/core/models/account.dart';
import 'package:sado/core/models/push_info.dart';
import 'package:sado/platform/phone_providers.dart';
import 'package:sado/session/account_phone.dart';
import 'package:sado/session/password_store.dart';
import 'package:sado/session/session_controller.dart';

import '../support/fakes.dart';
import '../support/pump_app.dart';
import '../support/spy_engine.dart';

const _demo = Account(server: 'demo', number: '1003');
const _real = Account(server: 'sado.test', number: '1003');
const _push = PushInfo(provider: 'fcm', project: 'my-pbx', token: 'device-token-1');

void main() {
  late RecordingKeeper phone;
  late MemoryPasswordStore passwords;
  late ProviderContainer container;

  setUp(() {
    phone = RecordingKeeper()
      ..push = _push
      ..systemCalls = true;
    passwords = MemoryPasswordStore('secret');
    container = ProviderContainer(
      overrides: [callKeeperProvider.overrideWithValue(phone), passwordStoreProvider.overrideWithValue(passwords)],
    );
    addTearDown(container.dispose);
  });

  test('настоящая учётная запись (и «никто не вошёл») — сам телефон и его защищённое хранилище', () {
    expect(container.read(passwordStoreForProvider)(_real), same(passwords));
    for (final account in [_real, null]) {
      expect(container.read(phonePushForProvider)(account), same(phone));
      expect(container.read(callServiceForProvider)(account), same(phone));
      expect(container.read(phoneCallSystemForProvider)(account), same(phone));
    }
  });

  test('демонстрация: пароля нет — читается пустой, на телефон ничего не пишется и не стирается', () async {
    final store = container.read(passwordStoreForProvider)(_demo);
    expect(await store.read(), '');
    await store.write('что угодно');
    await store.clear();
    expect(passwords.value, 'secret', reason: 'защищённое хранилище телефона не тронуто');
    expect(passwords.clears, 0);
  });

  test('демонстрация: push нет, даже если на телефоне он есть', () async {
    final push = container.read(phonePushForProvider)(_demo);
    expect(await push.pushInfo(), isNull);
    expect(await push.takePushWake(), isFalse);
  });

  test('демонстрация: звонок телефон показывает как обычно, а о пропущенных не уведомляет', () async {
    final service = container.read(callServiceForProvider)(_demo);
    await service.ring(title: 'Азиз', text: 'Входящий', acceptLabel: 'Ответить', declineLabel: 'Отклонить');
    await service.show(title: 'Азиз', text: 'Разговор', hangUpLabel: 'Завершить');
    await service.missed(title: 'Пропущенный звонок', text: 'Азиз');
    await service.hide();
    expect(phone.log, ['ring: Азиз | Входящий | Ответить | Отклонить', 'show: Азиз | Разговор | Завершить', 'hide']);

    // Кнопки уведомления работают: «Ответить» в шторке доходит до того, кто подписан через заменитель.
    var accepted = 0;
    final unsubscribe = service.onAccept.listen((_) => accepted++);
    phone.onAccept.emit(null);
    unsubscribe();
    expect(accepted, 1);
  });

  test('демонстрация: системе звонков телефона ничего не сообщаем, режим «Системные звонки» не действует', () async {
    final system = container.read(phoneCallSystemForProvider)(_demo);
    expect(await system.systemCallsSupported(), isFalse);
    await system.systemCallStart(id: 1, number: '1002', incoming: true);
    expect(phone.system, isEmpty);
  });

  test('заменитель для каждого вида учётной записи — один и тот же: подписка на вошедшего не дёргается зря', () {
    final callService = container.read(callServiceForProvider);
    expect(callService(_demo), same(callService(const Account(server: 'DEMO', number: '1004'))));
    final push = container.read(phonePushForProvider);
    expect(push(_demo), same(push(_demo)));
    final system = container.read(phoneCallSystemForProvider);
    expect(system(_demo), same(system(_demo)));
  });

  testWidgets('вход в демонстрацию: пароль на телефон не пишется, push на АТС не уходит', (tester) async {
    final engine = SpyEngine();
    final app = await pumpApp(
      tester,
      saved: {'lang': 'ru', 'pushWake': true},
      engine: (_) => engine,
      keeper: RecordingKeeper()..push = _push,
    );
    await tester.ensureVisible(find.byKey(const Key('login.demo')));
    await tester.tap(find.byKey(const Key('login.demo')));
    await tester.pumpAndSettle();
    expect(containerOf(tester).read(sessionProvider)?.isDemo, isTrue);
    expect(app.passwords.value, isNull, reason: 'у демонстрации пароля нет — в хранилище телефона пусто');
    // Подключение при входе — без push; после входа заново с push не регистрируемся.
    expect(engine.connectedWith, [null]);
  });
}

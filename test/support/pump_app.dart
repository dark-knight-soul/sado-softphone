import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sado/app/app.dart';
import 'package:sado/app/bootstrap.dart';
import 'package:sado/core/models/account.dart';
import 'package:sado/features/contacts/state/directory_client_provider.dart';
import 'package:sado/platform/phone_providers.dart';
import 'package:sado/session/engine_factory_provider.dart';
import 'package:sado/session/password_store.dart';
import 'package:sado/sip/call_engine.dart';
import 'package:sado/sip/demo_engine.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';

/// Приложение в тесте, собранное так же, как в `main()`: провайдеры и фоновая работа — из
/// `app/bootstrap.dart`, поверх них корневой виджет. Отличие одно: когда виджет убирают (конец теста или
/// повторный запуск), провайдеры закрываются — как будто приложение завершилось.
///
/// [overrides] — подмены вместо телефона, АТС и защищённого хранилища. Настоящий SIP в тестах
/// не используется: среди подмен всегда должен быть движок-имитация (`engineFactoryProvider`).
class TestApp extends StatefulWidget {
  const TestApp({super.key, required this.prefs, this.overrides = const []});

  final SharedPreferences prefs;
  final List<Override> overrides;

  @override
  State<TestApp> createState() => _TestAppState();
}

class _TestAppState extends State<TestApp> {
  late final ProviderContainer _container = createAppContainer(prefs: widget.prefs, overrides: widget.overrides);

  @override
  void dispose() {
    _container.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => UncontrolledProviderScope(container: _container, child: const SadoApp());
}

/// Подделки, которые стоят в запущенном приложении вместо телефона, справочника АТС и защищённого
/// хранилища, — чтобы тест мог посмотреть, о чём их просили, и изобразить событие «от телефона».
///
/// У каждого запуска они свои: их возвращает [pumpApp], общих переменных нет.
class PumpedApp {
  const PumpedApp({required this.keeper, required this.directory, required this.passwords});

  /// «Телефон»: записывает просьбы приложения (`keeper.log`) и сообщает ему события (`keeper.onAccept.emit(null)`).
  final RecordingKeeper keeper;

  /// Справочник АТС: что он отвечает и сколько раз его спрашивали.
  final FakeDirectory directory;

  /// Где лежит пароль от номера.
  final MemoryPasswordStore passwords;
}

/// Запускает приложение. Настоящий SIP в тестах не используется: движок всегда имитация,
/// пароль хранится в памяти.
///
/// Что «телефон» и справочник ответят приложению при запуске, тест задаёт заранее и передаёт сюда готовую
/// подделку: `keeper: RecordingKeeper()..pendingDial = '1004'`, `directory: FakeDirectory(reply: …)`.
/// [overrides] — подмены сверх обычных (например, адресная книга телефона или проверка обновлений).
/// [wrapPrefs] — обёртка над хранилищем настроек (например, такая, что не даёт записать какой-то ключ).
Future<PumpedApp> pumpApp(
  WidgetTester tester, {
  Map<String, Object> saved = const {},
  CallEngine Function(Account)? engine,
  String? savedPassword,
  Size size = const Size(390, 844),
  RecordingKeeper? keeper,
  FakeDirectory? directory,
  List<Override> overrides = const [],
  SharedPreferences Function(SharedPreferences prefs)? wrapPrefs,
}) async {
  SharedPreferences.setMockInitialValues(saved);
  final real = await SharedPreferences.getInstance();
  final prefs = wrapPrefs?.call(real) ?? real;
  final app = PumpedApp(
    keeper: keeper ?? RecordingKeeper(),
    directory: directory ?? FakeDirectory(),
    passwords: MemoryPasswordStore(savedPassword),
  );
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    TestApp(
      key: UniqueKey(),
      prefs: prefs,
      overrides: [
        passwordStoreProvider.overrideWithValue(app.passwords),
        engineFactoryProvider.overrideWithValue(engine ?? (_) => DemoEngine()),
        callKeeperProvider.overrideWithValue(app.keeper),
        directoryClientProvider.overrideWithValue(app.directory),
        ...overrides,
      ],
    ),
  );
  await tester.pumpAndSettle();
  return app;
}

/// Демонстрационная учётная запись: с образцом контактов и истории.
const demoAccount = <String, Object>{'account.server': 'demo', 'account.number': '1003', 'lang': 'ru'};

/// Обычная учётная запись (в тестах её звонки тоже ведёт имитация).
const realAccount = <String, Object>{'account.server': 'sado.test', 'account.number': '1003', 'lang': 'ru'};

/// Провайдеры запущенного приложения — чтобы тест мог прочитать состояние или вызвать контроллер напрямую.
ProviderContainer containerOf(WidgetTester tester) => ProviderScope.containerOf(tester.element(find.byType(SadoApp)));

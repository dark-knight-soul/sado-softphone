// Справочник сотрудников: по требованию приложение спрашивает его, когда человек открывает вкладку
// «Контакты», а не при запуске (экран контактов строится вместе с главным экраном, ещё до всякого нажатия).
import 'package:flutter_test/flutter_test.dart';
import 'package:sado/core/models/account.dart';
import 'package:sado/core/models/push_info.dart';
import 'package:sado/sip/demo_engine.dart';
import 'package:sado/sip/models/link_status.dart';

import '../support/actions.dart';
import '../support/fakes.dart';
import '../support/pump_app.dart';

/// Движок, который не выходит на связь. Так видно ровно то, что делает экран: когда связь есть,
/// справочник и без экрана спрашивается сам — при каждом выходе на связь.
class _OfflineEngine extends DemoEngine {
  @override
  Future<LinkStatus> connect(Account account, String password, {bool keepTrying = false, PushInfo? push}) async {
    const result = LinkStatus(LinkState.failed, LinkError.network);
    linkState.value = result;
    return result;
  }
}

Future<void> _open(WidgetTester tester, AppTab tab) async {
  await tester.tap(find.byKey(tabKey(tab)));
  await tester.pumpAndSettle();
}

/// Справочник АТС текущего теста (его создаёт `pumpApp`).
late FakeDirectory directory;

/// Сколько раз приложение обращалось к серверу справочника (подделка в тестах отвечает «справочника нет»,
/// поэтому дальше пробы дело не идёт и пароль не отправляется).
int get _requests => directory.probes + directory.fetches.length;

void main() {
  testWidgets('при запуске справочник не запрашивается; открыли «Контакты» — запрашивается', (tester) async {
    directory = (await pumpApp(
      tester,
      saved: realAccount,
      savedPassword: 'secret',
      engine: (_) => _OfflineEngine(),
    )).directory;
    await tester.pump(const Duration(seconds: 2));
    expect(_requests, 0, reason: 'главный экран построен, но контакты никто не открывал');

    // Другие вкладки справочник тоже не трогают.
    await _open(tester, AppTab.history);
    await _open(tester, AppTab.more);
    await tester.pump(const Duration(seconds: 2));
    expect(_requests, 0);

    await _open(tester, AppTab.contacts);
    await tester.pump(const Duration(milliseconds: 100));
    expect(directory.probes, 1, reason: 'вкладку открыли — спросили');
    expect(tester.takeException(), isNull);
  });

  testWidgets('повторное нажатие на уже открытую вкладку нового запроса не делает', (tester) async {
    directory = (await pumpApp(
      tester,
      saved: realAccount,
      savedPassword: 'secret',
      engine: (_) => _OfflineEngine(),
    )).directory;
    // Сервер не отвечает (нет сети): тогда приложение пробует снова при каждом следующем обращении,
    // и по числу проб видно, сколько раз экран о справочнике попросил.
    directory.isDirectory = null;
    await _open(tester, AppTab.contacts);
    await tester.pump(const Duration(milliseconds: 100));
    expect(directory.probes, 1);

    await tester.pump(const Duration(minutes: 5));
    await _open(tester, AppTab.contacts);
    await tester.pump(const Duration(milliseconds: 100));
    expect(directory.probes, 1, reason: 'вкладка и так открыта');

    // Ушли и вернулись — спросили снова.
    await _open(tester, AppTab.dial);
    await _open(tester, AppTab.contacts);
    await tester.pump(const Duration(milliseconds: 100));
    expect(directory.probes, 2);

    // Но не чаще раза в минуту: это правило самого справочника, оно осталось прежним.
    await _open(tester, AppTab.dial);
    await _open(tester, AppTab.contacts);
    await tester.pump(const Duration(milliseconds: 100));
    expect(directory.probes, 2);
  });

  testWidgets('в демонстрации справочника нет — запросов нет и при открытии вкладки', (tester) async {
    directory = (await pumpApp(tester, saved: demoAccount)).directory;
    await _open(tester, AppTab.contacts);
    await tester.pump(const Duration(milliseconds: 100));
    expect(_requests, 0);
  });
}

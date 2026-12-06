// Помощник «перепроверка при возврате в приложение» — на нём держатся строки настроек с разрешениями.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sado/core/widgets/recheck_on_resume.dart';

/// Виджет-образец: считает, сколько раз его попросили перепроверить состояние.
class _Probe extends StatefulWidget {
  const _Probe(this.onRecheck);

  final VoidCallback onRecheck;

  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> with RecheckOnResume<_Probe> {
  @override
  void recheck() => widget.onRecheck();

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

void main() {
  testWidgets('проверяет при появлении и при каждом возврате в приложение', (tester) async {
    // Тесты идут в одном процессе: возвращаем приложению обычное состояние, что бы ни случилось.
    addTearDown(() => tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed));
    var count = 0;
    await tester.pumpWidget(_Probe(() => count++));
    expect(count, 1, reason: 'первый раз — сразу при появлении');

    // Перерисовка сама по себе ничего не перепроверяет.
    await tester.pumpWidget(_Probe(() => count++));
    expect(count, 1);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    expect(count, 1, reason: 'ушли из приложения — проверять нечего');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(count, 2, reason: 'вернулись');

    // Свернули совсем и вернулись.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    expect(count, 2);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(count, 3);

    // Система иногда присылает «вернулись» дважды подряд — перепроверяем оба раза, это безвредно.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(count, 4);
  });

  testWidgets('после того как виджет убрали, больше не проверяет', (tester) async {
    addTearDown(() => tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed));
    var count = 0;
    await tester.pumpWidget(_Probe(() => count++));
    expect(count, 1);

    await tester.pumpWidget(const SizedBox.shrink());
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(count, 1);
  });

  testWidgets('у каждого виджета свой наблюдатель', (tester) async {
    addTearDown(() => tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed));
    var first = 0;
    var second = 0;
    await tester.pumpWidget(Column(children: [_Probe(() => first++), _Probe(() => second++)]));
    expect((first, second), (1, 1));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect((first, second), (2, 2));
  });
}

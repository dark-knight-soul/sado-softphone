import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/l10n/strings.dart';
import '../core/theme/sado_icons.dart';
import '../core/theme/sado_style.dart';
import '../features/account/state/setup_request_controller.dart';
import '../features/calls/state/call_controller.dart';
import '../features/calls/state/missed_calls_controller.dart';
import '../features/contacts/state/directory_controller.dart';
import '../features/contacts/ui/contacts_screen.dart';
import '../features/dialer/state/dial_request_controller.dart';
import '../features/dialer/ui/dialer_screen.dart';
import '../features/history/state/history_request_controller.dart';
import '../features/history/ui/history_screen.dart';
import '../features/settings/ui/settings_screen.dart';
import 'home_header.dart';
import 'home_nav_bar.dart';

/// Основа приложения после входа: вкладки и нижнее меню.
/// Порядок вкладок задаёт стиль (у «Купертино» и «Материала» он свой, как в их звонилках).
/// Шапка главного экрана лежит в `home_header.dart`, нижнее меню — в `home_nav_bar.dart`.
class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> {
  AppTab _tab = AppTab.dial;

  @override
  void initState() {
    super.initState();
    ref.read(missedCallsProvider.notifier).listOpened(false);
    // Номер из ссылки tel:/sip: — открываем экран набора. Сам номер подставит и сотрёт запрос экран набора.
    // fireImmediately: запрос мог прийти раньше, чем это окно построилось.
    ref.listenManual(dialRequestProvider, (_, next) {
      if (next != null && _tab != AppTab.dial) _show(AppTab.dial);
    }, fireImmediately: true);
    // Нажали на уведомление о пропущенном — открываем историю. После кадра: пока окно строится, менять состояние нельзя.
    ref.listenManual(historyRequestProvider, (_, asked) {
      if (!asked) return;
      unawaited(
        Future.microtask(() {
          if (!mounted) return;
          ref.read(historyRequestProvider.notifier).clear();
          // Открытое нижнее окно закрыло бы историю, а пропущенные уже считались бы прочитанными.
          Navigator.of(context).popUntil((route) => route.isFirst);
          _show(AppTab.history);
        }),
      );
    }, fireImmediately: true);
    // Ссылка настройки, когда вход уже выполнен: учётную запись не трогаем, только объясняем, что делать.
    // Сообщение и очистка — после кадра: при fireImmediately окно ещё строится и не может искать ScaffoldMessenger.
    ref.listenManual(setupRequestProvider, (_, next) {
      if (next == null) return;
      unawaited(
        Future.microtask(() {
          if (!mounted) return;
          ref.read(setupRequestProvider.notifier).clear();
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text(S.of(context).setupSignedIn)));
        }),
      );
    }, fireImmediately: true);
  }

  void _open(AppTab tab) {
    // Открыли контакты — самое время обновить справочник сотрудников. Спрашиваем именно здесь, а не когда
    // строится экран контактов: он строится вместе с главным экраном, ещё при запуске. Чаще раза в минуту
    // справочник к АТС не обратится — за этим он следит сам.
    if (tab == AppTab.contacts && _tab != AppTab.contacts) {
      unawaited(ref.read(directoryProvider.notifier).refresh(force: true));
    }
    _show(tab);
  }

  void _show(AppTab tab) {
    setState(() => _tab = tab);
    ref.read(missedCallsProvider.notifier).listOpened(tab == AppTab.history);
  }

  /// «Позвонить» для экранов истории и контактов: сами они о звонках не знают.
  void _call(String number, {String? name}) => ref.read(callProvider.notifier).dial(number, name: name);

  /// Вкладки создаются один раз и при перестройке главного экрана не пересобираются.
  late final List<Widget> _tabs = [
    const DialerScreen(),
    HistoryScreen(onCall: _call, onPrefill: ref.read(dialRequestProvider.notifier).request),
    ContactsScreen(onCall: _call),
    const SettingsScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final ic = SadoIcons.of(context);
    final style = SadoStyle.of(context);
    // В духе Material Design: внизу только «Главная» и «Клавиатура»; контакты и настройки открываются
    // из верхней строки главного экрана.
    final unifiedHome = style.unifiedHome;
    final missed = ref.watch(missedCallsProvider).length;
    // Кнопка нижнего меню: вкладка, её значок и подпись.
    (AppTab, IconData, String) item(AppTab tab) => switch (tab) {
      AppTab.dial => (tab, ic.dialpad, unifiedHome ? s.tabKeypad : s.tabDial),
      AppTab.history => unifiedHome ? (tab, ic.home, s.tabHome) : (tab, ic.history, s.tabHistory),
      AppTab.contacts => (tab, ic.contacts, s.tabContacts),
      AppTab.more => (tab, ic.settings, s.tabMore),
    };

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            if (unifiedHome && (_tab == AppTab.history || _tab == AppTab.contacts)) HomeHeader(tab: _tab, onTab: _open),
            // IndexedStack держит вкладки «живыми»: набранный номер и поиск не сбрасываются при переходах.
            // Порядок здесь постоянный — меняется только порядок кнопок в меню.
            Expanded(
              child: IndexedStack(index: _tab.index, children: _tabs),
            ),
          ],
        ),
      ),
      bottomNavigationBar: HomeNavBar(
        // В стиле «Материал» всё, кроме клавиатуры, считается «Главной».
        current: unifiedHome && _tab != AppTab.dial ? AppTab.history : _tab,
        onTap: _open,
        marks: {if (missed > 0) AppTab.history: missed == 1 ? s.missedCallTitle : s.missedCallsTitle(missed)},
        items: [for (final tab in style.tabs) item(tab)],
      ),
    );
  }
}

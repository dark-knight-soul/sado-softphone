import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/strings.dart';
import '../../../core/widgets/screen_title.dart';
import '../../../session/session_controller.dart';
import 'widgets/about_section.dart';
import 'widgets/account_section.dart';
import 'widgets/appearance_section.dart';
import 'widgets/background_section.dart';
import 'widgets/demo_section.dart';
import 'widgets/general_section.dart';

/// Вкладка «Ещё»: стиль, тема, язык, учётная запись.
///
/// Сам экран только расставляет разделы по порядку. Каждый раздел — свой виджет в `widgets/`; он отдаёт
/// свои строки в общий прокручиваемый список (как `SliverList`), поэтому строки по-прежнему строятся
/// по одной, только когда до них докрутили.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final account = ref.watch(sessionProvider);

    return CustomScrollView(
      key: const Key('settings.list'),
      slivers: [
        SliverList.list(children: [ScreenTitle(s.settings)]),
        const AppearanceSection(),
        GeneralSection(account: account),
        // Звонки в фоне — только у настоящей учётной записи: в демонстрации связи с АТС нет.
        if (account != null && !account.isDemo) const BackgroundSection(),
        if (account != null) AccountSection(account: account),
        if (account?.isDemo ?? false) const DemoSection(),
        // Последним, чтобы служебный раздел не отодвигал настройки, которые меняют чаще.
        const AboutSection(),
        // Запас под последней строкой.
        const SliverPadding(padding: EdgeInsets.only(bottom: 24)),
      ],
    );
  }
}

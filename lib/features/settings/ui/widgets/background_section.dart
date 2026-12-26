import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/strings.dart';
import '../../../../core/settings/settings_controller.dart';
import '../../../../core/widgets/section_label.dart';
import '../../../../platform/phone_settings_provider.dart';
import '../../../../session/push_info_controller.dart';
import '../../../calls/state/system_calls_supported_provider.dart';
import 'autostart_row.dart';
import 'battery_row.dart';
import 'permission_row.dart';
import 'setting_note.dart';
import 'setting_switch.dart';

/// Раздел настроек «Звонки в фоне»: принимать ли звонки при свёрнутом приложении, «будить по звонку»,
/// «Системные звонки» и то, что для этого нужно от телефона (батарея, автозапуск, разрешения).
/// Показывается только у настоящей учётной записи.
class BackgroundSection extends ConsumerWidget {
  const BackgroundSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final background = ref.watch(settingsProvider.select((v) => v.backgroundLink));
    final pushWake = ref.watch(settingsProvider.select((v) => v.pushWake));
    final systemCalls = ref.watch(settingsProvider.select((v) => v.systemCalls));
    final controller = ref.read(settingsProvider.notifier);
    final phoneSettings = ref.watch(phoneSettingsProvider);

    return SliverList.list(
      children: [
        SectionLabel(s.background),
        SettingSwitch(
          key: const Key('settings.background'),
          title: s.background,
          value: background,
          onChanged: controller.setBackgroundLink,
          onLabel: s.backgroundOn,
          offLabel: s.backgroundOff,
          onFirst: true,
        ),
        SettingNote(s.backgroundNote),
        // «Будить по звонку» — только когда звонки в фоне включены и на телефоне есть push.
        if (background && (ref.watch(pushAvailableProvider).value ?? false)) ...[
          SectionLabel(s.pushWake),
          SettingSwitch(
            key: const Key('settings.pushWake'),
            title: s.pushWake,
            value: pushWake,
            onChanged: controller.setPushWake,
          ),
          SettingNote(s.pushWakeNote),
        ],
        // Пробный режим виден только там, где телефон это умеет.
        if (ref.watch(systemCallsSupportedProvider).value ?? false) ...[
          SectionLabel(s.systemCalls),
          SettingSwitch(
            key: const Key('settings.systemCalls'),
            title: s.systemCalls,
            value: systemCalls,
            onChanged: controller.setSystemCalls,
          ),
          SettingNote(s.systemCallsNote),
        ],
        if (background) ...[
          const BatteryRow(),
          const AutostartRow(),
          // Уведомления могли запретить; с Android 14 отдельно разрешается и экран звонка поверх блокировки.
          PermissionRow(
            key: const Key('settings.notifications'),
            allowed: phoneSettings.notificationsAllowed,
            open: phoneSettings.openNotificationSettings,
            ask: s.notifAsk,
            note: s.notifNote,
          ),
          PermissionRow(
            key: const Key('settings.fullScreen'),
            allowed: phoneSettings.canFullScreenIntent,
            open: phoneSettings.openFullScreenSettings,
            ask: s.fullScreenAsk,
            note: s.fullScreenNote,
          ),
        ],
      ],
    );
  }
}

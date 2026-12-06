import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/strings.dart';
import '../../../../core/settings/settings_controller.dart';
import '../../../../core/theme/sado_style.dart';
import '../../../../core/theme/style_ids.dart';
import '../../../../core/theme/styles.dart';
import '../../../../core/widgets/section_label.dart';
import '../../../../core/widgets/segmented.dart';
import 'app_icon_row.dart';
import 'style_card.dart';

/// Раздел настроек «Оформление»: стиль, тема (светлая или тёмная), набор значков и значок приложения.
class AppearanceSection extends ConsumerWidget {
  const AppearanceSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final style = SadoStyle.of(context);
    final styleId = ref.watch(settingsProvider.select((v) => v.styleId));
    final themeMode = ref.watch(settingsProvider.select((v) => v.themeMode));
    final iconSet = ref.watch(settingsProvider.select((v) => v.iconSet));
    final controller = ref.read(settingsProvider.notifier);
    // У «Ночи» светлая и тёмная палитры совпадают — переключать тему нет смысла.
    final alwaysDark = identical(style.spec.light, style.spec.dark);

    return SliverList.list(
      children: [
        SectionLabel(s.style),
        SizedBox(
          // Образец стиля (96), просвет (8) и подпись под ним. При обычном шрифте это 128, как и было;
          // с крупным шрифтом телефона подпись выше — растёт и ряд, иначе она не помещалась бы.
          height: 112 + MediaQuery.textScalerOf(context).scale(16),
          child: ListView.separated(
            key: const Key('settings.styles'),
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: sadoStyles.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, i) {
              final spec = sadoStyles[i];
              return StyleCard(
                key: Key('style.${spec.id.name}'),
                spec: spec,
                name: s.styleName(spec.id),
                selected: spec.id == styleId,
                onTap: () => controller.setStyle(spec.id),
              );
            },
          ),
        ),
        SectionLabel(s.theme),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: alwaysDark
              ? Text(s.themeAlwaysDark, style: TextStyle(fontSize: 14, color: style.palette.muted))
              : Segmented<AppThemeMode>(
                  options: {
                    AppThemeMode.system: s.themeSystem,
                    AppThemeMode.light: s.themeLight,
                    AppThemeMode.dark: s.themeDark,
                  },
                  selected: themeMode,
                  onChanged: controller.setThemeMode,
                  groupLabel: s.theme,
                ),
        ),
        SectionLabel(s.iconSet),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Segmented<IconSetId>(
            key: const Key('settings.icons'),
            options: {
              IconSetId.outlined: s.iconsOutlined,
              IconSetId.filled: s.iconsFilled,
              IconSetId.rounded: s.iconsRounded,
            },
            selected: iconSet,
            onChanged: controller.setIconSet,
            groupLabel: s.iconSet,
          ),
        ),
        const AppIconRow(),
      ],
    );
  }
}

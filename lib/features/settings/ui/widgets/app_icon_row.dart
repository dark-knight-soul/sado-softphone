import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/strings.dart';
import '../../../../core/theme/sado_style.dart';
import '../../../../core/theme/style_ids.dart';
import '../../../../core/widgets/section_label.dart';
import '../../../../platform/phone_settings_provider.dart';

/// Выбор значка приложения на рабочем столе: по одному значку на каждый стиль оформления.
/// На устройствах, где значок сменить нельзя, раздела нет.
class AppIconRow extends ConsumerStatefulWidget {
  const AppIconRow({super.key});

  @override
  ConsumerState<AppIconRow> createState() => _AppIconRowState();
}

class _AppIconRowState extends ConsumerState<AppIconRow> {
  /// Имена значков: шесть по стилям и два с надписью SADO; картинки лежат в assets/app_icons.
  static const _names = ['emerald', 'night', 'air', 'sunset', 'cupertino', 'material', 'sado', 'sadodark'];

  String? _current;

  @override
  void initState() {
    super.initState();
    unawaited(
      ref.read(phoneSettingsProvider).appIcon().then((value) {
        if (mounted) setState(() => _current = value);
      }),
    );
  }

  /// Название значка для озвучки экрана: у значков стилей — имя стиля, у двух с надписью — «SADO».
  String _label(S s, String name) => switch (SadoStyleId.values.asNameMap()[name]) {
    final id? => s.styleName(id),
    null => name == 'sadodark' ? 'SADO · ${s.themeDark}' : 'SADO',
  };

  Future<void> _pick(String name) async {
    if (name == _current) return;
    setState(() => _current = name);
    await ref.read(phoneSettingsProvider).setAppIcon(name);
  }

  @override
  Widget build(BuildContext context) {
    final current = _current;
    if (current == null) return const SizedBox.shrink();
    final s = S.of(context);
    final p = SadoStyle.of(context).palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionLabel(s.appIcon),
        SizedBox(
          height: 68,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: _names.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (context, i) {
              final name = _names[i];
              // Для озвучки экрана: значок — кнопка с названием, и какой из значков выбран (на экране это
              // видно только по рамке).
              return Semantics(
                button: true,
                selected: name == current,
                inMutuallyExclusiveGroup: true,
                label: _label(s, name),
                child: GestureDetector(
                  key: Key('appIcon.$name'),
                  onTap: () => _pick(name),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: name == current ? p.accent : Colors.transparent, width: 2.5),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Image.asset(
                        'assets/app_icons/$name.png',
                        width: 55,
                        height: 55,
                        excludeFromSemantics: true,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

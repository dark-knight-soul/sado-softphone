import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/strings.dart';
import '../../../../core/widgets/segmented.dart';

/// Настройка «включено / выключено»: переключатель из двух вариантов во всю ширину списка.
/// Подзаголовок над ним — `SectionLabel`, пояснение под ним — `SettingNote`.
class SettingSwitch extends StatelessWidget {
  const SettingSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.title,
    this.onLabel,
    this.offLabel,
    this.onFirst = false,
  });

  final bool value;
  final ValueChanged<bool> onChanged;

  /// Название настройки — то же, что в подзаголовке над переключателем. Нужно озвучке экрана: она читает
  /// вариант отдельно от подзаголовка, и с названием это «Не беспокоить: Выключено», а не просто «Выключено».
  /// null — без названия.
  final String? title;

  /// Свои подписи вариантов; null — общие «Включено» и «Выключено».
  final String? onLabel;
  final String? offLabel;

  /// Вариант «включено» стоит слева (по умолчанию слева «выключено»).
  final bool onFirst;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final off = offLabel ?? s.switchOff;
    final on = onLabel ?? s.switchOn;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Segmented<bool>(
        options: onFirst ? {true: on, false: off} : {false: off, true: on},
        selected: value,
        onChanged: onChanged,
        groupLabel: title,
      ),
    );
  }
}

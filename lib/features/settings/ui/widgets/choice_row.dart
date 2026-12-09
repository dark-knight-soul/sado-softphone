import 'package:material_ui/material_ui.dart';

import '../../../../core/widgets/sheet_option.dart';
import '../../../../core/widgets/sheet_title.dart';
import 'value_row.dart';

/// Строка настройки с выбором из списка: слева название, справа текущее значение.
/// По нажатию снизу выезжает список вариантов.
class ChoiceRow<T> extends StatelessWidget {
  const ChoiceRow({
    super.key,
    required this.title,
    required this.options,
    required this.selected,
    required this.onChanged,
    this.localeOf,
  });

  final String title;

  /// Значение → подпись, в порядке показа.
  final Map<T, String> options;
  final T selected;
  final ValueChanged<T> onChanged;

  /// На каком языке написан вариант, если не на языке приложения (список языков); null — на нём.
  final Locale? Function(T value)? localeOf;

  Future<void> _pick(BuildContext context) async {
    final picked = await showModalBottomSheet<T>(
      context: context,
      // Длинный список (языки) выше половины экрана: разрешаем окну расти и прокручиваться.
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            SheetTitle(title, padding: SheetTitle.listPadding),
            for (final entry in options.entries)
              SheetOption(
                title: entry.value,
                selected: entry.key == selected,
                locale: localeOf?.call(entry.key),
                onTap: () => Navigator.of(context).pop(entry.key),
              ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
    if (picked != null) onChanged(picked);
  }

  @override
  Widget build(BuildContext context) {
    return ValueRow(title: title, value: options[selected] ?? '', onTap: () => _pick(context));
  }
}

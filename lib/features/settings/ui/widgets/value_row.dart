import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/sado_icons.dart';
import '../../../../core/theme/sado_style.dart';

/// Строка настройки «название — значение — стрелка»: слева что это, справа что выбрано сейчас.
/// По нажатию открывается выбор (список вариантов, окно телефона с мелодиями).
class ValueRow extends StatelessWidget {
  const ValueRow({super.key, required this.title, required this.value, required this.onTap, this.valueKey});

  final String title;
  final String value;
  final VoidCallback onTap;

  /// Ключ надписи со значением — чтобы тест мог её прочитать.
  final Key? valueKey;

  @override
  Widget build(BuildContext context) {
    final p = SadoStyle.of(context).palette;
    // Для озвучки экрана: строка — кнопка (на вид это понятно по стрелке справа).
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 10, 14),
          child: Row(
            children: [
              // Название тоже может сжиматься: на узком экране с крупным системным шрифтом или длинным языком
              // оно иначе вытесняло бы значение за край строки.
              Flexible(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 16, color: p.text),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  value,
                  key: valueKey,
                  textAlign: TextAlign.end,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 15, color: p.muted),
                ),
              ),
              Icon(SadoIcons.of(context).chevron, color: p.muted),
            ],
          ),
        ),
      ),
    );
  }
}

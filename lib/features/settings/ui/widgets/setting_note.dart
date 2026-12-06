import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/sado_style.dart';

/// Пояснение под настройкой: мелкий приглушённый текст («что будет, если включить»).
class SettingNote extends StatelessWidget {
  const SettingNote(this.text, {super.key, this.padding = const EdgeInsets.fromLTRB(20, 10, 20, 0)});

  final String text;

  /// Отступы вокруг текста; по умолчанию — как под переключателем.
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final p = SadoStyle.of(context).palette;
    return Padding(
      padding: padding,
      child: Text(text, style: TextStyle(fontSize: 13, color: p.muted, height: 1.4)),
    );
  }
}

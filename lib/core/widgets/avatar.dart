import 'package:material_ui/material_ui.dart';

import '../theme/sado_icons.dart';
import '../theme/sado_style.dart';

/// Аватар с инициалами. Для номера без имени показывает значок человека.
class Avatar extends StatelessWidget {
  const Avatar({super.key, this.name, this.icon, this.size = 44, this.background, this.foreground});

  final String? name;
  final IconData? icon;
  final double size;
  final Color? background;
  final Color? foreground;

  static String initials(String name) {
    final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return '';
    final letters = words.take(2).map((w) => w.characters.first.toUpperCase()).join();
    return RegExp(r'^[\d+*#]').hasMatch(letters) ? '' : letters;
  }

  @override
  Widget build(BuildContext context) {
    final style = SadoStyle.of(context);
    final p = style.palette;
    final fg = foreground ?? p.accent;
    final text = icon == null && name != null ? initials(name!) : '';
    // Аватар — украшение: имя всегда написано рядом, а инициалы в озвучке звучали бы перед ним лишним «А К».
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: background ?? p.accent.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(style.squareAvatars ? size * 0.3 : size / 2),
        ),
        child: text.isEmpty
            ? Icon(icon ?? SadoIcons.of(context).person, size: size * 0.5, color: fg)
            : Text(
                text,
                style: TextStyle(fontSize: size * 0.36, fontWeight: FontWeight.w600, color: fg, height: 1),
              ),
      ),
    );
  }
}

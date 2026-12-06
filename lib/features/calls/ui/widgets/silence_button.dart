import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/strings.dart';
import '../../../../core/theme/sado_icons.dart';
import '../../../../core/theme/sado_style.dart';

/// «Без звука» на входящем: мелодия и вибрация замолкают, звонок продолжает идти.
/// В стиле «Материал» это «чип» над кнопкой ответа ([chip]), в остальных — кнопка-надпись со значком.
class SilenceButton extends StatelessWidget {
  const SilenceButton({super.key, required this.palette, required this.chip, required this.onTap});

  final CallPalette palette;

  /// Вид «чипа» в духе Material Design.
  final bool chip;

  /// null — звук уже выключен: кнопка бледнеет и не нажимается.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final c = palette;
    final ic = SadoIcons.of(context);
    final silenced = onTap == null;
    if (!chip) {
      return TextButton.icon(
        key: const Key('call.silence'),
        onPressed: onTap,
        style: TextButton.styleFrom(foregroundColor: c.text, disabledForegroundColor: c.muted.withValues(alpha: 0.5)),
        icon: Icon(ic.silent, size: 20),
        label: Text(s.silent),
      );
    }
    // Для озвучки экрана чип — кнопка, как и кнопка-надпись выше; когда звук уже выключен — выключенная
    // (на экране это видно только по бледному цвету).
    return Semantics(
      container: true,
      button: true,
      enabled: !silenced,
      child: Material(
        // В тёмной теме в стиле «Материал» чип светлее фона (как дорожка ответа), в светлой — белый.
        color: ThemeData.estimateBrightnessForColor(c.bg) == Brightness.dark ? (c.sheet ?? c.surface) : c.surface,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const Key('call.silence'),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 15),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(ic.silent, size: 20, color: silenced ? c.muted.withValues(alpha: 0.5) : c.text),
                const SizedBox(width: 10),
                Text(
                  s.silent,
                  style: TextStyle(
                    fontSize: 16,
                    height: 1.35,
                    color: silenced ? c.muted.withValues(alpha: 0.5) : c.text,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

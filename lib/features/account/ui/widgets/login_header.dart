import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/strings.dart';
import '../../../../core/theme/sado_icons.dart';
import '../../../../core/theme/sado_style.dart';

/// Верх экрана входа: значок приложения, название и строка «о чём оно».
class LoginHeader extends StatelessWidget {
  const LoginHeader({super.key});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final p = SadoStyle.of(context).palette;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 76,
          height: 76,
          decoration: BoxDecoration(color: p.accent, borderRadius: BorderRadius.circular(24)),
          child: Icon(SadoIcons.of(context).logo, color: p.onAccent, size: 40),
        ),
        const SizedBox(height: 16),
        Text(
          'SADO',
          style: TextStyle(fontSize: 30, fontWeight: FontWeight.w700, color: p.text),
        ),
        const SizedBox(height: 4),
        Text(s.tagline, style: TextStyle(fontSize: 15, color: p.muted)),
      ],
    );
  }
}

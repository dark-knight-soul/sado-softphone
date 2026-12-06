import 'package:material_ui/material_ui.dart';

import '../theme/sado_style.dart';

/// Заголовок экрана: в «Купертино» крупный, в остальных стилях обычный.
///
/// Для озвучки экрана это заголовок — отдельным элементом, чтобы признак «заголовок» не достался соседям.
class ScreenTitle extends StatelessWidget {
  const ScreenTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final style = SadoStyle.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 10),
      child: Semantics(
        container: true,
        header: true,
        child: Text(
          text,
          style: style.largeTitles
              ? TextStyle(fontSize: 32, fontWeight: FontWeight.w700, color: style.palette.text, letterSpacing: -0.5)
              : TextStyle(fontSize: 22, fontWeight: FontWeight.w600, color: style.palette.text),
        ),
      ),
    );
  }
}

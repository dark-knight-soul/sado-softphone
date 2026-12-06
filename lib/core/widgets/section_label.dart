import 'package:material_ui/material_ui.dart';

import '../theme/sado_style.dart';

/// Подзаголовок раздела в списке.
///
/// Для озвучки экрана это заголовок: по заголовкам человек со скринридером перескакивает от раздела к разделу.
/// Отдельный элемент (container) — чтобы признак «заголовок» не достался соседним строкам вместе с ним.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final style = SadoStyle.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(style.groupedLists ? 32 : 20, 18, 20, 8),
      child: Semantics(
        container: true,
        header: true,
        child: Text(text, style: TextStyle(fontSize: 13, color: style.palette.muted)),
      ),
    );
  }
}

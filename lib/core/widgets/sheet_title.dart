import 'package:material_ui/material_ui.dart';

import '../theme/sado_style.dart';

/// Заголовок нижнего листа: «Куда выводить звук», «Перевести звонок», «Новый контакт».
///
/// Для озвучки экрана это заголовок — отдельным элементом: иначе признак «заголовок» достался бы вместе
/// с ним соседним надписям листа (например, подсказке «Номер, на который перевести»).
class SheetTitle extends StatelessWidget {
  const SheetTitle(this.text, {super.key, this.padding = EdgeInsets.zero});

  /// Отступы заголовка в листе-списке: сам список идёт от края до края, а заголовок — с полями.
  static const listPadding = EdgeInsets.fromLTRB(20, 18, 20, 8);

  final String text;

  /// Отступы вокруг заголовка. По умолчанию их нет: у листа с полями и кнопками отступы общие, свои.
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Align(
        alignment: Alignment.centerLeft,
        child: Semantics(
          container: true,
          header: true,
          child: Text(
            text,
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: SadoStyle.of(context).palette.text),
          ),
        ),
      ),
    );
  }
}

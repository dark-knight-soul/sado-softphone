import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// Допуск при сравнении ширин: дробные доли пикселя от округления не должны прятать подписи.
const _tolerance = 1e-3;

/// Как [LabelsOrIconsRow] расставил кнопки.
enum LabelsArrangement {
  /// В один ряд, с подписями.
  oneRow,

  /// В несколько рядов (второй — под первым), с подписями.
  rows,

  /// В один ряд, одними значками: подписи пропали с экрана.
  iconsOnly,
}

/// Ряд кнопок «значок + подпись», который никогда не уменьшает кнопки — ни их вид, ни область нажатия
/// (в отличие от `FittedBox`, который уменьшил бы ряд целиком). Если в ширину не помещаются все кнопки
/// с подписями:
///
///  - при [wrap] кнопки переносятся в следующий ряд — ряд выше, но подписи на месте;
///  - иначе (или если даже одна кнопка с подписью шире места) подписи ([CollapsibleLabel]) пропадают у всех
///    кнопок разом, а не у одной, и остаются одни значки.
///
/// Кнопки стоят вплотную, ряды прижаты к правому краю, кнопки в ряду — по его середине по высоте.
class LabelsOrIconsRow extends MultiChildRenderObjectWidget {
  const LabelsOrIconsRow({super.key, this.wrap = false, required super.children});

  /// Можно ли переносить кнопки в следующий ряд. Нет — когда по высоте места мало: тогда лучше одни значки.
  final bool wrap;

  @override
  RenderLabelsOrIconsRow createRenderObject(BuildContext context) => RenderLabelsOrIconsRow(wrap: wrap);

  @override
  void updateRenderObject(BuildContext context, RenderLabelsOrIconsRow renderObject) => renderObject.wrap = wrap;
}

class _RowParentData extends ContainerBoxParentData<RenderBox> {}

/// Раскладка [LabelsOrIconsRow]. [arrangement] — как кнопки расставлены после последней раскладки (для тестов).
class RenderLabelsOrIconsRow extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _RowParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _RowParentData> {
  RenderLabelsOrIconsRow({this._wrap = false});

  bool _wrap;
  set wrap(bool value) {
    if (_wrap == value) return;
    _wrap = value;
    markNeedsLayout();
  }

  LabelsArrangement _arrangement = LabelsArrangement.oneRow;

  /// Как расставлены кнопки.
  LabelsArrangement get arrangement => _arrangement;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _RowParentData) child.parentData = _RowParentData();
  }

  List<RenderBox> get _children => [for (var c = firstChild; c != null; c = childAfter(c)) c];

  /// Ширина кнопки с подписью.
  static double _labeled(RenderBox child) => child.getMaxIntrinsicWidth(double.infinity);

  /// Ширина кнопки без подписи — один значок (подпись умеет пропасть совсем, см. [CollapsibleLabel]).
  static double _iconOnly(RenderBox child) => child.getMinIntrinsicWidth(double.infinity);

  /// Как расставить кнопки в ширину [maxWidth].
  LabelsArrangement _choose(double maxWidth) {
    final widths = [for (final c in _children) _labeled(c)];
    if (widths.fold(0.0, (a, b) => a + b) <= maxWidth + _tolerance) return LabelsArrangement.oneRow;
    if (_wrap && widths.every((w) => w <= maxWidth + _tolerance)) return LabelsArrangement.rows;
    return LabelsArrangement.iconsOnly;
  }

  /// Раскладывает кнопки по рядам: [sizes] — размеры кнопок по порядку. Возвращает общий размер и, если нужен
  /// [place], сообщает ему место каждой кнопки.
  static Size _flow(
    List<Size> sizes,
    double maxWidth, {
    required bool wrap,
    void Function(int index, Offset offset)? place,
  }) {
    // Ряды — номера кнопок. Новый ряд начинается, когда следующая кнопка в текущий уже не помещается.
    final rows = <List<int>>[[]];
    var rowWidth = 0.0;
    for (var i = 0; i < sizes.length; i++) {
      if (wrap && rows.last.isNotEmpty && rowWidth + sizes[i].width > maxWidth + _tolerance) {
        rows.add([]);
        rowWidth = 0;
      }
      rows.last.add(i);
      rowWidth += sizes[i].width;
    }
    double widthOf(List<int> row) => row.fold(0.0, (a, i) => a + sizes[i].width);
    double heightOf(List<int> row) => row.fold(0.0, (a, i) => math.max(a, sizes[i].height));
    final width = rows.fold(0.0, (a, row) => math.max(a, widthOf(row)));
    var y = 0.0;
    for (final row in rows) {
      final height = heightOf(row);
      if (place != null) {
        // Ряд прижат к правому краю.
        var x = width - widthOf(row);
        for (final i in row) {
          place(i, Offset(x, y + (height - sizes[i].height) / 2));
          x += sizes[i].width;
        }
      }
      y += height;
    }
    return Size(width, y);
  }

  /// Ограничения для кнопки: с подписью — своя ширина, без подписи — ширина одного значка (тогда подписи
  /// внутри кнопки места не остаётся, и она пропадает).
  static BoxConstraints _childConstraints(RenderBox child, double maxHeight, LabelsArrangement arrangement) =>
      BoxConstraints(
        maxWidth: arrangement == LabelsArrangement.iconsOnly ? _iconOnly(child) : double.infinity,
        maxHeight: maxHeight,
      );

  // Самая узкая ширина — одни значки, самая широкая — все подписи в один ряд.
  @override
  double computeMinIntrinsicWidth(double height) => _children.fold(0.0, (a, c) => a + _iconOnly(c));

  @override
  double computeMaxIntrinsicWidth(double height) => _children.fold(0.0, (a, c) => a + _labeled(c));

  double _intrinsicHeight(double width, double Function(RenderBox child) heightOf) {
    final arrangement = _choose(width);
    final sizes = [
      for (final c in _children)
        Size(arrangement == LabelsArrangement.iconsOnly ? _iconOnly(c) : _labeled(c), heightOf(c)),
    ];
    return _flow(sizes, width, wrap: arrangement == LabelsArrangement.rows).height;
  }

  @override
  double computeMinIntrinsicHeight(double width) =>
      _intrinsicHeight(width, (c) => c.getMinIntrinsicHeight(double.infinity));

  @override
  double computeMaxIntrinsicHeight(double width) =>
      _intrinsicHeight(width, (c) => c.getMaxIntrinsicHeight(double.infinity));

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final arrangement = _choose(constraints.maxWidth);
    final sizes = [for (final c in _children) c.getDryLayout(_childConstraints(c, constraints.maxHeight, arrangement))];
    return constraints.constrain(_flow(sizes, constraints.maxWidth, wrap: arrangement == LabelsArrangement.rows));
  }

  @override
  void performLayout() {
    _arrangement = _choose(constraints.maxWidth);
    final children = _children;
    for (final c in children) {
      c.layout(_childConstraints(c, constraints.maxHeight, _arrangement), parentUsesSize: true);
    }
    size = constraints.constrain(
      _flow(
        [for (final c in children) c.size],
        constraints.maxWidth,
        wrap: _arrangement == LabelsArrangement.rows,
        place: (i, offset) => (children[i].parentData! as _RowParentData).offset = offset,
      ),
    );
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) => defaultPaint(context, offset);
}

/// Подпись кнопки в [LabelsOrIconsRow]: видна целиком или не видна совсем — обрезанной не бывает. Пропадает,
/// когда ей не досталось места на всю ширину. Озвучку подписи кнопка задаёт сама (см. `Semantics` у кнопки):
/// пропавшая с экрана подпись не должна пропасть и для озвучки.
///
/// Внутри строки кнопки (`Row`) её нужно обернуть во `Flexible`: тогда строка отдаёт ей оставшееся место.
class CollapsibleLabel extends SingleChildRenderObjectWidget {
  const CollapsibleLabel({super.key, required Widget super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderCollapsibleLabel();
}

class _RenderCollapsibleLabel extends RenderProxyBox {
  /// Видна ли подпись после последней раскладки.
  bool _shown = true;

  // Подпись может пропасть совсем — самая узкая ширина у неё нулевая.
  @override
  double computeMinIntrinsicWidth(double height) => 0;

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final child = this.child;
    if (child == null) return constraints.smallest;
    final natural = child.getDryLayout(BoxConstraints(maxHeight: constraints.maxHeight));
    final shown = natural.width <= constraints.maxWidth + _tolerance;
    return constraints.constrain(Size(shown ? natural.width : 0, natural.height));
  }

  @override
  void performLayout() {
    final child = this.child;
    if (child == null) {
      size = constraints.smallest;
      return;
    }
    // Подпись раскладываем всегда в её полную ширину, а показываем, только если столько места есть.
    child.layout(BoxConstraints(maxHeight: constraints.maxHeight), parentUsesSize: true);
    _shown = child.size.width <= constraints.maxWidth + _tolerance;
    size = constraints.constrain(Size(_shown ? child.size.width : 0, child.size.height));
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_shown) super.paint(context, offset);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      _shown && super.hitTestChildren(result, position: position);
}

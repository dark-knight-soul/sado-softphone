import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// Наименьшая нажимаемая область по правилам Android: 48×48 точек (на iOS — 44, 48 подходит и там).
const minTapTargetSize = Size.square(48);

/// Нажимаемая область не меньше [minTapTargetSize], а сама кнопка выглядит как прежде.
///
/// Маленькая кнопка (пометка записи, фильтр, вариант переключателя) рисуется своего размера, а вокруг неё —
/// прозрачные поля до 48 точек. Нажатие в поле достаётся кнопке: оно передаётся в ближайшую к пальцу точку
/// самой кнопки (так же устроены кнопки Material с «увеличенной областью нажатия»). Если кнопка и так не
/// меньше 48 точек, ничего не меняется.
///
/// Поля занимают место в раскладке — там, где важно, чтобы ничего не сдвинулось, соседние отступы
/// уменьшены на столько же.
///
/// [semanticsContainer]: для озвучки экрана кнопка вместе с полями — один элемент, и его размер — те же
/// 48 точек (по нему озвучка рисует рамку и проверяется размер нажимаемой области). Выключают, когда
/// озвучку для кнопки описывают отдельно (см. `Segmented`).
///
/// [alignment] — где кнопка внутри области; по умолчанию посередине. Клавиши набора у краёв сетки прижаты
/// к краю: их поля — только со стороны соседей (см. `DialKeyGrid`).
class MinTapTarget extends StatelessWidget {
  const MinTapTarget({
    super.key,
    required this.child,
    this.size = minTapTargetSize,
    this.semanticsContainer = true,
    this.alignment = Alignment.center,
  });

  final Widget child;
  final Size size;
  final bool semanticsContainer;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    // Обёртка Semantics есть всегда, меняется только признак container: иначе при его смене (кнопка спряталась
    // или появилась) кнопка строилась бы заново и теряла своё состояние — например, плавное появление.
    return Semantics(
      container: semanticsContainer,
      child: _MinTapTargetBox(size: size, alignment: alignment, child: child),
    );
  }
}

class _MinTapTargetBox extends SingleChildRenderObjectWidget {
  const _MinTapTargetBox({required this.size, required this.alignment, required Widget super.child});

  final Size size;
  final Alignment alignment;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderMinTapTarget(size, alignment);

  @override
  void updateRenderObject(BuildContext context, _RenderMinTapTarget renderObject) => renderObject
    ..minSize = size
    ..alignment = alignment;
}

/// Раскладка как у кнопок Material с увеличенной областью: кнопка посередине (или где велит [alignment]),
/// размер — не меньше [minSize].
class _RenderMinTapTarget extends RenderShiftedBox {
  _RenderMinTapTarget(this._minSize, this._alignment) : super(null);

  Size get minSize => _minSize;
  Size _minSize;
  set minSize(Size value) {
    if (_minSize == value) return;
    _minSize = value;
    markNeedsLayout();
  }

  Alignment get alignment => _alignment;
  Alignment _alignment;
  set alignment(Alignment value) {
    if (_alignment == value) return;
    _alignment = value;
    markNeedsLayout();
  }

  @override
  double computeMinIntrinsicWidth(double height) => math.max(child?.getMinIntrinsicWidth(height) ?? 0, minSize.width);

  @override
  double computeMaxIntrinsicWidth(double height) => math.max(child?.getMaxIntrinsicWidth(height) ?? 0, minSize.width);

  @override
  double computeMinIntrinsicHeight(double width) => math.max(child?.getMinIntrinsicHeight(width) ?? 0, minSize.height);

  @override
  double computeMaxIntrinsicHeight(double width) => math.max(child?.getMaxIntrinsicHeight(width) ?? 0, minSize.height);

  Size _sizeFor(Size child) => Size(math.max(child.width, minSize.width), math.max(child.height, minSize.height));

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final child = this.child;
    if (child == null) return constraints.constrain(minSize);
    return constraints.constrain(_sizeFor(child.getDryLayout(constraints)));
  }

  @override
  void performLayout() {
    final child = this.child;
    if (child == null) {
      size = constraints.constrain(minSize);
      return;
    }
    // Ограничения кнопке передаём как есть: она должна получить ту же раскладку, что и без полей.
    child.layout(constraints, parentUsesSize: true);
    size = constraints.constrain(_sizeFor(child.size));
    (child.parentData! as BoxParentData).offset = alignment.alongOffset(size - child.size as Offset);
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    final child = this.child;
    if (child == null || !size.contains(position)) return false;
    final offset = (child.parentData! as BoxParentData).offset;
    // Попали в саму кнопку — обычная проверка.
    if (result.addWithPaintOffset(
      offset: offset,
      position: position,
      hitTest: (result, local) => child.hitTest(result, position: local),
    )) {
      return true;
    }
    // Попали в прозрачное поле: передаём нажатие в ближайшую точку кнопки, отступив от её края на половину
    // меньшей стороны, — так точка не окажется за скруглённым углом.
    final edge = math.min(child.size.width, child.size.height) / 2;
    final local = position - offset;
    final inner = Offset(
      local.dx.clamp(edge, math.max(edge, child.size.width - edge)),
      local.dy.clamp(edge, math.max(edge, child.size.height - edge)),
    );
    return result.addWithRawTransform(
      transform: MatrixUtils.forceToPoint(inner),
      position: inner,
      hitTest: (result, _) => child.hitTest(result, position: inner),
    );
  }
}

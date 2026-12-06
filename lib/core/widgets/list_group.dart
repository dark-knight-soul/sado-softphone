import 'package:material_ui/material_ui.dart';

import '../theme/sado_style.dart';

/// Группа строк списка: в «Купертино» — скруглённая карточка, в остальных — просто строки.
/// Между строками ставит тонкие разделители.
class ListGroup extends StatelessWidget {
  const ListGroup({super.key, required this.children, this.dividerIndent = 76});

  final List<Widget> children;
  final double dividerIndent;

  @override
  Widget build(BuildContext context) {
    final style = SadoStyle.of(context);
    final rows = <Widget>[
      for (var i = 0; i < children.length; i++) ...[
        if (i > 0) Divider(indent: dividerIndent, height: 0.5),
        children[i],
      ],
    ];
    final column = Column(mainAxisSize: MainAxisSize.min, children: rows);
    if (!style.groupedLists) return column;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Material(
        color: style.palette.card,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: column,
      ),
    );
  }
}

/// Одна строка группы в длинном списке, который строится по мере прокрутки (`ListView.builder`).
///
/// [ListGroup] собирает все свои строки сразу — это годится для коротких списков (настройки). В контактах
/// и истории строк могут быть тысячи, поэтому там список «плоский»: заголовок, строка, строка… — и каждая строка
/// сама дорисовывает свою часть группы, чтобы всё вместе выглядело как один [ListGroup]: над строкой (кроме
/// первой) — тонкий разделитель, а в стилях с карточками у первой строки скруглены верхние углы карточки,
/// у последней — нижние.
class ListGroupRow extends StatelessWidget {
  const ListGroupRow({
    super.key,
    required this.first,
    required this.last,
    required this.child,
    this.dividerIndent = 76,
  });

  /// Первая и последняя ли это строка своей группы (у группы из одной строки — и то и другое).
  final bool first;
  final bool last;
  final Widget child;
  final double dividerIndent;

  @override
  Widget build(BuildContext context) {
    final style = SadoStyle.of(context);
    final content = first
        ? child
        : Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Divider(indent: dividerIndent, height: 0.5),
              child,
            ],
          );
    if (!style.groupedLists) return content;
    final piece = _GroupPiece(first: first, last: last);
    // Прозрачный Material поверх фона: на нём рисуется «волна» от нажатия.
    final ink = Material(type: MaterialType.transparency, child: content);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: CustomPaint(
        painter: _GroupPiecePainter(color: style.palette.card, piece: piece),
        // У крайних строк содержимое (и «волна») обрезается по скруглённым углам карточки.
        child: first || last ? ClipRRect(clipper: _GroupPieceClipper(piece), child: ink) : ink,
      ),
    );
  }
}

/// Какую часть карточки занимает строка: первую (скруглены верхние углы), последнюю (нижние), обе или середину.
@immutable
class _GroupPiece {
  const _GroupPiece({required this.first, required this.last});

  final bool first;
  final bool last;

  /// Очертание куска размером [size]. Сторону, за которой карточка продолжается, можно отодвинуть наружу
  /// ([above] — вверх, [below] — вниз): стык двух кусков часто приходится на середину пикселя экрана, и ровно
  /// по краю куска там получалась бы полупрозрачная кромка — сквозь карточку просвечивал бы фон,
  /// а разделитель бледнел.
  RRect outline(Size size, {double above = 0, double below = 0}) {
    const corner = Radius.circular(14);
    return RRect.fromLTRBAndCorners(
      0,
      first ? 0 : -above,
      size.width,
      last ? size.height : size.height + below,
      topLeft: first ? corner : Radius.zero,
      topRight: first ? corner : Radius.zero,
      bottomLeft: last ? corner : Radius.zero,
      bottomRight: last ? corner : Radius.zero,
    );
  }

  @override
  bool operator ==(Object other) => other is _GroupPiece && other.first == first && other.last == last;

  @override
  int get hashCode => Object.hash(first, last);
}

/// Обрезка содержимого куска по скруглённым углам карточки.
class _GroupPieceClipper extends CustomClipper<RRect> {
  const _GroupPieceClipper(this.piece);

  final _GroupPiece piece;

  @override
  RRect getClip(Size size) => piece.outline(size, above: 1, below: 1);

  @override
  bool shouldReclip(_GroupPieceClipper old) => old.piece != piece;
}

/// Фон одного куска карточки. Кусок, под которым карточка продолжается, закрашивает ещё и пиксель под собой
/// (следующая строка потом рисует поверх): иначе на стыке двух кусков просвечивала бы тонкая линия фона.
class _GroupPiecePainter extends CustomPainter {
  const _GroupPiecePainter({required this.color, required this.piece});

  final Color color;
  final _GroupPiece piece;

  @override
  void paint(Canvas canvas, Size size) {
    // Вверх фон не выпускаем — там уже нарисована предыдущая строка. У полупрозрачной карточки двойная
    // закраска была бы видна, поэтому там обходимся без нахлёста и вниз.
    canvas.drawRRect(piece.outline(size, below: color.a == 1 ? 1 : 0), Paint()..color = color);
  }

  @override
  bool shouldRepaint(_GroupPiecePainter old) => old.color != color || old.piece != piece;
}

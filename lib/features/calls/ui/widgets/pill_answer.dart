import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/sado_style.dart';
import 'answer_gesture.dart';

/// Ответ свайпом в стороны: широкая белая ручка стоит в середине «пилюли»,
/// вправо — ответить, влево — отклонить.
class PillSwipeAnswer extends StatefulWidget {
  const PillSwipeAnswer({
    super.key,
    required this.palette,
    required this.acceptIcon,
    required this.declineIcon,
    required this.acceptLabel,
    required this.declineLabel,
    required this.onAccept,
    required this.onDecline,
    this.ringing = true,
  });

  /// Звонит ли ещё этот звонок: пока да, незасчитанный АТС ответ через пару секунд можно повторить.
  final bool ringing;

  final CallPalette palette;
  final IconData acceptIcon;
  final IconData declineIcon;
  final String acceptLabel;
  final String declineLabel;
  final VoidCallback onAccept;
  final VoidCallback onDecline;

  /// Какую долю пути от середины до края нужно пройти, чтобы жест засчитался.
  static const threshold = 0.6;

  @override
  State<PillSwipeAnswer> createState() => _PillSwipeAnswerState();
}

class _PillSwipeAnswerState extends State<PillSwipeAnswer> with AnswerLatch<PillSwipeAnswer> {
  // Положение ручки: -1 — у левого края (отклонить), +1 — у правого (ответить).
  double _value = 0;

  @override
  bool get ringing => widget.ringing;

  @override
  void resetHandle() => _value = 0;

  void _end(DragEndDetails d) {
    if (done) return;
    if (swipeCommitted(_value, velocity: d.primaryVelocity ?? 0, threshold: PillSwipeAnswer.threshold)) {
      if (_value > 0) {
        commit(widget.onAccept);
      } else {
        commit(widget.onDecline, decline: true);
      }
      return;
    }
    setState(() => _value = 0);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.palette;
    // Один вид во всех стилях: высокая дорожка, ручка — широкая белая «таблетка»
    // с зелёной трубкой, по краям — слова без значков.
    const edge = (_height - _handleHeight) / 2;
    final t = _value.abs();
    const rest = Colors.white;
    // Если «зелёный» в стиле сам почти белый (как у «Заката»), трубку рисуем цветом фона, иначе её не видно.
    final restIcon = c.go.computeLuminance() > 0.7 ? c.bg : c.go;
    final handleColor = _value >= 0 ? Color.lerp(rest, c.go, t)! : Color.lerp(rest, c.hangup, t)!;
    final handleIconColor = _value >= 0 ? Color.lerp(restIcon, c.onGo, t)! : Color.lerp(restIcon, c.onHangup, t)!;
    // Дорожка — цвет «листа», если он в стиле есть и отличается от фона, иначе цвет клавиш.
    final sheet = c.sheet;
    final baseTrack = sheet != null && sheet != c.bg ? sheet : c.surface;
    // Дорожка слегка окрашивается в сторону движения: зелёным — «ответить», красным — «отклонить».
    final track = Color.lerp(baseTrack, _value >= 0 ? c.go : c.hangup, t * 0.28)!;

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 400),
      child: LayoutBuilder(
        builder: (context, box) {
          final run = (box.maxWidth - _handleWidth) / 2 - edge;
          // Тянуть можно в любом месте «пилюли», не только за ручку.
          return GestureDetector(
            key: const Key('answer.pill'),
            behavior: HitTestBehavior.opaque,
            // Озвучке экрана жест не нужен: ей хватает ручки — кнопки с действиями «ответить» и «отклонить».
            excludeFromSemantics: true,
            onHorizontalDragUpdate: (d) {
              if (done || run <= 0) return;
              setState(() => _value = (_value + d.delta.dx / run).clamp(-1.0, 1.0));
            },
            onHorizontalDragEnd: _end,
            child: Container(
              height: _height,
              decoration: BoxDecoration(color: track, borderRadius: BorderRadius.circular(_height / 2)),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  // Подсказки по краям: слева «отклонить», справа «ответить». Посередине — место под ручку.
                  // Озвучке эти слова не читаем: они подсказывают, куда тянуть, а те же действия есть у ручки.
                  ExcludeSemantics(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Row(
                        children: [
                          // Слово, противоположное направлению движения, бледнеет.
                          _PillWord(widget.declineLabel, color: c.text, faded: _value > 0),
                          const SizedBox(width: _handleWidth + 8),
                          _PillWord(widget.acceptLabel, color: c.text, faded: _value < 0),
                        ],
                      ),
                    ),
                  ),
                  Transform.translate(
                    offset: Offset(run * _value, 0),
                    // Для озвучки экрана: двойное касание по ручке отвечает, а «Отклонить» есть у неё отдельным
                    // действием (жест «влево» с озвучкой не сделать).
                    child: Semantics(
                      button: true,
                      label: widget.acceptLabel,
                      onTap: () => commit(widget.onAccept),
                      customSemanticsActions: {
                        CustomSemanticsAction(label: widget.declineLabel): () =>
                            commit(widget.onDecline, decline: true),
                      },
                      child: _PillHandle(
                        color: handleColor,
                        icon: _value < -0.15 ? widget.declineIcon : widget.acceptIcon,
                        iconColor: handleIconColor,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

// Размеры одни во всех стилях: дорожка 96 высотой, ручка 96×72.
const _height = 96.0;
const _handleWidth = 96.0;
const _handleHeight = 72.0;

/// Слово у края дорожки («Отклонить» слева, «Ответить» справа). [faded] — бледное: тянут в другую сторону.
class _PillWord extends StatelessWidget {
  const _PillWord(this.text, {required this.color, required this.faded});

  final String text;
  final Color color;
  final bool faded;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Opacity(
        opacity: faded ? 0.25 : 1,
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              text,
              maxLines: 1,
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500, color: color),
            ),
          ),
        ),
      ),
    );
  }
}

/// Ручка «пилюли»: широкая «таблетка» с трубкой. Цвета и значок задаёт дорожка — они меняются, пока ручку тянут.
class _PillHandle extends StatelessWidget {
  const _PillHandle({required this.color, required this.icon, required this.iconColor});

  final Color color;
  final IconData icon;
  final Color iconColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: _handleWidth,
      height: _handleHeight,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(_handleHeight / 2),
        boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 6, offset: Offset(0, 2))],
      ),
      child: Icon(icon, color: iconColor, size: 30),
    );
  }
}

import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/strings.dart';
import '../../../../core/settings/settings_controller.dart';
import '../../../../core/theme/sado_icons.dart';
import '../../../../core/theme/sado_style.dart';
import '../../../../core/widgets/call_button.dart';
import 'pill_answer.dart';
import 'swipe_answer.dart';

/// Чем отвечают на входящий: свайп вверх-вниз, ползунок, дорожка-«пилюля» или две кнопки —
/// смотря какой способ ответа выбран в настройках ([mode]).
class AnswerControl extends StatelessWidget {
  const AnswerControl({
    super.key,
    required this.mode,
    required this.palette,
    required this.cupertino,
    required this.showDecline,
    required this.onAccept,
    required this.onDecline,
    this.ringing = true,
  });

  /// Звонит ли ещё звонок, на который отвечают (false — экран уже гаснет). Нужно ручкам ответа жестом:
  /// пока звонок звонит, ответ, который АТС так и не засчитала, можно повторить (см. `AnswerLatch`).
  final bool ringing;

  /// Способ ответа; «как в стиле» сюда приходит уже заменённым на принятый у стиля.
  final AnswerMode mode;
  final CallPalette palette;

  /// Стиль «Купертино»: ползунок крупнее, кружок белый с зелёной трубкой.
  final bool cupertino;

  /// Показывать ли «Отклонить» под ползунком (в «Купертино» она стоит отдельной кнопкой над ним).
  final bool showDecline;
  final VoidCallback onAccept;
  final VoidCallback onDecline;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final c = palette;
    final ic = SadoIcons.of(context);
    return switch (mode) {
      // Свайп вверх-вниз: ручке отдаём всё свободное место, ход подстраиваем под высоту экрана.
      AnswerMode.swipe => LayoutBuilder(
        builder: (context, box) => Center(
          child: VerticalSwipeAnswer(
            palette: c,
            icon: ic.call,
            declineIcon: ic.callEnd,
            acceptHint: s.swipeUpToAnswer,
            declineHint: s.swipeDownToDecline,
            acceptLabel: s.accept,
            declineLabel: s.decline,
            onAccept: onAccept,
            onDecline: onDecline,
            ringing: ringing,
            // Там, где высота не ограничена (раскладка «Материала»), берём средний ход.
            travel: box.maxHeight.isFinite ? ((box.maxHeight - 132) / 2).clamp(36.0, 96.0) : 64.0,
          ),
        ),
      ),
      AnswerMode.slider => Align(
        alignment: Alignment.bottomCenter,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: SliderAnswer(
            palette: c,
            icon: ic.call,
            hint: s.slideToAnswer,
            acceptLabel: s.accept,
            declineLabel: s.decline,
            onAccept: onAccept,
            onDecline: onDecline,
            // В стиле «Купертино» кружок белый с зелёной трубкой.
            knobColor: cupertino ? Colors.white : null,
            knobIconColor: cupertino ? c.go : null,
            showDecline: showDecline,
            large: cupertino,
            ringing: ringing,
          ),
        ),
      ),
      AnswerMode.pill => Align(
        alignment: Alignment.bottomCenter,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
          child: PillSwipeAnswer(
            palette: c,
            acceptIcon: ic.call,
            declineIcon: ic.callEnd,
            // В стиле «Материал»: на дорожке написано «Ответить», а не «Принять».
            acceptLabel: s.answerVerb,
            declineLabel: s.decline,
            onAccept: onAccept,
            onDecline: onDecline,
            ringing: ringing,
          ),
        ),
      ),
      // «Как в стиле» сюда не доходит — оно уже заменено раньше; ветка нужна, чтобы перечисление было полным.
      AnswerMode.buttons || AnswerMode.auto => Align(
        alignment: Alignment.bottomCenter,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
          child: _AnswerButtons(palette: c, onAccept: onAccept, onDecline: onDecline),
        ),
      ),
    };
  }
}

/// Две круглые кнопки с подписями: «Отклонить» слева, «Принять» справа.
class _AnswerButtons extends StatelessWidget {
  const _AnswerButtons({required this.palette, required this.onAccept, required this.onDecline});

  final CallPalette palette;
  final VoidCallback onAccept;
  final VoidCallback onDecline;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final c = palette;
    final ic = SadoIcons.of(context);
    return Row(
      children: [
        // heightFactor: без него Center растягивается на всю высоту, и кнопки оказываются посередине экрана.
        Expanded(
          child: Center(
            heightFactor: 1,
            child: CallButton(
              key: const Key('call.decline'),
              icon: ic.callEnd,
              label: s.decline,
              color: c.hangup,
              onColor: c.onHangup,
              onTap: onDecline,
              showLabel: true,
              labelColor: c.muted,
              size: 72,
            ),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Center(
            heightFactor: 1,
            child: CallButton(
              key: const Key('call.accept'),
              icon: ic.call,
              label: s.accept,
              color: c.go,
              onColor: c.onGo,
              onTap: onAccept,
              showLabel: true,
              labelColor: c.muted,
              size: 72,
            ),
          ),
        ),
      ],
    );
  }
}

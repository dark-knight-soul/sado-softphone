import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/strings.dart';
import '../../../core/settings/settings_controller.dart';
import '../../../core/theme/sado_style.dart';
import '../../../sip/models/call_info.dart';
import '../state/call_controller.dart';
import '../state/ring_silenced_controller.dart';
import 'widgets/answer_control.dart';
import 'widgets/call_frame.dart';
import 'widgets/call_screen_exit.dart';
import 'widgets/incoming_layouts.dart';
import 'widgets/silence_button.dart';

/// Способ ответа с учётом стиля: «как в стиле» превращается в принятый у этого стиля.
AnswerMode _answerModeFor(AnswerMode chosen, SadoStyle style) => chosen != AnswerMode.auto
    ? chosen
    : switch (style.callLayout) {
        CallLayout.cupertino => AnswerMode.slider,
        CallLayout.material => AnswerMode.pill,
        CallLayout.standard => AnswerMode.buttons,
      };

/// Входящий звонок: принять или отклонить.
///
/// Экран собирает «Без звука» и то, чем отвечают, и отдаёт их раскладке стиля из `widgets/incoming_layouts.dart`.
///
/// Когда на звонок ответили или он закончился, экран ещё мгновение на виду — плавно гаснет (так его убирает
/// `RootView`). Это время он дорисовывает свой входящий, но уже ничего не нажимается.
class IncomingCallScreen extends ConsumerStatefulWidget {
  const IncomingCallScreen({super.key});

  @override
  ConsumerState<IncomingCallScreen> createState() => _IncomingCallScreenState();
}

class _IncomingCallScreenState extends ConsumerState<IncomingCallScreen> {
  /// Входящий, который экран показывал в прошлый раз, — его он дорисовывает, пока гаснет.
  CallInfo? _shown;

  @override
  Widget build(BuildContext context) {
    final live = ref.watch(callProvider);
    // Звонок этого экрана — входящий, на который ещё не ответили. Если его больше нет, экран уходит.
    // Переключатель уже гасит экран — своего звонка у него нет, даже если зазвонил новый входящий: тот
    // достаётся новому экрану, а этот дорисовывает прежний.
    final exiting = CallScreenExit.leavingOf(context);
    final own = !exiting && live != null && live.phase == CallPhase.incoming ? live : null;
    final call = own ?? _shown;
    if (call == null) return const SizedBox.shrink();
    _shown = call;
    final style = SadoStyle.of(context);
    final c = style.palette.call;
    final controller = ref.read(callProvider.notifier);
    final mode = _answerModeFor(ref.watch(settingsProvider.select((v) => v.answerMode)), style);
    final silenced = ref.watch(ringSilencedProvider);
    final layout = style.callLayout;
    final cupertino = layout == CallLayout.cupertino;
    // На сколько поднять дорожку-«пилюлю» над низом экрана: её низ — примерно на 83% высоты экрана.
    // Считаем здесь, а не в раскладке: внутри рамки звонка полоса системы внизу уже «съедена» отступом.
    final pillLift = (MediaQuery.sizeOf(context).height * 0.169 - MediaQuery.paddingOf(context).bottom - 12).clamp(
      16.0,
      140.0,
    );
    final VoidCallback? silenceTap = silenced ? null : ref.read(ringSilencedProvider.notifier).silence;

    final silence = SilenceButton(palette: c, chip: layout == CallLayout.material, onTap: silenceTap);
    final answer = AnswerControl(
      // Ключ — номер звонка: у ручки ответа каждого звонка своё состояние (в том числе «защёлка» —
      // жест уже засчитан), следующему входящему оно не достаётся.
      key: ValueKey('answer.${call.id}'),
      ringing: own != null,
      mode: mode,
      palette: c,
      cupertino: cupertino,
      // В стиле «Купертино» «Отклонить» стоит отдельной кнопкой над ползунком, под ним её не повторяем.
      showDecline: !(cupertino && mode == AnswerMode.slider),
      onAccept: controller.accept,
      onDecline: controller.hangUp,
    );

    final s = S.of(context);
    return CallFrame(
      palette: c,
      // Озвучка экрана при появлении скажет «Входящий звонок: Анна», а с видео — «Входящий видеозвонок: Анна»
      // (не просто «Видеозвонок», как экран уже идущего видеоразговора). Видимая подпись — прежняя, короткая.
      semanticsLabel: s.incomingFrom(s.caller(call.name, call.number), video: call.video),
      gradient: c.incomingGradient,
      leaving: own == null,
      child: switch (layout) {
        CallLayout.cupertino => CupertinoIncomingLayout(
          call: call,
          palette: c,
          mode: mode,
          silence: silence,
          answer: answer,
          onSilence: silenceTap,
          onDecline: controller.hangUp,
        ),
        CallLayout.material => MaterialIncomingLayout(
          call: call,
          palette: c,
          mode: mode,
          silence: silence,
          answer: answer,
          pillLift: pillLift,
        ),
        CallLayout.standard => StandardIncomingLayout(
          call: call,
          palette: c,
          mode: mode,
          silence: silence,
          answer: answer,
          pillLift: pillLift,
        ),
      },
    );
  }
}

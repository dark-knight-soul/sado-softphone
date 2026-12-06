import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/strings.dart';
import '../../../../core/settings/settings_controller.dart';
import '../../../../core/theme/sado_icons.dart';
import '../../../../core/theme/sado_style.dart';
import '../../../../sip/models/call_info.dart';
import 'call_frame.dart';
import 'mini_action.dart';

/// Подпись «Входящий звонок» или «Видеозвонок».
String _incomingLabel(BuildContext context, CallInfo call) {
  final s = S.of(context);
  return call.video ? s.videoCall : s.incomingCall;
}

/// Входящий в духе iOS: сверху мелкая подпись и крупное имя, внизу — ползунок, над ним две круглые кнопки.
class CupertinoIncomingLayout extends StatelessWidget {
  const CupertinoIncomingLayout({
    super.key,
    required this.call,
    required this.palette,
    required this.mode,
    required this.silence,
    required this.answer,
    required this.onSilence,
    required this.onDecline,
  });

  final CallInfo call;
  final CallPalette palette;
  final AnswerMode mode;

  /// Готовые «Без звука» и то, чем отвечают (ползунок, кнопки…), — их собирает экран.
  final Widget silence;
  final Widget answer;

  /// Для двух маленьких кнопок над ползунком. [onSilence] null — звук уже выключен.
  final VoidCallback? onSilence;
  final VoidCallback onDecline;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final c = palette;
    final ic = SadoIcons.of(context);
    // Над ползунком стоят две маленькие круглые кнопки — у нас это «Без звука» и «Отклонить».
    final slider = mode == AnswerMode.slider;
    return Column(
      children: [
        const SizedBox(height: 44),
        Text(_incomingLabel(context, call), style: TextStyle(fontSize: 16, color: c.muted)),
        const SizedBox(height: 6),
        CallerView(call: call, palette: c, avatar: 0, large: true, bold: true, status: const SizedBox.shrink()),
        if (!slider) silence,
        Expanded(
          child: slider
              ? Align(
                  alignment: Alignment.bottomCenter,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 44),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            MiniAction(
                              key: const Key('call.silence'),
                              icon: ic.silent,
                              label: s.silent,
                              palette: c,
                              onTap: onSilence,
                            ),
                            MiniAction(
                              key: const Key('call.decline'),
                              icon: ic.callEnd,
                              label: s.decline,
                              palette: c,
                              onTap: onDecline,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 34),
                      answer,
                    ],
                  ),
                )
              : answer,
        ),
        // Ползунок стоит не у самого края, а заметно выше — примерно на 87% высоты экрана.
        SizedBox(height: slider ? (MediaQuery.sizeOf(context).height * 0.07).clamp(24.0, 64.0) : 28),
      ],
    );
  }
}

/// Входящий в духе Material Design: сверху мелкая подпись, крупное имя и номер; аватара нет; «чип» и дорожка
/// ответа стоят не у края, а заметно выше — низ дорожки приходится примерно на 83% высоты экрана.
class MaterialIncomingLayout extends StatelessWidget {
  /// Высота свайпа вверх-вниз, когда места хватает: ход ручки 64 в обе стороны, сама ручка и подсказки.
  static const _swipeHeight = 64.0 * 2 + 132;

  const MaterialIncomingLayout({
    super.key,
    required this.call,
    required this.palette,
    required this.mode,
    required this.silence,
    required this.answer,
    required this.pillLift,
  });

  final CallInfo call;
  final CallPalette palette;
  final AnswerMode mode;
  final Widget silence;
  final Widget answer;

  /// На сколько поднять дорожку-«пилюлю» над низом экрана (считает экран: ему видна высота полосы системы).
  final double pillLift;

  @override
  Widget build(BuildContext context) {
    final c = palette;
    return Column(
      children: [
        SizedBox(height: (MediaQuery.sizeOf(context).height * 0.045).clamp(16.0, 40.0)),
        CallerView(
          call: call,
          palette: c,
          avatar: 0,
          large: true,
          titleSize: 44,
          statusAbove: true,
          statusGap: 14,
          status: Text(_incomingLabel(context, call), style: TextStyle(fontSize: 17, color: c.muted)),
        ),
        if (mode == AnswerMode.swipe)
          // Свайп вверх-вниз — самый высокий способ ответа. Обычно он занимает свои 260 точек (ход ручки 64),
          // а на маленьком экране получает столько, сколько осталось, и сам укорачивает ход ручки.
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                silence,
                const SizedBox(height: 16),
                Flexible(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: _swipeHeight),
                    child: answer,
                  ),
                ),
              ],
            ),
          )
        else ...[
          const Spacer(),
          silence,
          SizedBox(height: mode == AnswerMode.pill ? 41 : 16),
          answer,
        ],
        // Дорожка-«пилюля» поднята; остальным способам ответа хватает обычного отступа.
        SizedBox(height: mode == AnswerMode.pill ? pillLift : 24),
      ],
    );
  }
}

/// Обычный входящий: аватар и имя сверху, под ними «Без звука», внизу — то, чем отвечают.
class StandardIncomingLayout extends StatelessWidget {
  const StandardIncomingLayout({
    super.key,
    required this.call,
    required this.palette,
    required this.mode,
    required this.silence,
    required this.answer,
    required this.pillLift,
  });

  final CallInfo call;
  final CallPalette palette;
  final AnswerMode mode;
  final Widget silence;
  final Widget answer;

  /// На сколько поднять дорожку-«пилюлю» над низом экрана (считает экран: ему видна высота полосы системы).
  final double pillLift;

  @override
  Widget build(BuildContext context) {
    final c = palette;
    return Column(
      children: [
        const SizedBox(height: 40),
        CallerView(
          call: call,
          palette: c,
          avatar: 104,
          status: Text(_incomingLabel(context, call), style: TextStyle(fontSize: 16, color: c.muted)),
        ),
        const SizedBox(height: 4),
        silence,
        Expanded(child: answer),
        // «Пилюля» и в обычных стилях стоит на той же высоте, что в стиле «Материал».
        SizedBox(height: mode == AnswerMode.pill ? pillLift : 20),
      ],
    );
  }
}

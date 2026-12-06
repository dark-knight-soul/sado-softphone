import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/strings.dart';
import '../../../../core/theme/sado_style.dart';
import '../../../../core/widgets/avatar.dart';
import '../../../../sip/models/call_info.dart';
import 'call_parts.dart';

/// Раскладка разговора в духе iOS: имя слева вверху, сетка кнопок внизу, «Завершить» — во втором ряду
/// посередине.
class CupertinoCallLayout extends StatelessWidget {
  const CupertinoCallLayout({super.key, required this.parts});

  final CallParts parts;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final c = parts.palette;
    // Невысокий экран и второй звонок: просветы вокруг кнопок сжимаются (как в обычной раскладке), иначе
    // с карточкой второго звонка и крупным шрифтом телефона ×1,3 кнопки вылезали за нижний край.
    final tight = parts.short && parts.hasOther;
    return Column(
      children: [
        if (parts.crowded)
          const SizedBox(height: 8)
        else ...[
          const SizedBox(height: 14),
          parts.secure,
          const SizedBox(height: 14),
        ],
        _CallerLeft(
          call: parts.call,
          palette: c,
          status: parts.status,
          avatar: !(parts.hasOther && (parts.short || parts.keypadOpen)) && !(parts.short && parts.showRecord),
        ),
        parts.record,
        parts.second,
        if (parts.keypadOpen) ...[
          // FittedBox: если клавишам всё же не хватает высоты, они уменьшаются, а не вылезают за экран.
          Expanded(
            child: FittedBox(fit: BoxFit.scaleDown, child: parts.pad),
          ),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 24), child: parts.end),
          const SizedBox(height: 30),
        ] else ...[
          const Spacer(),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CallButtonRow([parts.speaker, parts.hold, parts.mic]),
                SizedBox(height: tight ? 10 : 22),
                CallButtonRow([
                  parts.transfer,
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      parts.end,
                      const SizedBox(height: 8),
                      // Озвучке подпись не читаем: название уже есть у самой кнопки, иначе «Завершить»
                      // прозвучало бы дважды.
                      ExcludeSemantics(
                        child: Text(s.hangUp, style: TextStyle(fontSize: 13, color: c.text)),
                      ),
                    ],
                  ),
                  parts.keypad,
                ]),
              ],
            ),
          ),
          SizedBox(height: tight ? 20 : 40),
        ],
      ],
    );
  }
}

/// Шапка разговора в духе iOS: слева маленький аватар, рядом — таймер и под ним крупное имя.
class _CallerLeft extends StatelessWidget {
  const _CallerLeft({required this.call, required this.palette, required this.status, this.avatar = true});

  final CallInfo call;
  final CallPalette palette;
  final Widget status;

  /// Показывать ли аватар слева (на маленьком экране его убираем первым, чтобы всё поместилось).
  final bool avatar;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Row(
        children: [
          if (avatar) ...[
            Avatar(name: call.name, size: 60, background: palette.surface, foreground: palette.text),
            const SizedBox(width: 14),
          ],
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                status,
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    s.caller(call.name, call.number),
                    key: const Key('call.title'),
                    maxLines: 1,
                    style: TextStyle(fontSize: 30, fontWeight: FontWeight.w700, color: palette.text, height: 1.15),
                  ),
                ),
                if (call.name != null && call.number.isNotEmpty)
                  Text(call.number, style: TextStyle(fontSize: 15, color: palette.muted)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

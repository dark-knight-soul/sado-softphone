import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/strings.dart';
import '../../../../core/theme/sado_icons.dart';
import '../../../../core/theme/sado_style.dart';
import '../../../../core/widgets/min_tap_target.dart';

/// Кнопка и пометка записи разговора: маленькая «пилюля» под именем собеседника.
/// Выключена — «Записать», включена — красная точка и «Идёт запись».
///
/// Сама «пилюля» невысокая, а нажимается она с полями вокруг — до 48 точек ([MinTapTarget]).
class RecordPill extends StatelessWidget {
  const RecordPill({super.key, required this.palette, required this.on, required this.onTap});

  final CallPalette palette;
  final bool on;

  /// null — нажать нельзя (разговор на удержании).
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return MinTapTarget(
      // Для озвучки экрана: это кнопка-переключатель (на вид — просто надпись в «пилюле»). Надпись — «Записать»
      // или «Идёт запись», а «вкл/выкл» озвучка скажет и сразу после нажатия.
      child: Semantics(
        button: true,
        enabled: onTap != null,
        toggled: on,
        child: Material(
          key: const Key('call.record'),
          color: on ? palette.hangup.withValues(alpha: 0.18) : palette.surface,
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 6, 14, 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(SadoIcons.of(context).recordDot, size: 14, color: on ? palette.hangup : palette.muted),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      on ? s.recordingOn : s.record,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: palette.text),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

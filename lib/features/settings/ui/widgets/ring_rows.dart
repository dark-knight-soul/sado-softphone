import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/strings.dart';
import '../../../../core/theme/sado_style.dart';
import '../../../../core/widgets/list_group.dart';
import '../../../../core/widgets/recheck_on_resume.dart';
import '../../../../platform/phone_settings.dart';
import '../../../../platform/phone_settings_provider.dart';
import 'value_row.dart';

/// Мелодия и вибрация входящих. Значения хранит телефон (их читает фоновая служба), здесь только показ:
/// состояние читается при открытии, после возвращения в приложение и после каждого действия.
///
/// Там, где мелодию выбирать нельзя (не Android), телефон отвечает «нет» ([PhoneSettings.ringSettings] — null),
/// и строк нет: проверять платформу самому экрану не нужно.
class RingRows extends ConsumerStatefulWidget {
  const RingRows({super.key});

  @override
  ConsumerState<RingRows> createState() => _RingRowsState();
}

class _RingRowsState extends ConsumerState<RingRows> with RecheckOnResume<RingRows> {
  RingSettings? _state;

  // При открытии и после возврата в приложение: мелодию могли удалить или поменять, пока оно было свёрнуто.
  @override
  void recheck() => _apply(ref.read(phoneSettingsProvider).ringSettings());

  Future<void> _apply(Future<RingSettings?> next) async {
    final value = await next;
    if (mounted) setState(() => _state = value);
  }

  @override
  Widget build(BuildContext context) {
    final state = _state;
    if (state == null) return const SizedBox.shrink();
    final s = S.of(context);
    final p = SadoStyle.of(context).palette;
    final phoneSettings = ref.watch(phoneSettingsProvider);
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: ListGroup(
        dividerIndent: 16,
        children: [
          ValueRow(
            key: const Key('settings.ringtone'),
            title: s.ringtone,
            value: state.title ?? s.ringtoneDefault,
            valueKey: const Key('settings.ringtone.title'),
            onTap: () => _apply(phoneSettings.pickRingtone()),
          ),
          // Вкл/выкл — переключателем прямо в строке: выбирать из списка двух вариантов здесь лишний шаг.
          // Для озвучки экрана строка и переключатель — одна настройка: «Вибрация, включено». Порознь
          // переключатель читался бы без названия.
          MergeSemantics(
            child: InkWell(
              key: const Key('settings.ringVibration'),
              onTap: () => _apply(phoneSettings.setRingVibration(!state.vibrate)),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 10, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        s.ringVibration,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 16, color: p.text),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Switch.adaptive(
                      key: const Key('settings.ringVibration.switch'),
                      value: state.vibrate,
                      onChanged: (on) => _apply(phoneSettings.setRingVibration(on)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/strings.dart';
import '../../../../core/settings/settings_controller.dart';
import '../../../../core/theme/sado_style.dart';
import '../../../../session/link_controller.dart';
import '../../../../session/session_controller.dart';
import '../../../../sip/models/link_status.dart';

/// Строка над набором номера: цветная точка и состояние связи с АТС («1003 на связи», «Нет связи»…).
/// Названа «строкой», чтобы не путать с моделью `LinkStatus` из движка звонков — само состояние связи.
class LinkStatusLine extends ConsumerWidget {
  const LinkStatusLine({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final p = SadoStyle.of(context).palette;
    final number = ref.watch(sessionProvider.select((a) => a?.number)) ?? '';
    final link = ref.watch(linkProvider);
    final dnd = ref.watch(settingsProvider.select((v) => v.dnd));
    final (linkText, linkColor) = switch (link.state) {
      LinkState.online when dnd => (s.dndStatus(number), p.muted),
      LinkState.online => (s.online(number), p.success),
      LinkState.connecting => (s.linkConnecting(number), p.muted),
      LinkState.failed when link.error == LinkError.auth => (s.linkAuth(number), p.danger),
      LinkState.failed || LinkState.offline => (s.linkOffline(number), p.danger),
    };
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: linkColor, shape: BoxShape.circle),
        ),
        const SizedBox(width: 8),
        // Flexible: на узком экране, с длинным переводом («ошибка входа» на немецком) или крупным шрифтом
        // строка не вылезает за край, а обрезается многоточием. Озвучка экрана читает её целиком.
        Flexible(
          // Связь пропала или вернулась — озвучка экрана сообщает об этом сама (liveRegion), не дожидаясь, пока
          // человек дойдёт до строки. Текст меняется редко: в нём нет ни секунд, ни номера попытки. Пока
          // приложение переподключается, состояние одно и то же («подключение…» или «нет связи»), сколько бы
          // попыток ни было, а повторные попытки входа идут с растущей паузой — от 5 секунд до минуты
          // (sip/real/sip_connection.dart). Пока строка на виду, тот же текст второй раз не читается. Но если её
          // закрывали (экран звонка, окно), мосты Android и iOS её забывают и, когда она вернулась, читают заново.
          // Так и задумано — как правило «экран появился — название и фаза» у экрана звонка: главный экран снова
          // на виду, и слышно, есть ли связь. Отдельный элемент (container) — чтобы сообщалась только эта строка.
          child: Semantics(
            container: true,
            liveRegion: true,
            child: Text(
              linkText,
              key: const Key('dialer.link'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, color: p.muted),
            ),
          ),
        ),
      ],
    );
  }
}

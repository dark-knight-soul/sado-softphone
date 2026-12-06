import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/strings.dart';
import '../../../core/theme/sado_icons.dart';
import '../../../core/widgets/sheet_option.dart';
import '../../../core/widgets/sheet_title.dart';
import '../../../sip/models/audio_route.dart';
import '../state/audio_routes_controller.dart';
import '../state/call_controller.dart';

/// Как выглядит кнопка «Динамик» на экранах звонка — обычном и видео, правило одно.
///
/// Значок показывает, куда идёт звук; кнопка «нажата» всегда, кроме трубки. Подпись под кнопкой — «Динамик»,
/// но озвучке экрана значок не виден: с гарнитурой ей называем само устройство ([spoken]), иначе она говорила
/// бы «Динамик, включено». null — хватает слова «Динамик».
({IconData icon, bool on, String? spoken}) speakerLook(AudioKind route, SadoIcons ic, S s) => (
  icon: switch (route) {
    AudioKind.bluetooth => ic.bluetooth,
    AudioKind.wired => ic.headset,
    _ => ic.speaker,
  },
  on: route != AudioKind.earpiece,
  spoken: switch (route) {
    AudioKind.bluetooth => s.outputBluetooth,
    AudioKind.wired => s.outputWired,
    _ => null,
  },
);

/// Нажатие на «Динамик»: с одними трубкой и динамиком просто переключает, с гарнитурой — спрашивает, куда
/// выводить звук (лист [AudioOutputSheet]).
Future<void> tapSpeaker(BuildContext context, WidgetRef ref) async {
  final routes = ref.read(audioRoutesProvider);
  final hasHeadset = routes.any((r) => r.kind == AudioKind.bluetooth || r.kind == AudioKind.wired);
  if (!hasHeadset) {
    ref.read(callProvider.notifier).toggleSpeaker();
    return;
  }
  // Лист открываем на обычном навигаторе: когда звонок кончается, app.dart закрывает все окна, и лист уходит вместе с ними.
  await showModalBottomSheet<void>(context: context, builder: (context) => const AudioOutputSheet());
}

/// Лист «Куда выводить звук»: список доступных устройств, галочка у выбранного.
class AudioOutputSheet extends ConsumerWidget {
  const AudioOutputSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final ic = SadoIcons.of(context);
    // Список и выбранное устройство могут поменяться, пока лист открыт (гарнитуру выключили).
    final routes = ref.watch(audioRoutesProvider);
    final active = ref.watch(callProvider)?.route;
    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SheetTitle(s.soundOutput, padding: SheetTitle.listPadding),
            for (final r in routes)
              SheetOption(
                key: Key('output.${r.kind.name}'),
                icon: switch (r.kind) {
                  AudioKind.earpiece => ic.earpiece,
                  AudioKind.speaker => ic.loudspeaker,
                  AudioKind.bluetooth => ic.bluetooth,
                  AudioKind.wired => ic.headset,
                },
                title: switch (r.kind) {
                  AudioKind.earpiece => s.outputEarpiece,
                  AudioKind.speaker => s.speaker,
                  AudioKind.bluetooth => r.label == null ? s.outputBluetooth : '${s.outputBluetooth} · ${r.label}',
                  AudioKind.wired => s.outputWired,
                },
                selected: r.kind == active,
                onTap: () {
                  ref.read(callProvider.notifier).selectRoute(r);
                  Navigator.of(context).pop();
                },
              ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }
}

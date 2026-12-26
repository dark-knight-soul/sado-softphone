import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/strings.dart';
import '../../../../core/theme/sado_icons.dart';
import '../../../../core/theme/sado_style.dart';
import '../../../../core/widgets/round_icon_button.dart';
import '../../../../sip/models/call_info.dart';
import '../../../contacts/state/contact_names.dart';
import '../../state/call_controller.dart';
import '../../state/caller_title.dart';
import '../../state/video_picture.dart';
import '../audio_output_sheet.dart';
import 'call_elapsed.dart';
import 'call_frame.dart';

/// Экран видеозвонка: собеседник во весь экран, своя камера — окошком в углу, кнопки — внизу.
/// Один для всех стилей оформления: поверх видео цвета стиля всё равно не видны.
class VideoCallView extends ConsumerWidget {
  const VideoCallView({super.key, required this.call, this.leaving = false});

  final CallInfo call;

  /// Экран уходит (звонок закончился, экран плавно гаснет) — см. [CallGuard.leaving].
  final bool leaving;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(callProvider.notifier);
    // Картинку даёт узкий провайдер: сам движок звонков экрану не нужен.
    final video = ref.watch(videoPictureProvider);
    final pad = MediaQuery.paddingOf(context);
    Widget picture({required bool local}) => video == null
        ? const SizedBox.expand()
        : ValueListenableBuilder<int>(
            valueListenable: video.revision,
            builder: (context, _, _) => video.build(local: local),
          );
    const black = Color(0xFF000000);
    // Как и на остальных экранах звонка: «Назад» не уводит с экрана, а значки строки состояния — светлые
    // (фон чёрный в любой теме).
    return CallGuard(
      background: black,
      leaving: leaving,
      // Для озвучки — свой «экран»: «Видеозвонок: Анна». Сюда приходят и после ответа на видеовызов
      // («Видеовызов: Анна»), и тогда по одному этому названию слышно, что разговор начался. Входящий видеозвонок
      // назван иначе («Входящий видеозвонок: Анна»), так что ответ на него тоже слышен по названию.
      child: CallScreenSemantics(
        label: S.of(context).videoCallWith(S.of(context).caller(call.name, call.number)),
        child: Material(
          key: const Key('call.video'),
          color: black,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Positioned.fill(child: picture(local: false)),
              // Своё изображение — только пока камера включена.
              if (call.camera)
                Positioned(
                  top: pad.top + 76,
                  right: 16,
                  width: 96,
                  height: 128,
                  child: ClipRRect(
                    key: const Key('call.video.self'),
                    borderRadius: BorderRadius.circular(14),
                    child: picture(local: true),
                  ),
                ),
              // Имя и время — на затемнении, чтобы читались на любой картинке.
              Positioned(top: 0, left: 0, right: 0, child: _VideoTitle(call: call)),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: _VideoButtons(call: call, controller: controller, onSpeaker: () => tapSpeaker(context, ref)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Имя собеседника и время разговора вверху, на затемнении.
class _VideoTitle extends ConsumerWidget {
  const _VideoTitle({required this.call});

  final CallInfo call;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    const white = Color(0xFFFFFFFF);
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xB3000000), Color(0x00000000)],
        ),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, MediaQuery.paddingOf(context).top + 14, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              callerTitle(ref.watch(contactNamesProvider), s, call),
              key: const Key('call.video.name'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600, color: white),
            ),
            const SizedBox(height: 4),
            CallElapsed(
              key: const Key('call.status'),
              since: call.since,
              style: const TextStyle(fontSize: 14, color: Color(0xCCFFFFFF)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Ряд кнопок внизу, на затемнении: микрофон, камера, смена камеры, динамик и «Завершить».
///
/// Названия для озвучки — по тому же правилу, что на обычном экране звонка: у микрофона и камеры — их
/// состояние («Камера выключена»), у «Динамика» — переключатель, а с гарнитурой — название устройства.
class _VideoButtons extends StatelessWidget {
  const _VideoButtons({required this.call, required this.controller, required this.onSpeaker});

  final CallInfo call;
  final CallController controller;

  /// «Динамик»: как на обычном экране звонка — без гарнитуры переключает, с гарнитурой открывает выбор.
  final VoidCallback onSpeaker;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final ic = SadoIcons.of(context);
    final speaker = speakerLook(call.route, ic, s);
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [Color(0xCC000000), Color(0x00000000)],
        ),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(12, 36, 12, MediaQuery.paddingOf(context).bottom + 22),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _VideoButton(
              key: const Key('call.mute'),
              icon: ic.micOff,
              // Озвучке экрана говорим не «Микрофон», а что с ним сейчас.
              label: call.muted ? s.micMuted : s.micOn,
              on: call.muted,
              onTap: controller.toggleMute,
            ),
            _VideoButton(
              key: const Key('call.camera'),
              icon: call.camera ? ic.cameraOn : ic.cameraOff,
              label: call.camera ? s.cameraOn : s.cameraOff,
              on: !call.camera,
              onTap: controller.toggleCamera,
            ),
            _VideoButton(
              key: const Key('call.cameraSwitch'),
              icon: ic.cameraSwitch,
              label: s.switchCamera,
              onTap: call.camera ? controller.switchCamera : null,
            ),
            // Без гарнитуры вид прежний: значок динамика, «нажата», когда звук в динамике.
            _VideoButton(
              key: const Key('call.speaker'),
              icon: speaker.icon,
              label: speaker.spoken ?? s.speaker,
              on: speaker.on,
              toggles: true,
              onTap: onSpeaker,
            ),
            _VideoButton(
              key: const Key('call.hangup'),
              icon: ic.callEnd,
              label: s.hangUp,
              color: SadoStyle.of(context).palette.call.hangup,
              onTap: controller.hangUp,
            ),
          ],
        ),
      ),
    );
  }
}

/// Круглая кнопка поверх видео. [on] — «нажата» (микрофон выключен, камера выключена, динамик включён).
class _VideoButton extends StatelessWidget {
  const _VideoButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.on = false,
    this.toggles = false,
    this.color,
  });

  final IconData icon;

  /// Название для озвучки экрана (на самой кнопке подписи нет).
  final String label;
  final bool on;

  /// Кнопка-переключатель («Динамик»): озвучка скажет, включена ли она ([on]). У микрофона и камеры
  /// состояние сказано самим названием.
  final bool toggles;

  /// Свой цвет (красный у «Завершить»); иначе полупрозрачный белый, а у нажатой — белый.
  final Color? color;

  /// null — кнопка сейчас ничего не делает (сменить камеру при выключенной камере).
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    const white = Color(0xFFFFFFFF);
    final background = color ?? (on ? white : const Color(0x33FFFFFF));
    final foreground = color != null || !on ? white : const Color(0xFF111111);
    return Opacity(
      opacity: onTap == null ? 0.4 : 1,
      child: RoundIconButton(
        icon: icon,
        size: 54,
        iconSize: 26,
        color: background,
        iconColor: foreground,
        semanticLabel: label,
        toggled: toggles ? on : null,
        onTap: onTap,
      ),
    );
  }
}

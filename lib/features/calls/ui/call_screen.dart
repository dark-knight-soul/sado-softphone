import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/strings.dart';
import '../../../core/theme/sado_icons.dart';
import '../../../core/theme/sado_style.dart';
import '../../../core/widgets/call_button.dart';
import '../../../platform/phone_window_provider.dart';
import '../../../sip/models/call_info.dart';
import '../state/call_controller.dart';
import '../state/other_call_controller.dart';
import '../state/pbx_features_controller.dart';
import '../state/recording_controller.dart';
import 'audio_output_sheet.dart';
import 'transfer_sheet.dart';
import 'widgets/call_action_button.dart';
import 'widgets/call_elapsed.dart';
import 'widgets/call_frame.dart';
import 'widgets/call_layout_cupertino.dart';
import 'widgets/call_layout_material.dart';
import 'widgets/call_layout_standard.dart';
import 'widgets/call_parts.dart';
import 'widgets/call_screen_exit.dart';
import 'widgets/dtmf_pad.dart';
import 'widgets/record_pill.dart';
import 'widgets/second_call_bar.dart';
import 'widgets/video_call_view.dart';

/// Исходящий вызов и сам разговор.
///
/// Экран собирает общие части (кнопки, таймер, клавиши донабора) в `CallParts` и отдаёт их раскладке стиля:
/// `CupertinoCallLayout`, `MaterialCallLayout` или `StandardCallLayout` из `widgets/`.
///
/// Когда звонок закончился, экран ещё мгновение на виду — плавно гаснет (так его убирает `RootView`).
/// Это время он дорисовывает последний свой звонок, но уже ничего не нажимается.
class CallScreen extends ConsumerStatefulWidget {
  const CallScreen({super.key});

  @override
  ConsumerState<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends ConsumerState<CallScreen> {
  /// Звонок, который экран показывал в прошлый раз. По нему видно, что звонок сменился, и его же экран
  /// дорисовывает, пока гаснет после конца звонка.
  CallInfo? _shown;

  /// Открыты ли клавиши донабора (для голосовых меню: «нажмите 1…»).
  bool _keypad = false;
  String _tones = '';

  /// К какому звонку относятся набранные [_tones]: после переключения на второй звонок строка начинается заново.
  int? _tonesFor;

  /// Раскрыт ли второй ряд кнопок под «Ещё» (раскладка «Материала»).
  bool _more = false;

  /// Ждём, пока человек разблокирует телефон: второе нажатие «Перевести» второго окна не открывает.
  bool _unlocking = false;

  /// Телефон разблокирован (или его только что разблокировали), а разговор всё ещё идёт.
  Future<bool> _unlocked() async {
    if (_unlocking) return false;
    _unlocking = true;
    final id = _shown?.id;
    try {
      if (!await ref.read(phoneWindowProvider).unlock()) {
        // Отказались или телефон спросить не умеет (Android 7) — говорим, почему кнопка ничего не сделала.
        if (mounted) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text(S.of(context).unlockFirst)));
        }
        return false;
      }
    } finally {
      _unlocking = false;
    }
    if (!mounted) return false;
    final call = ref.read(callProvider);
    return call != null && call.id == id && call.phase == CallPhase.active;
  }

  /// Окно «Перевести звонок»: номер набирается клавишами приложения, а не клавиатурой телефона.
  ///
  /// Экран разговора виден и поверх блокировки, поэтому перевод просит разблокировать телефон: иначе любой, у кого
  /// он в руках, отправил бы звонок на платный номер за счёт хозяина. Проверяем дважды: пока окно открыто, телефон
  /// мог заблокироваться снова.
  Future<void> _transfer() async {
    if (!await _unlocked() || !mounted) return;
    final s = S.of(context);
    // «Сначала поговорить» — только при одном звонке: звонков не бывает больше двух.
    final canConsult = ref.read(otherCallProvider) == null;
    final picked = await showModalBottomSheet<TransferChoice>(
      context: context,
      isScrollControlled: true,
      builder: (context) => TransferSheet(
        title: s.transferTitle,
        hint: s.transferHint,
        action: s.transfer,
        consultAction: canConsult ? s.talkFirst : null,
      ),
    );
    if (picked == null || picked.number.isEmpty || !mounted) return;
    if (!await _unlocked() || !mounted) return;
    // Выбор сделан — второй ряд под «Ещё» (откуда открывали перевод) сворачиваем: при консультации появится
    // строка удержания, и на маленьком экране ей нужно это место.
    setState(() => _more = false);
    final controller = ref.read(callProvider.notifier);
    picked.consult ? controller.consult(picked.number) : controller.transfer(picked.number);
  }

  @override
  Widget build(BuildContext context) {
    final live = ref.watch(callProvider);
    // Звонок этого экрана — вызов или разговор. Если его больше нет (закончился или на его месте входящий —
    // у того свой экран), экран уходит и дорисовывает последний. Переключатель уже гасит экран — своего звонка
    // нет, даже если начался новый: тот достаётся новому экрану.
    final exiting = CallScreenExit.leavingOf(context);
    final own = !exiting && live != null && live.phase != CallPhase.incoming ? live : null;
    final call = own ?? _shown;
    if (call == null) return const SizedBox.shrink();
    // Звонок сменился (первый закончился и остался второй, или их поменяли местами): клавиши донабора и ряд
    // «Ещё» открывали для прежнего собеседника. Закрываем — иначе тоны с открытых клавиш ушли бы уже другому.
    if (call.id != _shown?.id) {
      _keypad = false;
      _more = false;
    }
    _shown = call;
    final leaving = own == null;
    final style = SadoStyle.of(context);
    final c = style.palette.call;
    final layout = style.callLayout;
    // Запись разговора: кнопка-пометка под именем. Видна, только если АТС сообщила код записи для этого
    // номера, и только в соединённом разговоре.
    final canRecord = ref.watch(pbxFeaturesProvider.select((f) => f.recordCode != null));
    final recording = ref.watch(recordingProvider.select((ids) => ids.contains(call.id)));
    final showRecord = canRecord && call.phase == CallPhase.active && call.since != null;
    final hasOther = ref.watch(otherCallProvider.select((o) => o != null));
    // Видеозвонок — свой экран: картинка собеседника во весь экран. Со вторым звонком и на удержании
    // показываем обычный экран: там есть всё, чтобы с этим разобраться, а видео в это время всё равно стоит.
    if (call.phase == CallPhase.active && call.video && !call.held && !hasOther) {
      return VideoCallView(call: call, leaving: leaving);
    }
    final short = MediaQuery.sizeOf(context).height - MediaQuery.paddingOf(context).vertical < 640;

    final parts = _parts(call, short: short, hasOther: hasOther, showRecord: showRecord, recording: recording);
    final s = S.of(context);
    final who = s.caller(call.name, call.number);
    return CallFrame(
      palette: c,
      // Озвучка экрана, когда он появился, называет собеседника, а пока идёт вызов — «Вызов: Анна» (с видео —
      // «Видеовызов: Анна»). Ответ на голосовой вызов этот же экран не меняет — о нём скажет строка под именем.
      // Ответ на видеовызов открывает экран видео — озвучка прочтёт его название: «Видеозвонок: Анна».
      semanticsLabel: call.phase == CallPhase.outgoing ? s.outgoingTo(who, video: call.video) : who,
      gradient: c.gradient,
      bottomSafe: layout != CallLayout.material,
      leaving: leaving,
      child: switch (layout) {
        CallLayout.cupertino => CupertinoCallLayout(parts: parts),
        CallLayout.material => MaterialCallLayout(parts: parts),
        CallLayout.standard => StandardCallLayout(parts: parts),
      },
    );
  }

  /// Собирает общие для всех раскладок части экрана: подписи, кнопки, клавиши донабора.
  CallParts _parts(
    CallInfo call, {
    required bool short,
    required bool hasOther,
    required bool showRecord,
    required bool recording,
  }) {
    final s = S.of(context);
    final style = SadoStyle.of(context);
    final c = style.palette.call;
    final ic = SadoIcons.of(context);
    final controller = ref.read(callProvider.notifier);
    final cupertino = style.callLayout == CallLayout.cupertino;
    final material = style.callLayout == CallLayout.material;
    final active = call.phase == CallPhase.active;
    // Размеры кнопок: в стиле «Купертино» круги крупнее; в стиле «Материал» четыре овала в ряд должны поместиться на любом экране.
    final actionSize = cupertino ? 76.0 : (material ? 64.0 : CallActionButton.defaultSize);
    final actionWidth = material ? ((MediaQuery.sizeOf(context).width - 24) / 4 - 10).clamp(54.0, 88.0) : null;
    // [toggles] — кнопка-переключатель: озвучка экрана скажет, включена ли она. [spoken] — название для
    // озвучки, если подписи под кнопкой мало.
    CallActionButton action(
      String key,
      IconData icon,
      String label, {
      bool on = false,
      bool toggles = false,
      String? spoken,
      VoidCallback? onTap,
    }) => CallActionButton(
      key: Key(key),
      icon: icon,
      label: label,
      palette: c,
      active: on,
      toggles: toggles,
      semanticLabel: spoken,
      onTap: onTap,
      size: actionSize,
      width: actionWidth,
    );
    // Значок «Динамика» отражает, куда идёт звук; подсвечен всегда, кроме трубки (правило общее с видео).
    final speaker = speakerLook(call.route, ic, s);

    return CallParts(
      call: call,
      palette: c,
      short: short,
      hasOther: hasOther,
      showRecord: showRecord,
      keypadOpen: _keypad,
      moreOpen: _more,
      status: _status(call, c, fontSize: cupertino ? 16 : 17),
      secure: SecureLine(visible: call.secure, palette: c, icon: ic.lock, text: s.secureHd),
      record: showRecord ? _record(call, c, recording: recording) : const SizedBox.shrink(),
      // Карточка второго звонка или строка «На удержании» — под шапкой. На невысоком экране ради неё
      // первым делом убираем аватар (кнопки, и особенно «Завершить», должны остаться на экране). Там же кнопкам
      // строки удержания нельзя переходить во второй ряд: не поместятся с подписями — останутся значки. С клавишами
      // донабора на невысоком экране просвет над строкой отдаём клавишам.
      second: SecondCallBar(palette: c, unlocked: _unlocked, roomy: !short, gap: _keypad && short ? 0 : 10),
      pad: _pad(call, c),
      // Подпись «Микрофон» не говорит, включён ли он, — озвучке экрана называем само состояние.
      mic: action(
        'call.mute',
        ic.micOff,
        s.mic,
        on: call.muted,
        spoken: call.muted ? s.micMuted : s.micOn,
        onTap: controller.toggleMute,
      ),
      // Донабор, удержание и перевод имеют смысл только в идущем разговоре.
      keypad: action('call.keypad', ic.dialpad, s.keypad, onTap: active ? () => setState(() => _keypad = true) : null),
      // Подпись под кнопкой всегда «Динамик», а значок показывает, куда идёт звук. Озвучке экрана значок
      // не виден — называем ей само устройство, иначе с гарнитурой она говорила бы «Динамик, включено».
      speaker: action(
        'call.speaker',
        speaker.icon,
        s.speaker,
        on: speaker.on,
        toggles: true,
        spoken: speaker.spoken,
        onTap: () => tapSpeaker(context, ref),
      ),
      hold: action(
        'call.hold',
        ic.hold,
        s.hold,
        on: call.held,
        toggles: true,
        onTap: active ? controller.toggleHold : null,
      ),
      transfer: action('call.transfer', ic.transfer, s.transfer, onTap: active ? _transfer : null),
      more: action(
        'call.more',
        ic.more,
        s.tabMore,
        on: _more,
        toggles: true,
        onTap: () => setState(() => _more = !_more),
      ),
      end: CallButton(
        key: const Key('call.hangup'),
        icon: ic.callEnd,
        label: s.hangUp,
        color: c.hangup,
        onColor: c.onHangup,
        onTap: controller.hangUp,
        size: cupertino && !_keypad ? actionSize : 72,
      ),
      onHangUp: controller.hangUp,
    );
  }

  /// Подпись под именем: «Вызов…», «На удержании» или таймер разговора. Озвучка сама скажет, когда фаза
  /// сменилась (собеседник ответил — «Идёт разговор»), — см. [CallStatusLine].
  Widget _status(CallInfo call, CallPalette c, {required double fontSize}) {
    final s = S.of(context);
    final outgoing = call.phase == CallPhase.outgoing;
    return CallStatusLine(
      key: const Key('call.status'),
      word: outgoing ? s.calling : (call.held ? s.onHold : s.inCall),
      ticking: !outgoing && !call.held,
      since: call.since,
      style: TextStyle(fontSize: fontSize, color: c.muted, fontFeatures: const [FontFeature.tabularFigures()]),
    );
  }

  /// Кнопка-пометка записи разговора под именем.
  Widget _record(CallInfo call, CallPalette c, {required bool recording}) {
    // Отдельного отступа сверху нет: у самой кнопки прозрачные поля до 48 точек (около десяти точек над
    // «пилюлей») — они и дают просвет под именем.
    return RecordPill(
      palette: c,
      on: recording,
      // На удержании код до АТС не дойдёт — кнопку не нажать, но пометка остаётся видна.
      onTap: call.held ? null : ref.read(recordingProvider.notifier).toggle,
    );
  }

  /// Клавиши донабора: нажатие уходит в разговор тоном и дописывается в строку над клавишами.
  Widget _pad(CallInfo call, CallPalette c) {
    final controller = ref.read(callProvider.notifier);
    return DtmfPad(
      palette: c,
      tones: _tonesFor == call.id ? _tones : '',
      onKey: (k) {
        controller.sendDtmf(k);
        setState(() {
          if (_tonesFor != call.id) _tones = '';
          _tonesFor = call.id;
          _tones += k;
        });
      },
      onClose: () => setState(() => _keypad = false),
    );
  }
}

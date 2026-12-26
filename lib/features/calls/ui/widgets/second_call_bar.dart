import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/strings.dart';
import '../../../../core/theme/sado_icons.dart';
import '../../../../core/theme/sado_style.dart';
import '../../../../core/widgets/labels_or_icons_row.dart';
import '../../../../core/widgets/min_tap_target.dart';
import '../../../../core/widgets/round_icon_button.dart';
import '../../../../sip/models/call_info.dart';
import '../../../contacts/state/contact_names.dart';
import '../../state/call_controller.dart';
import '../../state/caller_title.dart';
import '../../state/other_call_controller.dart';
import '../../state/pbx_features_controller.dart';

/// Второй звонок под шапкой разговора: карточка «Второй звонок» с «Ответить» и «Отклонить»,
/// пока он звонит, или строка «На удержании: …» с «Переключить», когда звонков два. Нет второго — пусто.
class SecondCallBar extends ConsumerWidget {
  const SecondCallBar({super.key, required this.palette, required this.unlocked, this.roomy = true, this.gap = 10});

  final CallPalette palette;

  /// Разблокирован ли телефон (просит разблокировать, если нет). «Соединить» и «Объединить» отдают разговор
  /// другим людям — это вправе делать только хозяин телефона, как и «Перевести».
  final Future<bool> Function() unlocked;

  /// Экран высокий: если кнопкам строки удержания с подписями не хватает ширины, они встают в два ряда.
  /// На невысоком экране второй ряд отнял бы место у кнопок разговора — там остаются одни значки.
  final bool roomy;

  /// Просвет над карточкой или строкой.
  final double gap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final other = ref.watch(otherCallProvider);
    if (other == null) return const SizedBox.shrink();
    final controller = ref.read(callProvider.notifier);
    // Соединён ли текущий разговор: пока вызов «Сначала поговорить» ещё звонит, переключать и соединять некого.
    final connected = ref.watch(callProvider.select((c) => c?.phase == CallPhase.active && c?.since != null));
    // «Объединить» показываем, только если АТС сообщила, что умеет конференции.
    final canMerge = ref.watch(pbxFeaturesProvider.select((f) => f.canConference));
    // Пока телефон разблокировали, второй звонок мог смениться — тогда соединять уже не то, что выбирали.
    Future<void> owned(VoidCallback act) async {
      if (await unlocked() && context.mounted && ref.read(otherCallProvider)?.id == other.id) act();
    }

    // Ключ — номер звонка: новый второй звонок — новая карточка (и новый короткий отклик вибрацией).
    return Padding(
      padding: EdgeInsets.fromLTRB(16, gap, 16, 0),
      child: other.phase == CallPhase.incoming
          ? _WaitingCard(
              key: ValueKey(other.id),
              who: callerTitle(ref.watch(contactNamesProvider), S.of(context), other),
              palette: palette,
              onAccept: controller.acceptOther,
              onDecline: controller.rejectOther,
            )
          : _HeldStrip(
              call: other,
              palette: palette,
              // «Переключить» и «Соединить» — только когда текущий разговор соединён: пока вызов «Сначала поговорить» ещё
              // звонит, соединять некого.
              onSwap: connected ? controller.swap : null,
              onConnect: connected ? () => unawaited(owned(controller.connectCalls)) : null,
              canMerge: canMerge,
              onMerge: connected ? () => unawaited(owned(controller.conference)) : null,
              wrap: roomy,
            ),
    );
  }
}

/// Карточка второго звонка, который звонит во время разговора. Мелодии нет — разговор не должен
/// прерываться, — только один короткий отклик вибрацией, когда карточка появилась.
class _WaitingCard extends StatefulWidget {
  const _WaitingCard({
    super.key,
    required this.who,
    required this.palette,
    required this.onAccept,
    required this.onDecline,
  });

  /// Кто звонит (см. [callerTitle]).
  final String who;
  final CallPalette palette;
  final VoidCallback onAccept;
  final VoidCallback onDecline;

  @override
  State<_WaitingCard> createState() => _WaitingCardState();
}

class _WaitingCardState extends State<_WaitingCard> {
  @override
  void initState() {
    super.initState();
    unawaited(HapticFeedback.mediumImpact());
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final ic = SadoIcons.of(context);
    final palette = widget.palette;
    final who = widget.who;
    // Кнопки «Отклонить» и «Ответить» — круги 44 точки, а нажимаются с полями до 48 ([MinTapTarget]). Поля
    // взяты из прежних просветов (вокруг кнопок отступы на 2 точки меньше), поэтому круги стоят там же,
    // где стояли, и карточка не стала выше.
    //
    // Для озвучки экрана карточка — отдельный элемент «Второй звонок: Анна», который она сама зачитывает, когда
    // карточка появилась (мелодии нет — без этого человек с озвучкой второй звонок пропустил бы). Кнопки —
    // отдельные элементы со своими названиями.
    return Semantics(
      container: true,
      liveRegion: true,
      label: s.secondCallFrom(who),
      child: Container(
        key: const Key('call.waiting'),
        padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
        decoration: BoxDecoration(color: palette.surface, borderRadius: BorderRadius.circular(18)),
        child: Row(
          children: [
            Expanded(
              // Эти же слова уже сказаны в названии карточки — второй раз их не читаем.
              child: ExcludeSemantics(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(s.secondCall, maxLines: 1, style: TextStyle(fontSize: 12.5, color: palette.muted)),
                    const SizedBox(height: 2),
                    Text(
                      who,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: palette.text),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 6),
            // Небольшие круглые кнопки со значком. Название для озвучки — у самой кнопки; подсказка при долгом
            // нажатии его не повторяет.
            MinTapTarget(
              child: Tooltip(
                key: const Key('call.waiting.decline'),
                message: s.decline,
                excludeFromSemantics: true,
                child: RoundIconButton(
                  icon: ic.callEnd,
                  size: 44,
                  iconSize: 22,
                  color: palette.hangup,
                  iconColor: palette.onHangup,
                  semanticLabel: s.decline,
                  onTap: widget.onDecline,
                ),
              ),
            ),
            const SizedBox(width: 6),
            MinTapTarget(
              child: Tooltip(
                key: const Key('call.waiting.accept'),
                message: s.answerVerb,
                excludeFromSemantics: true,
                child: RoundIconButton(
                  icon: ic.call,
                  size: 44,
                  iconSize: 22,
                  color: palette.go,
                  iconColor: palette.onGo,
                  semanticLabel: s.answerVerb,
                  onTap: widget.onAccept,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Строка «На удержании: …» с кнопками «Переключить», «Соединить» и «Объединить» — когда идут два разговора.
/// Кнопки стоят под надписью: в одну строку с ней на узком экране не помещается имя.
class _HeldStrip extends StatelessWidget {
  const _HeldStrip({
    required this.call,
    required this.palette,
    required this.onSwap,
    required this.onConnect,
    required this.canMerge,
    required this.onMerge,
    required this.wrap,
  });

  final CallInfo call;
  final CallPalette palette;

  /// null — кнопка неактивна (текущий вызов ещё не соединился): движок такое нажатие всё равно бы пропустил,
  /// а «живая» кнопка, которая ничего не делает, сбивает с толку.
  final VoidCallback? onSwap;

  /// null — «Соединить» неактивна (текущий вызов ещё не соединился).
  final VoidCallback? onConnect;

  /// Показывать ли «Объединить» (конференция) — только если АТС это умеет.
  final bool canMerge;

  /// null — «Объединить» неактивна (текущий вызов ещё не соединился).
  final VoidCallback? onMerge;

  /// Можно ли кнопкам, которым не хватает ширины, встать во второй ряд (см. [SecondCallBar.roomy]).
  final bool wrap;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final ic = SadoIcons.of(context);
    // Просвет между значком и подписью — как у TextButton.icon: 8 точек, с крупным шрифтом меньше (до 4).
    final scale = (MediaQuery.textScalerOf(context).scale(14) / 14).clamp(1.0, 2.0) - 1;
    final gap = 8 - 4 * scale;
    final buttonStyle = TextButton.styleFrom(
      foregroundColor: palette.accent,
      disabledForegroundColor: palette.muted.withValues(alpha: 0.5),
      // Сама кнопка (её подсветка при нажатии) — прежнего размера, как была с плотностью compact: 56×32. А область
      // нажатия вокруг неё — обычные 48×48: плотность compact урезала её до 40.
      minimumSize: const Size(56, 32),
      padding: const EdgeInsets.symmetric(horizontal: 10),
    );
    // Кнопка со значком и подписью. Если подписи всех кнопок в ряд не помещаются, а второй ряд не разрешён (или
    // не помогает), ряд ([LabelsOrIconsRow]) прячет подписи у всех разом — остаются одни значки, подпись видна
    // в подсказке при долгом нажатии. Для озвучки подпись есть всегда: она задана кнопке, а не тексту, который
    // может пропасть с экрана.
    Widget button(Key key, IconData icon, String label, VoidCallback? onPressed) => Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: TextButton(
        key: key,
        onPressed: onPressed,
        style: buttonStyle,
        child: Semantics(
          label: label,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 20),
              Flexible(
                child: CollapsibleLabel(
                  child: ExcludeSemantics(
                    child: Padding(
                      padding: EdgeInsetsDirectional.only(start: gap),
                      child: Text(label, maxLines: 1, softWrap: false),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return Container(
      key: const Key('call.other'),
      padding: const EdgeInsets.fromLTRB(14, 6, 4, 0),
      decoration: BoxDecoration(color: palette.surface, borderRadius: BorderRadius.circular(18)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(ic.hold, size: 18, color: palette.muted),
              const SizedBox(width: 8),
              Expanded(
                // «Живая область»: строка появилась (ответили на второй) или в ней сменилось имя («Переключить») —
                // озвучка сама скажет, кто теперь на удержании. container — своя ячейка, без соседних кнопок.
                child: Semantics(
                  container: true,
                  liveRegion: true,
                  child: Text(
                    '${s.onHold}: ${s.caller(call.name, call.number)}',
                    key: const Key('call.other.title'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, color: palette.text),
                  ),
                ),
              ),
            ],
          ),
          // Три кнопки («Объединить» — если АТС умеет конференции). Не помещаются с подписями в один ряд (узкий
          // экран, длинные слова, крупный шрифт) — на высоком экране встают в два ряда, на невысоком остаются одни
          // значки. Сами кнопки не уменьшаются: область нажатия каждой — не меньше 48×48.
          Align(
            alignment: Alignment.centerRight,
            child: LabelsOrIconsRow(
              wrap: wrap,
              children: [
                button(const Key('call.swap'), ic.swapCalls, s.swapCalls, onSwap),
                button(const Key('call.connect'), ic.connectCalls, s.connectCalls, onConnect),
                if (canMerge) button(const Key('call.merge'), ic.conference, s.mergeCalls, onMerge),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/strings.dart';
import '../../../core/models/history_entry.dart';
import '../../../core/theme/sado_icons.dart';
import '../../../core/theme/sado_style.dart';
import '../../../core/utils/formatting.dart';
import '../../../core/utils/phone_number.dart';
import '../../../core/widgets/avatar.dart';
import '../../../core/widgets/list_group.dart';
import '../../../core/widgets/screen_title.dart';
import '../../../core/widgets/segmented.dart';
import '../../contacts/ui/contact_form.dart';
import '../state/history_list.dart';
import '../state/missed_only_controller.dart';

/// История звонков с фильтром «Все / Пропущенные».
class HistoryScreen extends ConsumerWidget {
  const HistoryScreen({super.key, required this.onCall, required this.onPrefill});

  /// Позвонить на номер из истории. Сам звонок начинает тот, кто показывает экран (главный экран приложения):
  /// история о звонках ничего не знает.
  final void Function(String number, {String? name}) onCall;

  /// Подставить номер в поле набора, не звоня. Так перезваниваем на номер со звёздочкой или решёткой, который прислал
  /// звонящий: это может быть служебный код АТС («*72…» включает переадресацию), и набирать его одним касанием нельзя.
  final void Function(String number) onPrefill;

  void _redial(HistoryEntry entry, String? name) => entry.kind != CallKind.outgoing && hasServiceCode(entry.number)
      ? onPrefill(entry.number)
      : onCall(entry.number, name: name);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    // В стиле «Материал» заголовок и фильтр стоят в общей верхней строке главного экрана (см. HomeShell).
    final unifiedHome = SadoStyle.of(context).unifiedHome;
    final missedOnly = ref.watch(missedOnlyProvider);
    // Строки уже отобраны фильтром, подписаны именами из контактов и (в стиле «Материал») разбиты по дням:
    // «Сегодня», «Вчера», «Раньше» — это делает `historyListProvider`. Он же следит за сменой дня.
    final items = ref.watch(historyListProvider(unifiedHome));
    String dayTitle(DayLabel day) => switch (day) {
      DayLabel.today => s.today,
      DayLabel.yesterday => s.yesterdayTitle,
      DayLabel.earlier => s.earlier,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!unifiedHome) ...[
          ScreenTitle(s.history),
          Padding(
            // Снизу 8, а не 12: у переключателя свои прозрачные поля до 48 точек высотой (около четырёх точек
            // под плашкой), и список начинается там же, где раньше.
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Segmented<bool>(
              options: {false: s.filterAll, true: s.filterMissed},
              selected: missedOnly,
              onChanged: ref.read(missedOnlyProvider.notifier).set,
            ),
          ),
        ],
        Expanded(
          child: items.isEmpty
              ? const _EmptyHistory()
              // Строится по мере прокрутки: на экране и рядом с ним — только видимые строки.
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 16),
                  itemCount: items.length,
                  // Окно «сохранить контакт» открываем от имени экрана (context), а не строки: строку список
                  // может убрать, пока окно открыто (поднялась клавиатура), а экран остаётся.
                  itemBuilder: (_, index) => switch (items[index]) {
                    HistoryDayItem(:final day) => _DayTitle(dayTitle(day)),
                    final HistoryEntryItem item => ListGroupRow(
                      first: item.first,
                      last: item.last,
                      child: _HistoryRow(
                        entry: item.entry,
                        name: item.name,
                        day: item.day,
                        unifiedHome: unifiedHome,
                        // На скрытый номер перезвонить нельзя.
                        onTap: item.entry.number.isEmpty ? null : () => _redial(item.entry, item.name),
                        // Долгое нажатие на незнакомый номер — сохранить его в контакты.
                        onLongPress: item.entry.number.isEmpty || item.name != null
                            ? null
                            : () => showContactForm(context, ref, number: item.entry.number),
                      ),
                    ),
                  },
                ),
        ),
      ],
    );
  }
}

/// Надпись вместо списка, когда звонков ещё не было (или нет пропущенных).
class _EmptyHistory extends StatelessWidget {
  const _EmptyHistory();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Text(
          S.of(context).historyEmpty,
          textAlign: TextAlign.center,
          style: TextStyle(color: SadoStyle.of(context).palette.muted, fontSize: 15),
        ),
      ),
    );
  }
}

/// Заголовок дня в истории стиля «Материал»: «Сегодня», «Вчера», «Раньше».
class _DayTitle extends StatelessWidget {
  const _DayTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 12, 20, 8),
      // Для озвучки экрана — заголовок: по заголовкам озвучка умеет прыгать, не перебирая каждый звонок.
      child: Semantics(
        container: true,
        header: true,
        child: Text(
          text,
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: SadoStyle.of(context).palette.accent),
        ),
      ),
    );
  }
}

/// Строка истории: кто звонил, когда и чем закончилось.
class _HistoryRow extends StatelessWidget {
  const _HistoryRow({
    required this.entry,
    required this.name,
    required this.day,
    required this.onTap,
    this.onLongPress,
    this.unifiedHome = false,
  });

  /// Вид строки в духе Material Design: время стоит в подписи, справа — значок трубки.
  final bool unifiedHome;

  final HistoryEntry entry;

  /// К какому дню относится звонок (сегодня, вчера, раньше) — от этого зависит, как написано время.
  final DayLabel day;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Имя для показа: из самой записи или из контактов.
  final String? name;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final p = SadoStyle.of(context).palette;
    final missed = entry.kind == CallKind.missed;
    final ic = SadoIcons.of(context);
    // Значок направления звонка и его название для озвучки экрана: на глаз направление видно по стрелке.
    // У пропущенного значок не называем: «пропущен» уже написано в строке, иначе прозвучало бы дважды.
    final (icon, direction) = switch (entry.kind) {
      CallKind.outgoing => (ic.outgoing, s.historyOutgoing),
      CallKind.incoming => (ic.incoming, s.historyIncoming),
      CallKind.missed => (ic.missed, null),
    };
    final d = splitDuration(entry.seconds);
    final length = missed ? s.missed : (d.minutes ? s.minutes(d.value) : s.seconds(d.value));
    // Под именем — номер, под «голым» номером — только длительность.
    final clock = '${twoDigits(entry.at.hour)}:${twoDigits(entry.at.minute)}';
    final when = switch (day) {
      DayLabel.today => clock,
      // В стиле «Материал» день уже написан в заголовке группы, поэтому в строке — только время.
      DayLabel.yesterday => unifiedHome ? clock : s.yesterday,
      DayLabel.earlier => '${twoDigits(entry.at.day)}.${twoDigits(entry.at.month)}',
    };
    final details = [
      // Номер — в читаемом виде, как в контактах; хранится и сравнивается он как есть.
      if (name != null && entry.number.isNotEmpty) formatNumber(entry.number),
      length,
      if (unifiedHome) when,
    ].join(unifiedHome ? ' • ' : ' · ');

    // Для озвучки экрана: строка — кнопка «позвонить» (на вид это понятно по значку трубки или по привычке).
    // У скрытого номера нажимать нечего — тогда это просто строка, без «кнопки». Долгое нажатие на незнакомый
    // номер сохраняет его в контакты — озвучка так и подскажет: «нажмите и удерживайте — новый контакт».
    return Semantics(
      container: true,
      button: onTap != null,
      onTapHint: onTap == null ? null : s.call,
      onLongPressHint: onLongPress == null ? null : s.newContact,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              Avatar(name: name),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.caller(name, entry.number),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 16, color: missed ? p.danger : p.text),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Icon(icon, size: 14, color: missed ? p.danger : p.muted, semanticLabel: direction),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            details,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 13, color: p.muted),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (unifiedHome)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Icon(ic.call, size: 22, color: onTap == null ? p.divider : p.text),
                )
              else
                Text(when, style: TextStyle(fontSize: 13, color: p.muted)),
            ],
          ),
        ),
      ),
    );
  }
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/strings.dart';
import '../../../../core/models/account.dart';
import '../../../../core/settings/settings_controller.dart';
import '../../../../core/widgets/list_group.dart';
import '../../../../core/widgets/section_label.dart';
import '../../../contacts/state/phone_contact_list_controller.dart';
import '../../../contacts/ui/phone_contacts_access.dart';
import 'choice_row.dart';
import 'ring_rows.dart';
import 'setting_note.dart';
import 'setting_switch.dart';

/// Раздел настроек про входящие и общее: «Не беспокоить», мелодия и вибрация, показ контактов телефона,
/// способ ответа на звонок и язык приложения.
class GeneralSection extends ConsumerWidget {
  const GeneralSection({super.key, required this.account});

  /// Кто вошёл: от этого зависит, какие строки показывать (в демонстрации мелодии и контактов телефона нет).
  final Account? account;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final account = this.account;
    final dnd = ref.watch(settingsProvider.select((v) => v.dnd));
    final phoneContacts = ref.watch(settingsProvider.select((v) => v.phoneContacts));
    final answerMode = ref.watch(settingsProvider.select((v) => v.answerMode));
    final lang = ref.watch(settingsProvider.select((v) => v.lang));
    final controller = ref.read(settingsProvider.notifier);

    return SliverList.list(
      children: [
        SectionLabel(s.dnd),
        SettingSwitch(key: const Key('settings.dnd'), title: s.dnd, value: dnd, onChanged: controller.setDnd),
        SettingNote(s.dndNote),
        // Мелодию входящих выбирает сам телефон: где это нельзя, строки сами себя не покажут (RingRows).
        // В демонстрации звонков через телефон нет.
        if (account != null && !account.isDemo) const RingRows(),
        if (phoneContactsAvailable(account)) ...[
          SectionLabel(s.phoneContactsTitle),
          SettingSwitch(
            key: const Key('settings.phoneContacts'),
            title: s.phoneContactsTitle,
            value: phoneContacts,
            // Включение просит разрешение у телефона (не дали — сообщение внизу экрана, где его дать);
            // выключение просто прячет контакты.
            onChanged: (on) => on ? askPhoneContacts(context, ref) : controller.setPhoneContacts(false),
          ),
        ],
        const SizedBox(height: 18),
        ListGroup(
          dividerIndent: 16,
          children: [
            ChoiceRow<AnswerMode>(
              key: const Key('settings.answer'),
              title: s.answerBy,
              options: {
                AnswerMode.auto: s.answerAuto,
                AnswerMode.buttons: s.answerButtons,
                AnswerMode.swipe: s.answerSwipe,
                AnswerMode.pill: s.answerPill,
                AnswerMode.slider: s.answerSlider,
              },
              selected: answerMode,
              onChanged: controller.setAnswerMode,
            ),
            ChoiceRow<String>(
              key: const Key('settings.language'),
              title: s.language,
              // Пустая строка — «как в телефоне»: в Map нельзя удобно держать null-ключ с подписью.
              options: {'': s.langSystem, ...S.languageNames},
              selected: lang ?? '',
              // Название языка озвучка читает на нём самом: «Deutsch» — немецким голосом.
              localeOf: (code) => code.isEmpty ? null : Locale(code),
              onChanged: (v) => controller.setLang(v.isEmpty ? null : v),
            ),
          ],
        ),
      ],
    );
  }
}

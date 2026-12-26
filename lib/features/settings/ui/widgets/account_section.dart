import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/diagnostics/diagnostics_log_provider.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/models/account.dart';
import '../../../../core/settings/settings_controller.dart';
import '../../../../core/storage/prefs_provider.dart';
import '../../../../core/theme/sado_icons.dart';
import '../../../../core/theme/sado_style.dart';
import '../../../../core/widgets/avatar.dart';
import '../../../../core/widgets/list_group.dart';
import '../../../../core/widgets/section_label.dart';
import '../../../../session/session_controller.dart';
import '../../../contacts/state/contacts_controller.dart';
import 'sign_out_sheet.dart';

/// Раздел настроек «Учётная запись»: номер, сервер и кнопка «Выйти».
class AccountSection extends ConsumerStatefulWidget {
  const AccountSection({super.key, required this.account});

  final Account account;

  @override
  ConsumerState<AccountSection> createState() => _AccountSectionState();
}

class _AccountSectionState extends ConsumerState<AccountSection> {
  /// Идёт выход — только для показа. Он занимает до нескольких секунд (приложение сообщает АТС, что push
  /// больше не нужен, стирает историю, справочник и пароль), и всё это время кнопка выключена и показывает
  /// ожидание. Второй выход поверх первого не начнётся и без этого: его не допускает сам `SessionController`
  /// (выход просит не только эта кнопка), а второе нажатие получит тот выход, что уже идёт.
  bool _leaving = false;

  /// Свои контакты выход сам не стирает (человек мог просто сменить АТС), но и молча их не оставляет: телефон бывает
  /// общим. Поэтому, если они есть, сначала спрашиваем.
  Future<void> _askAndSignOut() async {
    if (!ref.read(contactsProvider.notifier).hasOwn) return _signOut(eraseContacts: false);
    final erase = await askAboutContacts(context);
    if (erase == null || !mounted) return;
    await _signOut(eraseContacts: erase);
  }

  Future<void> _signOut({required bool eraseContacts}) async {
    setState(() => _leaving = true);
    // Всё нужное берём до ожидания: после выхода этого экрана (и ref) может уже не быть.
    final log = ref.read(diagnosticsLogProvider);
    final prefs = ref.read(prefsProvider);
    final settings = ref.read(settingsProvider.notifier);
    try {
      await ref.read(sessionProvider.notifier).signOut();
      // Контакты — после выхода: сорвись он, человек остался бы в своей учётной записи, но уже без них.
      if (eraseContacts) {
        await ContactsController.eraseStored(prefs);
        // И контакты телефона следующему вошедшему сами не покажутся.
        settings.setPhoneContacts(false);
      }
      // После удачного выхода этот экран сменяется экраном входа — возвращать кнопку уже некому.
    } catch (e, stack) {
      log.error('AccountSection.signOut', e, stack: stack, text: 'выход не удался');
      // Выйти не получилось (например, телефон не дал стереть пароль): говорим об этом и возвращаем кнопку.
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(S.of(context).signOutFailed)));
    } finally {
      if (mounted) setState(() => _leaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final p = SadoStyle.of(context).palette;
    final account = widget.account;
    return SliverList.list(
      children: [
        SectionLabel(s.account),
        ListGroup(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
              child: Row(
                children: [
                  Avatar(icon: SadoIcons.of(context).person),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(account.number, style: TextStyle(fontSize: 16, color: p.text)),
                        const SizedBox(height: 2),
                        Text(
                          account.server,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13, color: p.muted),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    key: const Key('settings.signOut'),
                    onPressed: _leaving ? null : _askAndSignOut,
                    style: TextButton.styleFrom(foregroundColor: p.danger),
                    // Пока идёт выход, вместо слова — кружок ожидания. Слово остаётся на месте невидимым,
                    // чтобы кнопка не меняла ширину, но не озвучивается: «Выйти» говорит кружок, иначе прозвучало
                    // бы дважды.
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Visibility.maintain(
                          visible: !_leaving,
                          child: ExcludeSemantics(excluding: _leaving, child: Text(s.signOut)),
                        ),
                        if (_leaving)
                          SizedBox(
                            key: const Key('settings.signOut.busy'),
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: p.danger,
                              semanticsLabel: s.signOut,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

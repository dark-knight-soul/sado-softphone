import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/strings.dart';
import '../../../../core/theme/sado_style.dart';
import '../../../../core/widgets/sheet_title.dart';

/// Спрашивает при выходе, что делать со своими контактами. true — удалить, false — оставить, null — не выходить.
Future<bool?> askAboutContacts(BuildContext context) => showModalBottomSheet<bool>(
  context: context,
  // Крупный шрифт на маленьком экране: лист растёт выше половины экрана и прокручивается.
  isScrollControlled: true,
  useSafeArea: true,
  builder: (context) => const _SignOutSheet(),
);

class _SignOutSheet extends StatelessWidget {
  const _SignOutSheet();

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final p = SadoStyle.of(context).palette;
    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SheetTitle(s.signOutContacts, padding: SheetTitle.listPadding),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(s.signOutContactsNote, style: TextStyle(fontSize: 14, height: 1.35, color: p.muted)),
            ),
            ListTile(
              key: const Key('signOut.eraseContacts'),
              title: Text(s.signOutErase, style: TextStyle(color: p.danger)),
              onTap: () => Navigator.of(context).pop(true),
            ),
            ListTile(
              key: const Key('signOut.keepContacts'),
              title: Text(s.signOutKeep),
              onTap: () => Navigator.of(context).pop(false),
            ),
            ListTile(key: const Key('signOut.cancel'), title: Text(s.cancel), onTap: () => Navigator.of(context).pop()),
            // Запас снизу, чтобы последняя строка не прижималась к полоске жестов.
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }
}

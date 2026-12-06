import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/strings.dart';
import '../../../../platform/phone_settings_provider.dart';
import 'setting_note.dart';

/// Строка про «Автозапуск» на телефонах Xiaomi: кнопка открывает системный экран с переключателями.
/// Проверить, включён ли он, приложение не может, поэтому кнопка видна всегда (на других телефонах её нет).
class AutostartRow extends ConsumerStatefulWidget {
  const AutostartRow({super.key});

  @override
  ConsumerState<AutostartRow> createState() => _AutostartRowState();
}

class _AutostartRowState extends ConsumerState<AutostartRow> {
  bool _has = false;

  @override
  void initState() {
    super.initState();
    unawaited(
      ref.read(phoneSettingsProvider).hasAutostartSettings().then((value) {
        if (mounted) setState(() => _has = value);
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_has) return const SizedBox.shrink();
    final s = S.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextButton(
            key: const Key('settings.autostart'),
            onPressed: () => ref.read(phoneSettingsProvider).openAutostartSettings(),
            child: Text(s.autostartAsk),
          ),
          SettingNote(s.autostartNote, padding: const EdgeInsets.fromLTRB(4, 0, 4, 0)),
        ],
      ),
    );
  }
}

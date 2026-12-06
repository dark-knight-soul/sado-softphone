import 'package:material_ui/material_ui.dart';

import '../../../../core/widgets/recheck_on_resume.dart';
import 'setting_note.dart';

/// Строка «разрешение не дано — вот кнопка, чтобы его дать». Видна, только пока разрешения нет;
/// после возвращения из системного окна перепроверяет его сама.
class PermissionRow extends StatefulWidget {
  const PermissionRow({super.key, required this.allowed, required this.open, required this.ask, required this.note});

  /// Дано ли разрешение сейчас.
  final Future<bool> Function() allowed;

  /// Открыть системный экран, где оно даётся.
  final Future<void> Function() open;
  final String ask;
  final String note;

  @override
  State<PermissionRow> createState() => _PermissionRowState();
}

class _PermissionRowState extends State<PermissionRow> with RecheckOnResume<PermissionRow> {
  bool _allowed = true;

  // При открытии и когда человек вернулся из системного окна.
  @override
  Future<void> recheck() async {
    final value = await widget.allowed();
    if (mounted) setState(() => _allowed = value);
  }

  @override
  Widget build(BuildContext context) {
    if (_allowed) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextButton(onPressed: widget.open, child: Text(widget.ask)),
          SettingNote(widget.note, padding: const EdgeInsets.fromLTRB(4, 0, 4, 0)),
        ],
      ),
    );
  }
}

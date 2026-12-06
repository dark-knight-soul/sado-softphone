import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/strings.dart';
import '../../../../core/theme/sado_icons.dart';

/// Кнопки экрана входа: «Войти», вход по QR-коду, вставка ссылки настройки и знакомство без АТС.
class LoginActions extends StatelessWidget {
  const LoginActions({
    super.key,
    required this.busy,
    required this.onSubmit,
    required this.onScan,
    required this.onPaste,
    required this.onDemo,
  });

  /// Идёт вход: кнопки не нажимаются, на главной написано «Входим…».
  final bool busy;
  final VoidCallback onSubmit;
  final VoidCallback onScan;
  final VoidCallback onPaste;
  final VoidCallback onDemo;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FilledButton(
          key: const Key('login.submit'),
          onPressed: busy ? null : onSubmit,
          child: Text(busy ? s.signingIn : s.signIn),
        ),
        const SizedBox(height: 8),
        TextButton.icon(
          key: const Key('login.qr'),
          onPressed: busy ? null : onScan,
          icon: Icon(SadoIcons.of(context).qr),
          label: Text(s.signInQr),
        ),
        TextButton.icon(
          key: const Key('login.paste'),
          onPressed: busy ? null : onPaste,
          icon: Icon(SadoIcons.of(context).paste),
          label: Text(s.pasteSetup),
        ),
        TextButton(key: const Key('login.demo'), onPressed: busy ? null : onDemo, child: Text(s.tryDemo)),
      ],
    );
  }
}

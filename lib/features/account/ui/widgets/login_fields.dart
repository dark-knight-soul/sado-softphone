import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/strings.dart';
import '../../../../core/theme/sado_icons.dart';
import '../../../../core/theme/sado_style.dart';

/// Поля экрана входа: адрес сервера, номер и пароль. Сами значения держит экран (в [server], [number],
/// [password]); здесь — только то, что касается самих полей: «глаз» у пароля и предупреждение
/// о незашифрованном адресе.
class LoginFields extends StatefulWidget {
  const LoginFields({
    super.key,
    required this.server,
    required this.number,
    required this.password,
    required this.enabled,
    required this.onSubmit,
  });

  final TextEditingController server;
  final TextEditingController number;
  final TextEditingController password;

  /// false — идёт вход, поля менять нельзя.
  final bool enabled;

  /// Нажали «Готово» на клавиатуре в поле пароля.
  final VoidCallback onSubmit;

  @override
  State<LoginFields> createState() => _LoginFieldsState();
}

class _LoginFieldsState extends State<LoginFields> {
  bool _hidePassword = true;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final p = SadoStyle.of(context).palette;
    String? required(String? v) => (v == null || v.trim().isEmpty) ? s.fieldRequired : null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextFormField(
          key: const Key('login.server'),
          controller: widget.server,
          enabled: widget.enabled,
          validator: required,
          keyboardType: TextInputType.url,
          autocorrect: false,
          textInputAction: TextInputAction.next,
          // Перерисовываем поля при вводе: под адресом появляется предупреждение о незашифрованном адресе.
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(labelText: s.server, hintText: 'pbx.example.com'),
        ),
        if (widget.server.text.trim().toLowerCase().startsWith('ws://'))
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
            child: Text(
              s.insecureServer,
              key: const Key('login.insecure'),
              style: TextStyle(fontSize: 13, height: 1.35, color: p.danger),
            ),
          ),
        const SizedBox(height: 12),
        TextFormField(
          key: const Key('login.number'),
          controller: widget.number,
          enabled: widget.enabled,
          validator: required,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          textInputAction: TextInputAction.next,
          decoration: InputDecoration(labelText: s.number, hintText: '1003'),
        ),
        const SizedBox(height: 12),
        TextFormField(
          key: const Key('login.password'),
          controller: widget.password,
          enabled: widget.enabled,
          validator: required,
          obscureText: _hidePassword,
          autocorrect: false,
          enableSuggestions: false,
          onFieldSubmitted: (_) => widget.onSubmit(),
          decoration: InputDecoration(
            labelText: s.password,
            suffixIcon: IconButton(
              icon: Icon(
                _hidePassword ? SadoIcons.of(context).show : SadoIcons.of(context).hide,
                color: p.muted,
                semanticLabel: _hidePassword ? s.showPassword : s.hidePassword,
              ),
              onPressed: () => setState(() => _hidePassword = !_hidePassword),
            ),
          ),
        ),
      ],
    );
  }
}

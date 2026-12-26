import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/strings.dart';
import '../../../../core/theme/sado_icons.dart';
import '../../../../core/theme/sado_style.dart';
import '../../../../core/utils/server_address.dart';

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
    required this.onPasswordShown,
  });

  final TextEditingController server;
  final TextEditingController number;
  final TextEditingController password;

  /// false — идёт вход, поля менять нельзя.
  final bool enabled;

  /// Нажали «Готово» на клавиатуре в поле пароля.
  final VoidCallback onSubmit;

  /// Пароль открыли «глазом» или снова спрятали.
  final ValueChanged<bool> onPasswordShown;

  @override
  State<LoginFields> createState() => _LoginFieldsState();
}

class _LoginFieldsState extends State<LoginFields> {
  bool _hidePassword = true;

  /// Приложение свернули или его закрыло другое окно — открытый пароль прячем: вернуться может уже не хозяин.
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onInactive: () {
        if (!_hidePassword) setState(() => _hidePassword = true);
      },
      // О том, что пароль спрятан, говорим, только когда вернулись: скажи мы сразу, телефон успел бы снять для списка
      // недавних приложений ещё не перерисованное окно — с паролем.
      onResume: _report,
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  /// Что сообщили в последний раз.
  bool _reported = false;

  void _report() {
    if (_reported == !_hidePassword) return;
    _reported = !_hidePassword;
    widget.onPasswordShown(_reported);
  }

  void _togglePassword() {
    setState(() => _hidePassword = !_hidePassword);
    _report();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final p = SadoStyle.of(context).palette;
    String? required(String? v) => (v == null || v.trim().isEmpty) ? s.fieldRequired : null;
    String? address(String? v) => required(v) ?? (cleanServerAddress(v!) == null ? s.badServer : null);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextFormField(
          key: const Key('login.server'),
          controller: widget.server,
          enabled: widget.enabled,
          validator: address,
          keyboardType: TextInputType.url,
          autocorrect: false,
          textInputAction: TextInputAction.next,
          // Перерисовываем поля при вводе: под адресом появляется предупреждение о незашифрованном адресе.
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(labelText: s.server, hintText: 'pbx.example.com', errorMaxLines: 3),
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
          decoration: InputDecoration(labelText: s.number, hintText: '1003', errorMaxLines: 3),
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
            errorMaxLines: 3,
            suffixIcon: IconButton(
              icon: Icon(
                _hidePassword ? SadoIcons.of(context).show : SadoIcons.of(context).hide,
                color: p.muted,
                semanticLabel: _hidePassword ? s.showPassword : s.hidePassword,
              ),
              onPressed: _togglePassword,
            ),
          ),
        ),
      ],
    );
  }
}

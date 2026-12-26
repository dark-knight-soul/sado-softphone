import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/diagnostics/diagnostics_log_provider.dart';
import '../../../core/l10n/strings.dart';
import '../../../core/models/account.dart';
import '../../../core/theme/sado_style.dart';
import '../../../core/utils/server_address.dart';
import '../../../platform/phone_links.dart';
import '../../../platform/phone_links_provider.dart';
import '../../../platform/phone_window_provider.dart';
import '../../../session/session_controller.dart';
import '../../../sip/models/link_status.dart';
import '../state/setup_link.dart';
import '../state/setup_request_controller.dart';
import 'widgets/login_actions.dart';
import 'widgets/login_fields.dart';
import 'widgets/login_header.dart';

/// Экран входа: адрес сервера, номер и пароль. Поля можно заполнить QR-кодом или ссылкой настройки;
/// отсюда же запускается знакомство с приложением без АТС.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _server = TextEditingController();
  final _number = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  LinkError? _error;

  /// Окно телефона: пока пароль показан, прячем его от снимков экрана.
  late final _window = ref.read(phoneWindowProvider);
  bool _passwordShown = false;

  void _onPasswordShown(bool shown) {
    _passwordShown = shown;
    unawaited(_window.hideFromCapture(shown));
  }

  /// Адрес сервера из ссылки настройки, которой заполнены поля, — над кнопкой просим его проверить.
  String? _fromLink;

  /// «Сервер: pbx.example.com» — куда приложение подключится на самом деле; null — это не адрес.
  static String? _hostLine(S s, String address) {
    final clean = cleanServerAddress(address);
    return clean == null ? null : '${s.server}: ${serverHost(clean)}';
  }

  @override
  void initState() {
    super.initState();
    // Ссылка настройки (QR-код) заполняет форму, но не входит: «Войти» человек нажимает сам.
    // fireImmediately: ссылка могла прийти раньше, чем экран построился.
    ref.listenManual(setupRequestProvider, (_, next) {
      if (next == null) return;
      // Идёт вход — поля не подменяем, но и ссылку не теряем: она ждёт в запросе, чем кончится вход
      // (см. [_signIn]).
      if (_busy) return;
      _applyLink(next);
      // Забываем запрос (и пароль в нём) после кадра: стирать состояние посреди рассылки нельзя.
      unawaited(
        Future.microtask(() {
          if (mounted) ref.read(setupRequestProvider.notifier).clear();
        }),
      );
    }, fireImmediately: true);
  }

  /// Переносит данные ссылки в поля. Пароль после этого хранится только в поле пароля.
  void _applyLink(SetupLink link) {
    if (_busy) return; // идёт вход — не подменяем данные у него под ногами
    _server.text = link.server;
    _number.text = link.number;
    _password.text = link.password ?? '';
    setState(() {
      _fromLink = link.server;
      _error = null;
    });
  }

  /// Короткое сообщение внизу экрана; прежнее, если ещё висит, убираем.
  void _say(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  /// «Войти по QR-коду»: открываем сканер и переносим прочитанную ссылку настройки в поля.
  /// Как и ссылка, код только заполняет форму — «Войти» человек нажимает сам.
  Future<void> _scan() async {
    final s = S.of(context);
    final scan = await ref.read(phoneLinksProvider).scanQr(hint: s.scanHint, close: s.cancel);
    if (!mounted) return;
    switch (scan.status) {
      case QrScanStatus.ok:
        final link = parseSetupLink(scan.text ?? '');
        if (link == null) {
          _say(s.scanNotSetup);
        } else {
          _applyLink(link);
        }
      case QrScanStatus.cancelled:
        break;
      case QrScanStatus.denied:
        _say(s.scanNoCamera);
      case QrScanStatus.unavailable:
        // Сканера здесь нет (например, в браузере) — подсказываем прежний путь: обычная камера телефона.
        _say(s.qrHint);
    }
  }

  /// Запасной путь: камера только скопировала текст QR-кода — берём ссылку из буфера обмена.
  Future<void> _paste() async {
    // Журнал берём до ожидания: после него экрана (и ref) может уже не быть.
    final log = ref.read(diagnosticsLogProvider);
    String? text;
    try {
      text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    } catch (e, stack) {
      log.error('LoginScreen.paste', e, stack: stack, text: 'буфер обмена недоступен');
      text = null; // буфер недоступен — то же, что в нём нет ссылки
    }
    if (!mounted) return;
    final link = text == null ? null : parseSetupLink(text);
    if (link == null) {
      _say(S.of(context).noSetupInClipboard);
      return;
    }
    _applyLink(link);
    // Пароль из ссылки уже в поле. В буфере обмена его могли бы прочитать другие приложения — стираем.
    if (link.password == null) return;
    try {
      await Clipboard.setData(const ClipboardData(text: ''));
    } catch (e, stack) {
      log.error('LoginScreen.paste', e, stack: stack, text: 'буфер обмена не очистился');
    }
  }

  @override
  void dispose() {
    // Экран ушёл с открытым паролем (вошли) — окно снова обычное.
    if (_passwordShown) unawaited(_window.hideFromCapture(false));
    _server.dispose();
    _number.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    // Адрес уже проверен полем (LoginFields); здесь он приводится к виду, в котором идёт дальше.
    final server = cleanServerAddress(_server.text);
    if (server == null) return;
    await _signIn(server: server, number: _number.text.trim(), password: _password.text);
  }

  /// Вход проверяет номер и пароль на АТС; при отказе показываем причину прямо под полями.
  ///
  /// Ссылка настройки, пришедшая во время входа, ждёт его конца. Вход не удался — переносим её в поля, как
  /// любую ссылку на этом экране. Удался — запрос остаётся, и главный экран поступает с ним как со всякой
  /// ссылкой после входа: объясняет, что сначала нужно выйти.
  Future<void> _signIn({required String server, required String number, required String password}) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final log = ref.read(diagnosticsLogProvider);
    LinkStatus result;
    try {
      result = await ref.read(sessionProvider.notifier).signIn(server: server, number: number, password: password);
    } catch (e, stack) {
      log.error('LoginScreen.signIn', e, stack: stack, text: 'вход прервался ошибкой');
      result = const LinkStatus(LinkState.failed, LinkError.other);
    }
    if (!mounted || result.isOnline) return;
    setState(() {
      _busy = false;
      _error = result.error ?? LinkError.other;
    });
    final pending = ref.read(setupRequestProvider);
    if (pending != null) {
      _applyLink(pending);
      ref.read(setupRequestProvider.notifier).clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final p = SadoStyle.of(context).palette;
    final errorText = switch (_error) {
      null => null,
      LinkError.auth => s.errAuth,
      LinkError.network => s.errNetwork,
      LinkError.other => s.errOther,
    };

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Form(
                key: _form,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const LoginHeader(),
                    const SizedBox(height: 36),
                    LoginFields(
                      server: _server,
                      number: _number,
                      password: _password,
                      enabled: !_busy,
                      onSubmit: _submit,
                      onPasswordShown: _onPasswordShown,
                    ),
                    if (errorText != null) ...[
                      const SizedBox(height: 14),
                      // «Живая область»: программа чтения с экрана сама произносит причину отказа — иначе
                      // незрячий человек после «Войти» не узнает, что вход не удался. container — своя ячейка
                      // озвучки: без неё флаг слился бы с соседними надписями и они зачитывались бы заново.
                      // Ключ — чтобы при появлении или исчезновении одной из двух живых областей Flutter не путал
                      // их местами: иначе узел ошибки получал бы текст «данных из ссылки», и та звучала бы заново.
                      Semantics(
                        key: const ValueKey('login.error.live'),
                        container: true,
                        liveRegion: true,
                        child: Text(
                          errorText,
                          key: const Key('login.error'),
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 14, color: p.danger),
                        ),
                      ),
                    ],
                    if (_fromLink != null) ...[
                      const SizedBox(height: 14),
                      // Тоже «живая область», как ошибка выше: поля заполнились сами (QR-код, ссылка) — озвучка
                      // скажет об этом и попросит проверить адрес сервера. Ключ — по той же причине, что у ошибки.
                      // Имя сервера — только пока адрес прежний, из ссылки: иначе вся фраза звучала бы заново на каждую
                      // букву правки (новое имя читает строка ниже).
                      ValueListenableBuilder(
                        valueListenable: _server,
                        builder: (context, value, child) => Semantics(
                          key: const ValueKey('login.fromLink.live'),
                          container: true,
                          liveRegion: true,
                          label: value.text == _fromLink ? _hostLine(s, value.text) : null,
                          child: child,
                        ),
                        child: Text(
                          s.setupFilled,
                          key: const Key('login.fromLink'),
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 13, height: 1.35, color: p.muted),
                        ),
                      ),
                      // Имя сервера — отдельно и крупнее: в длинном адресе из чужой ссылки его не разглядеть.
                      ValueListenableBuilder(
                        valueListenable: _server,
                        builder: (context, value, _) {
                          final line = _hostLine(s, value.text);
                          if (line == null) return const SizedBox.shrink();
                          return Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Semantics(
                              container: true,
                              child: Text(
                                line,
                                key: const Key('login.fromLink.host'),
                                textAlign: TextAlign.center,
                                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: p.text),
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                    const SizedBox(height: 20),
                    LoginActions(
                      busy: _busy,
                      onSubmit: _submit,
                      onScan: _scan,
                      onPaste: _paste,
                      onDemo: () => _signIn(server: Account.demoServer, number: '1003', password: ''),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

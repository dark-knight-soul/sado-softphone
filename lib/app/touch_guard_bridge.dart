import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/dialer/state/dialed_from_link_controller.dart';
import '../platform/phone_window_provider.dart';
import '../session/session_controller.dart';

/// Где касание сквозь чужое окно опасно: на экране входа (адрес мог прийти по чужой ссылке) и пока в поле набора
/// стоит номер из ссылки. Там чужое приложение могло бы закрыть SADO картинкой и подвести палец к «Войти» или
/// «Позвонить». В остальных местах такие касания принимаем: иначе на старом Android с «ночным фильтром» SADO
/// не слушался бы совсем.
final touchGuardProvider = Provider<void>((ref) {
  final guard = ref.watch(sessionProvider.select((account) => account == null)) || ref.watch(dialedFromLinkProvider);
  unawaited(ref.watch(phoneWindowProvider).guardTouches(guard));
});

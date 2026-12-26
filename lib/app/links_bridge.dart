import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/account/state/setup_request_controller.dart';
import '../features/dialer/state/dial_request_controller.dart';
import '../features/history/state/history_request_controller.dart';
import '../platform/phone_links_provider.dart';

/// Ссылки, которыми приложение открыли снаружи. Телефон сообщает о них событием, а эта связка раздаёт их
/// по назначению:
///
///  - `tel:` и `sip:` — номер в поле набора ([dialRequestProvider]); сам звонок не начинается;
///  - `sado://login?…` — ссылка настройки от администратора (обычно из QR-кода) на экран входа
///    ([setupRequestProvider]);
///  - нажатие на уведомление о пропущенном — показать историю ([historyRequestProvider]).
///
/// Лежит в сборке приложения, а не в одной из возможностей: одно — для звонков, другое — для входа, третье — для истории.
/// Достаточно один раз прочитать этот провайдер (это делает `bootstrap.dart`) — дальше он работает сам.
final incomingLinksProvider = Provider<void>((ref) {
  final links = ref.watch(phoneLinksProvider);
  void dial(String number) => ref.read(dialRequestProvider.notifier).request(number);
  void setup(String link) => ref.read(setupRequestProvider.notifier).request(link);

  ref.onDispose(links.onDialRequest.listen(dial));
  // Ссылка могла открыть приложение при холодном запуске, пока событие некуда было доставить.
  unawaited(
    links.takePendingDial().then((number) {
      if (number != null && ref.mounted) dial(number);
    }),
  );
  // Ссылка настройки — тем же путём: событием или из очереди при запуске.
  ref.onDispose(links.onSetupRequest.listen(setup));
  unawaited(
    links.takePendingSetup().then((link) {
      if (link != null && ref.mounted) setup(link);
    }),
  );
  // Просьба показать историю — тоже.
  void history() => ref.read(historyRequestProvider.notifier).request();
  ref.onDispose(links.onHistoryRequest.listen((_) => history()));
  unawaited(
    links.takePendingHistory().then((asked) {
      if (asked && ref.mounted) history();
    }),
  );
});

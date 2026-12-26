import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../session/session_controller.dart';

/// Стоит ли в поле набора номер из ссылки, который человек сам не менял: его мог подставить кто угодно.
class DialedFromLinkController extends Notifier<bool> {
  @override
  bool build() {
    // Сменили учётную запись — поле набора новое и пустое.
    ref.watch(sessionProvider.select((account) => account?.number));
    return false;
  }

  void set(bool fromLink) => state = fromLink;
}

final dialedFromLinkProvider = NotifierProvider<DialedFromLinkController, bool>(DialedFromLinkController.new);

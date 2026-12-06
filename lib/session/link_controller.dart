import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/utils/ref_listen.dart';
import '../sip/models/link_status.dart';
import 'engine_provider.dart';

/// Связь с АТС — для строки состояния на экране набора.
class LinkController extends Notifier<LinkStatus> {
  @override
  LinkStatus build() {
    final engine = ref.watch(engineProvider);
    if (engine == null) return LinkStatus.offline;
    ref.listenTo(engine.link, () => state = engine.link.value);
    return engine.link.value;
  }
}

final linkProvider = NotifierProvider<LinkController, LinkStatus>(LinkController.new);

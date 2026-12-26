import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../platform/phone_window_provider.dart';

/// Сколько раз телефон отбросил касание, потому что поверх SADO чужое окно (где это бывает — touch_guard_bridge.dart).
/// Каждое изменение — повод сказать об этом человеку.
class CoveredTouchController extends Notifier<int> {
  @override
  int build() {
    ref.onDispose(ref.watch(phoneWindowProvider).onCoveredTouch.listen((_) => state++));
    return 0;
  }
}

final coveredTouchProvider = NotifierProvider<CoveredTouchController, int>(CoveredTouchController.new);

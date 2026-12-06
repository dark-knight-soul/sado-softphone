import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/ref_listen.dart';
import '../../../session/engine_provider.dart';
import '../../../sip/models/audio_route.dart';

/// Куда сейчас можно вывести звук разговора: трубка, динамик, гарнитуры.
///
/// Список ведёт движок звонков и меняет его на ходу (гарнитуру подключили или выключили). Здесь он становится
/// обычным провайдером, чтобы экраны следили за ним так же, как за всем остальным, — через `ref.watch`.
class AudioRoutesController extends Notifier<List<AudioRoute>> {
  @override
  List<AudioRoute> build() {
    final routes = ref.watch(engineProvider)?.routes;
    // Движка нет (не вошли) — выбирать не из чего.
    if (routes == null) return const [];
    ref.listenTo(routes, () => state = routes.value);
    return routes.value;
  }
}

final audioRoutesProvider = NotifierProvider<AudioRoutesController, List<AudioRoute>>(AudioRoutesController.new);

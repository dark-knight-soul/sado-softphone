import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../session/engine_provider.dart';
import '../../../sip/call_engine.dart';
import 'pbx_features_controller.dart';

/// Сообщает движку звонков, разрешила ли АТС видео этому номеру ([CallEngine.videoAllowed]). Пока нет,
/// движок не предлагает видео и входящий с видео принимает как обычный звонок.
///
/// Работает с запуска и без окна приложения (его держит список фоновой работы в `app/bootstrap.dart`): входящий
/// может прийти, когда приложение разбудил push и ни один экран ещё не построен, — разрешение к этому времени
/// уже должно быть у движка.
///
/// Раньше это делал `callProvider` при своей сборке. Из-за этого звонки зависели от справочника (возможности
/// АТС приходят вместе с ним), а справочник через связь с АТС — снова от звонков: провайдеры замыкались в круг.
/// Здесь — отдельная связка, от которой не зависит никто.
///
/// Обе стороны — подпиской, а не `ref.watch`, и значение возможностей помним сами: движок меняется (вход, выход)
/// посреди сборки других провайдеров — справочника в том числе, — и спросить возможности в этот миг значило бы
/// снова читать справочник, который ещё строится.
final videoPermissionProvider = Provider<void>((ref) {
  CallEngine? engine;
  var allowed = false;
  void apply() => engine?.videoAllowed = allowed;

  ref.listen(pbxFeaturesProvider.select((f) => f.video), (_, next) {
    allowed = next;
    apply();
  }, fireImmediately: true);
  ref.listen(engineProvider, (_, next) {
    engine = next;
    apply();
  }, fireImmediately: true);
});

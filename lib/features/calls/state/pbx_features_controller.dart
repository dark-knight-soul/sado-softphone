import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/pbx_features.dart';
import '../../contacts/state/directory_controller.dart';

/// Возможности АТС текущей учётной записи. АТС сообщает о них вместе со справочником сотрудников
/// ([directoryProvider]); пока она ничего не сообщила — возможностей нет.
class PbxFeaturesController extends Notifier<PbxFeatures> {
  @override
  PbxFeatures build() => ref.watch(directoryProvider.select((d) => d?.features)) ?? PbxFeatures.none;

  /// Задать возможности напрямую (до следующего ответа АТС) — только для тестов.
  @visibleForTesting
  void set(PbxFeatures features) {
    if (features != state) state = features;
  }
}

/// Можно ли позвонить на номер с видео: видео разрешено и нам, и этому сотруднику. Так сообщила АТС
/// в справочнике; для номеров, которых там нет, видео не предлагаем — получился бы обычный разговор.
///
/// Закрывается сам, когда на номер больше никто не смотрит: номеров много (каждый набранный на клавиатуре
/// знак — новый), а держать ответ про каждый незачем.
final videoAllowedProvider = Provider.autoDispose.family<bool, String>((ref, number) {
  if (!ref.watch(pbxFeaturesProvider.select((f) => f.video))) return false;
  return ref.watch(directoryProvider.select((d) => d?.entries.any((e) => e.number == number && e.video) ?? false));
});

final pbxFeaturesProvider = NotifierProvider<PbxFeaturesController, PbxFeatures>(PbxFeaturesController.new);

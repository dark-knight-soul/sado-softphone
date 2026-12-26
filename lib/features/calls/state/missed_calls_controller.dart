import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/storage/prefs_provider.dart';
import '../../../platform/call_service.dart';
import '../../../session/account_phone.dart';
import '../../../session/session_controller.dart';
import 'call_controller.dart';

/// Кто звонил и не дозвонился с тех пор, как человек последний раз видел список недавних (новые — в конце).
///
/// Пока список не пуст, на вкладке истории стоит отметка, а в шторке остаётся уведомление о пропущенных. Одного
/// открытого окна мало: после разблокировки телефона оно часто открывается на клавиатуре, и о звонке человек
/// не узнал бы. Список хранится на телефоне: уведомление переживает перезапуск приложения, и счёт должен его пережить.
class MissedCallsController extends Notifier<List<String>> {
  /// Открыта ли вкладка истории. Само окно при этом может быть свёрнуто или стоять под блокировкой.
  bool _listOpen = false;

  static const _key = 'missed';

  /// Сколько последних пропущенных помним.
  static const _max = 100;

  @override
  List<String> build() {
    ref.onDispose(
      _phone.onMissedSeen.listen((_) {
        // Во время звонка историю закрывает его экран. Когда звонок закончится, телефон сообщит об окне ещё раз.
        if (_listOpen && ref.read(callProvider) == null) _seen();
      }),
    );
    // Вышли или вошли под другим номером: чужие пропущенные не показываем. Запуск приложения (до него никто
    // не вошёл) не в счёт: уведомление могло остаться с прошлого запуска, и человек его ещё не видел.
    ref.listen(sessionProvider, (previous, _) {
      if (previous != null) _seen();
    });
    if (ref.read(sessionProvider) == null) return const [];
    return ref.read(prefsProvider).getStringList(_key) ?? const [];
  }

  /// Служба самого телефона: уведомление о пропущенных одно, кто бы ни вошёл.
  CallService get _phone => ref.read(callServiceForProvider)(null);

  /// Пропущен звонок от [caller].
  void add(String caller) {
    // Больше [_max] не держим: телефон, которому звонят без конца, иначе всё дольше записывал бы растущий список.
    final kept = state.length < _max ? state : state.sublist(state.length - _max + 1);
    state = [...kept, caller];
    // Идёт выход: личное с телефона уже стирают, запись вернула бы его обратно (так же в HistoryController.add).
    if (ref.read(sessionProvider.notifier).signingOut) return;
    unawaited(ref.read(prefsProvider).setStringList(_key, state));
  }

  /// Человек открыл вкладку истории ([open] = true) или ушёл с неё.
  void listOpened(bool open) {
    _listOpen = open;
    if (open) _seen();
  }

  void _seen() {
    if (state.isNotEmpty) {
      state = const [];
      unawaited(eraseStored(ref.read(prefsProvider)));
    }
    unawaited(_phone.clearMissed());
  }

  /// Стирает список с телефона при выходе из учётной записи: это личные данные.
  /// Вызывается по списку из `accountDataErasersProvider` (собирается в `app/overrides.dart`).
  static Future<void> eraseStored(SharedPreferences prefs) async {
    await prefs.remove(_key);
  }
}

final missedCallsProvider = NotifierProvider<MissedCallsController, List<String>>(MissedCallsController.new);

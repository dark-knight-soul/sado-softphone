import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/demo/demo_data.dart';
import '../../../core/diagnostics/diagnostics_log.dart';
import '../../../core/models/history_entry.dart';
import '../../../core/storage/prefs_provider.dart';
import '../../../session/session_controller.dart';

/// История звонков. Хранится на телефоне (последние [_limit] записей).
/// У демонстрационной учётной записи — готовый образец, на телефон он не записывается.
class HistoryController extends Notifier<List<HistoryEntry>> {
  static const _key = 'history';
  static const _limit = 200;

  @override
  List<HistoryEntry> build() {
    final account = ref.watch(sessionProvider);
    if (account == null) return const [];
    if (account.isDemo) return demoHistory();
    final raw = ref.watch(prefsProvider).getString(_key);
    if (raw == null) return const [];
    try {
      return [for (final item in jsonDecode(raw) as List) HistoryEntry.fromJson(item as Map<String, dynamic>)];
    } catch (e, stack) {
      diagnosticsLog.error('HistoryController.build', e, stack: stack, text: 'сохранённая история не разобралась');
      // Испорченную запись не чиним — начинаем историю заново.
      return const [];
    }
  }

  void add(HistoryEntry entry) {
    final next = [entry, ...state];
    if (next.length > _limit) next.removeRange(_limit, next.length);
    state = next;
    // На телефон пишем только историю того, кто вошёл, и не в демонстрации (там образец).
    // Идёт выход: историю с телефона уже стирают (или вот-вот сотрут), а учётная запись ещё объявлена.
    // Запись в этот миг вернула бы на телефон всю прежнюю историю — её увидел бы следующий, кто войдёт.
    // В памяти строка остаётся: если выйти не удастся, человек её не потеряет.
    final account = ref.read(sessionProvider);
    if (account == null || account.isDemo || ref.read(sessionProvider.notifier).signingOut) return;
    unawaited(ref.read(prefsProvider).setString(_key, jsonEncode([for (final e in next) e.toJson()])));
  }

  /// Стирает историю с телефона при выходе из учётной записи: это личные данные.
  /// Вызывается по списку из `accountDataErasersProvider` (собирается в `app/overrides.dart`).
  static Future<void> eraseStored(SharedPreferences prefs) async {
    await prefs.remove(_key);
  }
}

final historyProvider = NotifierProvider<HistoryController, List<HistoryEntry>>(HistoryController.new);

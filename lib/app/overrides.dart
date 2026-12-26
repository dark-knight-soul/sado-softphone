import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/calls/state/live_calls_controller.dart';
import '../features/calls/state/missed_calls_controller.dart';
import '../features/contacts/state/directory_controller.dart';
import '../features/history/state/history_controller.dart';
import '../session/account_data.dart';
import '../session/call_in_progress_provider.dart';

/// Связки между слоями, которые задаёт сборка приложения: то, о чём нижний слой спрашивает, а ответить
/// может только верхний. Их получает каждый контейнер провайдеров приложения — и настоящий, и в тестах:
/// оба собирает `createAppContainer` в `bootstrap.dart`, там же подставляется хранилище настроек.
final appOverrides = [
  // Что стирается при выходе из учётной записи: история, непрочитанные пропущенные, справочник.
  accountDataErasersProvider.overrideWithValue(const [
    HistoryController.eraseStored,
    MissedCallsController.eraseStored,
    DirectoryController.eraseStored,
  ]),
  // «Идёт ли звонок» для управления сном (слой session): идёт, пока жив хотя бы один звонок.
  callInProgressProvider.overrideWith((ref) => ref.watch(liveCallsProvider.select((live) => !live.isEmpty))),
];

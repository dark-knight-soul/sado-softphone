import 'dart:async';
import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/diagnostics/diagnostics_log.dart';
import '../../../core/models/account.dart';
import '../../../core/storage/prefs_provider.dart';
import '../../../session/account_phone.dart';
import '../../../session/link_controller.dart';
import '../../../session/session_controller.dart';
import 'directory_client.dart';
import 'directory_client_provider.dart';
import 'directory_data.dart';

/// Справочник сотрудников текущей учётной записи; null — его нет (АТС его не отдаёт или ещё не спрашивали).
///
/// Сразу отдаёт последний ответ, сохранённый на телефоне, — список виден и без сети. У АТС спрашивает:
///
///  - каждый раз, когда приложение выходит на связь (после запуска, обрыва, сна в режиме «будить
///    по звонку»), но не чаще раза в десять минут ([refreshEvery]);
///  - когда человек открывает вкладку «Контакты» ([refresh] с `force`, его зовёт главный экран),
///    не чаще раза в минуту. Связи с АТС в этот момент может не быть: запрос уходит по сохранённому паролю.
///
/// По таймеру справочник не обновляется. После отказа во входе вопросов больше нет до следующего входа
/// или запуска приложения, после блокировки адреса — [blockedFor], а если сервер оказался не справочником —
/// [absentFor]. При выходе из учётной записи сохранённый ответ стирается, а ответ, который пришёл уже
/// во время выхода или после смены учётной записи, отбрасывается ([_stale]).
class DirectoryController extends Notifier<DirectoryData?> {
  static const _kCache = 'directory.cache';
  static const _kKnown = 'directory.known';
  static const _kAbsentAt = 'directory.absentAt';

  /// Стирает всё сохранённое о справочнике при выходе из учётной записи: там чужие личные данные.
  /// Вызывается по списку из `accountDataErasersProvider` (собирается в `app/overrides.dart`).
  static Future<void> eraseStored(SharedPreferences prefs) async {
    for (final key in const [_kCache, _kKnown, _kAbsentAt]) {
      await prefs.remove(key);
    }
  }

  static const refreshEvery = Duration(minutes: 10);

  /// Если сервер оказался не справочником, снова проверяем не раньше чем через сутки.
  static const absentFor = Duration(hours: 24);

  /// На сколько сервер блокирует адрес — столько не спрашиваем и мы.
  static const blockedFor = Duration(minutes: 15);

  DateTime? _lastAttempt;
  DateTime? _blockedUntil;
  bool _denied = false;

  /// Номер «поколения»: растёт при каждой сборке, то есть при каждой смене учётной записи (объект
  /// контроллера при этом остаётся прежним — так устроен Riverpod 3). Запрос помнит, в каком поколении
  /// его начали: ответ, пришедший в другом, — уже чужой.
  int _generation = 0;

  /// В каком поколении идёт запрос к АТС; null — запроса нет. Это не просто «занято»: запрос прежней
  /// учётной записи может висеть долго (сеть), и новой он мешать не должен — она спрашивает сама.
  int? _loadingFor;

  @override
  DirectoryData? build() {
    final account = ref.watch(sessionProvider);
    _generation++;
    _lastAttempt = null;
    _blockedUntil = null;
    _denied = false;
    if (account == null || directoryUrl(account) == null) return null;
    // Вышли на связь — номер и пароль верны, можно спрашивать справочник.
    ref.listen(linkProvider, (previous, next) {
      if (next.isOnline && !(previous?.isOnline ?? false)) unawaited(refresh());
    });
    if (ref.read(linkProvider).isOnline) unawaited(Future.microtask(refresh));
    return _cached(account);
  }

  String _owner(Account account) => '${directoryUrl(account)!.host}|${account.number}';

  DirectoryData? _cached(Account account) {
    final raw = ref.read(prefsProvider).getString(_kCache);
    if (raw == null) return null;
    try {
      final json = jsonDecode(raw);
      if (json is! Map || json['for'] != _owner(account)) return null;
      return parseDirectory(jsonEncode(json['data']), self: account.number);
    } catch (e, stack) {
      diagnosticsLog.error('DirectoryController.cached', e, stack: stack, text: 'сохранённый справочник не разобрался');
      return null;
    }
  }

  /// Спросить справочник у АТС. [force] — не ждать десяти минут с прошлой попытки (человек открыл контакты).
  Future<void> refresh({bool force = false}) async {
    final account = ref.read(sessionProvider);
    final generation = _generation;
    if (account == null || _loadingFor == generation || _denied) return;
    // Идёт выход: сохранённое уже стирается, новое спрашивать и записывать незачем.
    if (ref.read(sessionProvider.notifier).signingOut) return;
    final url = directoryUrl(account);
    if (url == null) return;
    final now = clock.now();
    final blocked = _blockedUntil;
    if (blocked != null && now.isBefore(blocked)) return;
    final last = _lastAttempt;
    final gap = force ? const Duration(minutes: 1) : refreshEvery;
    if (last != null && now.difference(last) < gap) return;
    _lastAttempt = now;
    _loadingFor = generation;
    try {
      await _load(account, url, generation);
    } finally {
      // Отметку снимает только тот запрос, который её поставил: запрос прежней учётной записи,
      // закончившись позже, не должен «освободить» место, занятое запросом новой.
      if (_loadingFor == generation) _loadingFor = null;
    }
  }

  /// Ответ уже некому отдавать: пока его ждали, человек вышел, выходит прямо сейчас или вошёл под другой
  /// учётной записью (в том числе снова под той же). Такой ответ нельзя ни показать, ни записать на телефон,
  /// ни учесть как отказ или блокировку — всё это относится к прежнему входу.
  bool _stale(Account account, int generation) =>
      !ref.mounted ||
      generation != _generation ||
      ref.read(sessionProvider) != account ||
      ref.read(sessionProvider.notifier).signingOut;

  Future<void> _load(Account account, Uri url, int generation) async {
    final prefs = ref.read(prefsProvider);
    final client = ref.read(directoryClientProvider);
    if (prefs.getString(_kKnown) != url.host) {
      final absentAt = prefs.getInt(_kAbsentAt);
      if (absentAt != null && clock.now().millisecondsSinceEpoch - absentAt < absentFor.inMilliseconds) return;
      final isDirectory = await client.probe(url);
      if (_stale(account, generation)) return;
      if (isDirectory == null) return; // сеть — попробуем в следующий раз
      if (!isDirectory) {
        await prefs.setInt(_kAbsentAt, clock.now().millisecondsSinceEpoch);
        return;
      }
      await prefs.setString(_kKnown, url.host);
      if (_stale(account, generation)) return;
      await prefs.remove(_kAbsentAt);
    }
    final password = await ref.read(passwordStoreForProvider)(account).read();
    if (password == null || _stale(account, generation)) return;
    final reply = await client.fetch(url, number: account.number, password: password, etag: state?.etag);
    // Пока ждали ответа, человек мог выйти или войти под другим номером — чужой список не показываем.
    if (_stale(account, generation)) return;
    switch (reply) {
      case DirectoryLoaded(:final body, :final etag):
        final data = parseDirectory(body, self: account.number, etag: etag);
        if (data == null) return;
        state = data;
        await prefs.setString(_kCache, jsonEncode({'for': _owner(account), 'data': data.toJson()}));
      case DirectoryNotModified():
        break;
      case DirectoryDenied():
        // Пароль от телефонии подошёл, а здесь — нет: спрашивать снова бессмысленно и опасно (блокировка).
        _denied = true;
      case DirectoryBlocked():
        _blockedUntil = clock.now().add(blockedFor);
      case DirectoryAbsent():
        // Сервер больше не отвечает как справочник — в следующий раз начнём с пробы.
        await prefs.remove(_kKnown);
      case DirectoryUnreachable():
        break;
    }
  }
}

final directoryProvider = NotifierProvider<DirectoryController, DirectoryData?>(DirectoryController.new);

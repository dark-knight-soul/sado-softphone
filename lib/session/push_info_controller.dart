import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/diagnostics/diagnostics_log.dart';
import '../core/models/push_info.dart';
import '../core/settings/settings_controller.dart';
import '../platform/phone_push.dart';
import 'account_phone.dart';
import 'session_controller.dart';

/// Есть ли у этого телефона (и у учётной записи: в демонстрации — нет) push, то есть показывать ли настройку «будить
/// по звонку». Узнаём, не обращаясь к Google.
final pushAvailableProvider = FutureProvider<bool>(
  (ref) => ref.watch(sessionProvider.select(ref.watch(phonePushForProvider))).pushAvailable(),
);

/// Как АТС может разбудить этот телефон push-уведомлением; null — режим «будить по звонку» не выбран, push здесь нет
/// (сборка без сервисов Google, телефон без них, не Android) или его нет у учётной записи (демонстрация —
/// см. account_phone.dart). Спрашивается у телефона при запуске, когда режим включили и когда адрес сменился.
/// Пока режим не выбран, не спрашиваем: телефон при этом регистрируется у Google.
class PushInfoController extends Notifier<PushInfo?> {
  /// Через сколько спрашивать снова, если режим выбран, а телефон сведений не дал (например, сервисы Google
  /// ещё не проснулись после включения телефона). После последней попытки ждём до следующего запуска.
  static const retryAfter = [Duration(seconds: 15), Duration(minutes: 1), Duration(minutes: 5)];

  Timer? _retry;
  int _attempt = 0;
  late PhonePush _phone;

  /// Номер «поколения»: растёт при каждой сборке, то есть когда вошли в демонстрацию или вышли из неё (объект
  /// контроллера при этом остаётся прежним — так устроен Riverpod 3). Вопрос к телефону помнит, в каком
  /// поколении его задали: ответ, пришедший в другом, — уже чужой. Его нельзя ни записать, ни заводить
  /// по нему повтор: у новой сборки свой вопрос и свой таймер, а второй таймер спрашивал бы телефон дважды.
  int _generation = 0;

  @override
  PushInfo? build() {
    _generation++;
    // Push того, кто вошёл: пересобираемся, только когда вошли в демонстрацию или вышли из неё.
    final phone = _phone = ref.watch(sessionProvider.select(ref.watch(phonePushForProvider)));
    ref.onDispose(phone.onPushTokenChanged.listen((_) => unawaited(refresh())));
    ref.onDispose(() => _retry?.cancel());
    // Режим включили — сведения нужны сейчас, даже если прошлые попытки кончились. Выключили — адрес отзываем:
    // нынешний вопрос, если он ещё идёт, уже ничей.
    ref.listen(settingsProvider.select((s) => s.wakeByPush), (_, on) {
      if (on) {
        if (state == null) unawaited(refresh());
        return;
      }
      _generation++;
      _retry?.cancel();
      state = null;
      unawaited(phone.pushStop());
    });
    unawaited(refresh());
    return null;
  }

  Future<void> refresh() async {
    _retry?.cancel();
    _attempt = 0;
    if (!ref.read(settingsProvider).wakeByPush) return;
    await _ask();
  }

  Future<void> _ask() async {
    final generation = _generation;
    PushInfo? info;
    try {
      info = await _phone.pushInfo().timeout(const Duration(seconds: 6));
    } catch (e, stack) {
      // Телефон не ответил — считаем, что push нет.
      diagnosticsLog.error('PushInfoController.ask', e, stack: stack, text: 'телефон не дал сведений о push');
      info = null;
    }
    // Пока ждали ответа, контроллер закрыли или пересобрали (вход в демонстрацию, выход из неё): ответ прежний.
    if (!ref.mounted || generation != _generation) return;
    if (info != state) state = info;
    if (info == null && _attempt < retryAfter.length) {
      // Таймер повтора один: если вопросы пересеклись (refresh() посреди вопроса), прежний таймер снимаем.
      _retry?.cancel();
      _retry = Timer(retryAfter[_attempt++], () => unawaited(_ask()));
    }
  }
}

final pushInfoProvider = NotifierProvider<PushInfoController, PushInfo?>(PushInfoController.new);

/// Сведения о push, с которыми режим «будить по звонку» действует прямо сейчас: он выбран в настройках,
/// звонки в фоне разрешены, человек вошёл и push у него есть ([pushInfoProvider]; у демонстрации — нет).
/// Значение — то, что нужно сообщить АТС; null — режим не действует.
final activePushInfoProvider = Provider<PushInfo?>((ref) {
  final chosen = ref.watch(settingsProvider.select((s) => s.wakeByPush));
  final signedIn = ref.watch(sessionProvider.select((account) => account != null));
  if (!chosen || !signedIn) return null;
  return ref.watch(pushInfoProvider);
});

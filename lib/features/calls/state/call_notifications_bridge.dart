import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/l10n/current_strings.dart';
import '../../../core/settings/settings_controller.dart';
import '../../../core/utils/ref_listen.dart';
import '../../../platform/call_service.dart';
import '../../../platform/phone_push_provider.dart';
import '../../../session/account_phone.dart';
import '../../../session/link_controller.dart';
import '../../../session/push_sleep_controller.dart';
import '../../../session/session_controller.dart';
import '../../../sip/models/audio_route.dart';
import '../../../sip/models/call_info.dart';
import '../../../sip/models/link_status.dart';
import '../../contacts/state/contact_names.dart';
import 'call_controller.dart';
import 'caller_title.dart';
import 'ring_silenced_controller.dart';

/// Следит за звонком, связью и настройками и говорит телефону, что показывать в шторке
/// и как себя вести ([CallService]):
///
///  - звонка нет, человек вошёл и разрешил работу в фоне → режим ожидания «на связи»;
///  - входящий → звонок на весь экран с мелодией;
///  - вызов или разговор → уведомление с «Завершить», экран гаснет у уха.
///
/// Обратно — нажатия «Ответить» и «Завершить» в уведомлении — передаёт тем же командам, что и кнопки на экране.
///
/// Работает и без окна приложения: его запускает `app/bootstrap.dart`, а не экраны.
class _CallNotificationsBridge {
  _CallNotificationsBridge(this._ref, this._keeper);

  final Ref _ref;
  final CallService _keeper;

  // Что уже передано телефону — чтобы не дёргать его без изменений.
  String? _shown;
  bool _proximity = false;
  bool _overLock = false;

  /// Сколько ждать, прежде чем убрать службу, которую поднял ненужный push.
  static const _strayServiceDelay = Duration(seconds: 2);
  Timer? _strayService;

  /// Пришёл push «проснись». Службу при этом поднимает сам телефон, не спрашивая нас (SadoEngine.pushWake). Если
  /// она не нужна — человек уже вышел из учётной записи или выключил «Звонки в фоне», — уведомление «SADO» осталось
  /// бы висеть: для нас служба и так убрана, и второй раз [sync] её не убирает.
  ///
  /// Убираем не сразу: Android закрывает приложение с ошибкой, если остановить службу раньше, чем она успела
  /// показать уведомление. Да и спящее приложение за это время проснётся и само решит, что показывать.
  void pushWoke() {
    _strayService?.cancel();
    _strayService = Timer(_strayServiceDelay, () {
      if (_shown == 'none') unawaited(_keeper.hide());
    });
  }

  void dispose() => _strayService?.cancel();

  void sync() {
    final call = _ref.read(callProvider);
    final account = _ref.read(sessionProvider);
    final settings = _ref.read(settingsProvider);
    final s = currentStrings(_ref);

    final String next;
    if (call != null) {
      final title = callerTitle(_ref.read(contactNamesProvider), s, call);
      if (call.phase == CallPhase.incoming) {
        final silent = _ref.read(ringSilencedProvider);
        final text = call.video ? s.videoCall : s.incomingCall;
        // В «уже показано» — все надписи: сменили язык во время звонка — уведомление переписывается на новом.
        next = 'ring|$title|$text|${s.accept}|${s.decline}|$silent';
        if (next != _shown) {
          unawaited(
            _keeper.ring(title: title, text: text, acceptLabel: s.accept, declineLabel: s.decline, silent: silent),
          );
        }
      } else {
        final text = call.phase == CallPhase.outgoing ? s.calling : (call.held ? s.onHold : s.inCall);
        next = 'show|$title|$text';
        if (next != _shown) unawaited(_keeper.show(title: title, text: text, hangUpLabel: s.hangUp));
      }
    } else if (account != null && !account.isDemo && settings.backgroundLink && !_ref.read(pushSleepProvider)) {
      final link = _ref.read(linkProvider);
      final text = switch (link.state) {
        LinkState.online when settings.dnd => s.dndStatus(account.number),
        LinkState.online => s.online(account.number),
        LinkState.connecting => s.linkConnecting(account.number),
        LinkState.failed when link.error == LinkError.auth => s.linkAuth(account.number),
        LinkState.failed || LinkState.offline => s.linkOffline(account.number),
      };
      next = 'standby|$text';
      if (next != _shown) unawaited(_keeper.standby(title: 'SADO', text: text));
    } else {
      next = 'none';
      // Сюда же попадаем, когда приложение «уснуло» в режиме «будить по звонку»: служба не нужна до push.
      // Прячем и при самом первом проходе: службу могла поднять перезагрузка телефона, хотя человек
      // вышел из учётной записи или выключил «Звонки в фоне».
      if (_shown != next) unawaited(_keeper.hide());
    }
    _shown = next;

    // Экран гасим у уха только в разговоре через трубку (не динамик и не гарнитура): при входящем на него нужно смотреть.
    final proximity = call != null && call.phase != CallPhase.incoming && call.route == AudioKind.earpiece;
    if (proximity != _proximity) {
      _proximity = proximity;
      unawaited(_keeper.setProximity(proximity));
    }
    // Поверх экрана блокировки окно показываем только пока есть звонок.
    final overLock = call != null;
    if (overLock != _overLock) {
      _overLock = overLock;
      unawaited(_keeper.setOverLockScreen(overLock));
    }
  }
}

/// Достаточно один раз прочитать этот провайдер — дальше он работает сам.
final callNotificationsProvider = Provider<void>((ref) {
  // Служба звонка того, кто вошёл (в демонстрации — без уведомлений о пропущенных, см. account_phone.dart).
  final keeper = ref.watch(sessionProvider.select(ref.watch(callServiceForProvider)));
  final notifications = _CallNotificationsBridge(ref, keeper);
  ref.onDispose(notifications.dispose);
  // Подписки на кнопки уведомления снимаются вместе с провайдером: телефон не должен звать закрытый объект.
  ref.onDispose(keeper.onHangUp.listen((_) => ref.read(callProvider.notifier).hangUp()));
  ref.onDispose(keeper.onAccept.listen((_) => ref.read(callProvider.notifier).accept()));
  ref.onDispose(ref.watch(phonePushProvider).onPushWake.listen((_) => notifications.pushWoke()));

  ref.listen(callProvider, (_, _) => notifications.sync());
  ref.listen(linkProvider, (_, _) => notifications.sync());
  ref.listen(sessionProvider, (_, _) => notifications.sync());
  ref.listen(settingsProvider, (_, _) => notifications.sync());
  ref.listen(ringSilencedProvider, (_, _) => notifications.sync());
  ref.listen(pushSleepProvider, (_, _) => notifications.sync());
  // Язык в настройках не выбран, а в телефоне его сменили — надписи в шторке тоже переходят на новый язык.
  ref.listenLocales(notifications.sync);
  notifications.sync();
});

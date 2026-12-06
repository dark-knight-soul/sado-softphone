import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:sip_ua/sip_ua.dart' as sip;

import '../../core/diagnostics/diagnostics_log.dart';
import '../../core/models/contact.dart';
import 'pidf.dart';

/// Статусы номеров («свободен», «говорит», «не в сети»): подписки на АТС и разбор её уведомлений.
///
/// Сама с АТС не разговаривает: подписку отправляет [send], а готова ли связь — отвечает [ready].
class SipPresence {
  SipPresence({required this.statuses, required this.ready, required this.send});

  /// Куда складывать статусы (то же поле, что [CallEngine.presence]).
  final ValueNotifier<Map<String, Presence>> statuses;

  /// Есть ли регистрация на АТС — без неё подписки не отправляем.
  final bool Function() ready;

  /// Отправляет подписку на статус номера.
  final void Function(String number) send;

  /// Больше стольких подписок не держим: каждая — это отдельный обмен с АТС раз в четверть часа
  /// и уведомление при каждом звонке коллеги.
  static const limit = 60;

  /// Подписки отправляем по одной с такой паузой: пачку запросов разом сервер перед АТС (например, Kamailio
  /// с защитой от наплыва запросов) может принять за атаку и заблокировать адрес — вместе со звонками.
  @visibleForTesting
  static const subscribeGap = Duration(milliseconds: 500);

  /// Номера, за статусами которых просили следить, и те из них, на которые подписка уже отправлена.
  Set<String> _watched = const {};
  final Set<String> _subscribed = {};
  Timer? _timer;

  /// Последний известный статус каждого номера, о котором АТС присылает уведомления, — в том числе того, за которым
  /// следить уже перестали: отписаться от одного номера нельзя (см. [subscribeMissing]), подписка на него живёт,
  /// и уведомления о нём приходят. Когда номер вернут в список, его статус известен сразу — новой подписки
  /// (и нового уведомления) на него не будет. В [statuses] из этого попадают только номера из списка.
  final Map<String, Presence> _known = {};

  /// Подписки на номер, от которых уже приходили уведомления после последнего подключения (метка подписки —
  /// Call-ID её диалога; номер → метки).
  ///
  /// Зачем: при обрыве связи прежние подписки библиотека не завершает (ua.dart, onTransportDisconnect() трогает
  /// только запросы, ждущие ответа). Каждая продолжает жить: её таймер продления (subscriber.dart,
  /// _scheduleSubscribe(): через половину срока) шлёт SUBSCRIBE уже по новому соединению, и если АТС подписку ещё
  /// помнит, она продлевается. Завершить прежнюю подписку отсюда нельзя: SIPUAHelper.subscribe() объект подписки
  /// не возвращает, а экземпляр UA, где они хранятся, закрыт (sip_ua_helper.dart: `_ua`); завершает их только
  /// остановка библиотеки (ua.dart, stop(): terminate() каждой). Мы же после переподключения подписываемся
  /// заново — значит, после каждого обрыва на АТС может прибавляться по подписке на номер (и по уведомлению на
  /// каждую смену статуса), пока АТС сама их не закроет (не дошло уведомление, продление получило 481) или
  /// приложение не переподключится целиком. Проверить на АТС: после 2–3 обрывов связи посмотреть число подписок
  /// от телефона (Asterisk: `pjsip show subscriptions inbound`). Убрать рост можно только правкой sip_ua (вернуть
  /// подписку из subscribe() или закрывать подписки при обрыве).
  ///
  /// Прежняя подписка может позже закрыться уведомлением «terminated». Такое уведомление не должно ни стереть
  /// статус, который ведёт новая, ни заставить подписаться в третий раз. Повторные уведомления «active» от двух
  /// подписок сразу безвредны: одинаковый статус слушателей не будит.
  final Map<String, Set<String?>> _dialogs = {};

  /// Следить за этими номерами (список заменяет прежний).
  void watch(Set<String> numbers) {
    _watched = numbers.where(isExtensionLike).take(limit).toSet();
    final shown = {
      for (final e in _known.entries)
        if (_watched.contains(e.key)) e.key: e.value,
    };
    if (!mapEquals(shown, statuses.value)) statuses.value = shown;
    subscribeMissing();
  }

  /// Отправляет подписки на номера, за которыми следим, но ещё не подписаны. Нужна регистрация на АТС.
  ///
  /// Отписаться от одного номера sip_ua не даёт (подписки снимаются все разом при остановке библиотеки), поэтому
  /// уведомления о номерах, за которыми следить перестали, не показываем, но запоминаем ([_known]). Номер, на который
  /// АТС подписку не приняла (у неё нет его статуса), до переподключения больше не спрашиваем.
  void subscribeMissing() {
    // Очередь уже идёт — она сама дойдёт до новых номеров.
    if (_timer == null) _subscribeNext();
  }

  /// Отправляет одну подписку и назначает следующую через [subscribeGap].
  void _subscribeNext() {
    _timer = null;
    if (!ready()) return;
    String? number;
    for (final candidate in _watched) {
      if (!_subscribed.contains(candidate)) {
        number = candidate;
        break;
      }
    }
    if (number == null) return;
    // Отмечаем сразу и не снимаем отметку при сбое: иначе очередь спрашивала бы этот номер без конца.
    _subscribed.add(number);
    try {
      send(number);
    } catch (e, stack) {
      diagnosticsLog.error('SipPresence.subscribeNext', e, stack: stack, text: 'подписка на статус не отправлена');
      // Подписку отправить не удалось — попробуем после следующего подключения.
    }
    _timer = Timer(subscribeGap, _subscribeNext);
  }

  /// Уведомление АТС (NOTIFY). Чужие уведомления (не о статусах) пропускает.
  void onNotify(sip.Notify ntf) {
    final request = ntf.request;
    if (request == null) return;
    final event = '${request.getHeader('Event') ?? ''}'.toLowerCase();
    if (!event.startsWith('presence')) return;
    final number = request.from?.uri?.user;
    if (number == null) return;
    final dialog = request.call_id;
    final state = '${request.getHeader('Subscription-State') ?? ''}'.toLowerCase();
    if (state.startsWith('terminated')) {
      final live = _dialogs[number];
      // Закрылась подписка, от которой после подключения ничего не слышали: прежняя, оставшаяся от оборванного
      // соединения (см. [_dialogs]), или новая, которую АТС не приняла. Статус она не вела — ничего не трогаем.
      if (live == null || !live.remove(dialog)) return;
      // Номер ведёт ещё другая подписка — статус по-прежнему известен.
      if (live.isNotEmpty) return;
      // АТС закрыла подписку: статус больше не известен; при следующей регистрации подпишемся снова.
      _dialogs.remove(number);
      _subscribed.remove(number);
      _known.remove(number);
      _set(number, null);
      return;
    }
    (_dialogs[number] ??= {}).add(dialog);
    final status = presenceFromPidf(request.body);
    if (status == null) {
      _known.remove(number);
    } else {
      _known[number] = status;
    }
    if (_watched.contains(number)) _set(number, status);
  }

  void _set(String number, Presence? status) {
    if (statuses.value[number] == status) return;
    final next = {...statuses.value};
    if (status == null) {
      next.remove(number);
    } else {
      next[number] = status;
    }
    statuses.value = next;
  }

  /// Останавливает очередь подписок (подключение остановлено).
  void stopQueue() {
    _timer?.cancel();
    _timer = null;
  }

  /// Связь с АТС пропала: подписки с ней пропадают, статусы больше не известны.
  /// После новой регистрации подписки оформляются заново ([subscribeMissing]).
  void forget() {
    stopQueue();
    _subscribed.clear();
    _known.clear();
    _dialogs.clear();
    if (statuses.value.isNotEmpty) statuses.value = const {};
  }
}

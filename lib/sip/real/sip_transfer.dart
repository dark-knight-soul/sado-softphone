import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:sip_ua/sip_ua.dart' as sip;
// События хода перевода (ответы АТС на REFER) и их «шину» EventManager пакет наружу не отдаёт, а без них не узнать,
// соединила ли АТС собеседников. Версия sip_ua закреплена в pubspec.lock; при её обновлении эти импорты проверить.
// ignore: implementation_imports
import 'package:sip_ua/src/event_manager/event_manager.dart' show EventManager;
// ignore: implementation_imports
import 'package:sip_ua/src/event_manager/refer_events.dart' as refer;

import '../../core/diagnostics/diagnostics_log.dart';
import '../call_engine.dart';
import '../dial_target.dart';
import '../models/audio_route.dart';
import '../models/call_failure.dart';
import '../models/call_info.dart';
import 'replaces.dart';

/// Переводы, которые делает АТС по нашей просьбе (REFER): перевод без консультации, «Соединить» двух
/// собеседников и объединение обоих разговоров в конференцию.
///
/// Сами звонки ведёт движок: здесь только просьбы к АТС и ожидание её ответа. Что сейчас за звонки, спрашиваем
/// через [current] и [held]; убрать переведённые звонки ([drop]), вернуть удержанный ([resume]) и позвонить
/// в комнату конференции ([dial]) просим движок.
class SipTransfer {
  SipTransfer({
    required this.call,
    required this.other,
    required this.current,
    required this.held,
    required this.drop,
    required this.resume,
    required this.dial,
    required this.connected,
    required this.failed,
    required this.done,
  });

  /// Текущий и второй звонок, какими их видит приложение ([CallEngine.call], [CallEngine.other]).
  final ValueNotifier<CallInfo?> call;
  final ValueNotifier<CallInfo?> other;

  /// Текущий и второй звонок в библиотеке звонков.
  final sip.Call? Function() current;
  final sip.Call? Function() held;

  /// Убрать звонки с экрана и положить на них трубку: АТС их перевела, собеседники уже не с нами.
  final void Function(List<sip.Call> legs) drop;

  /// Снять звонок с удержания.
  final void Function(sip.Call sipCall) resume;

  /// Позвонить в комнату конференции. [route] — куда шёл звук объединённых разговоров: там же он останется.
  final void Function(String number, {String? name, required AudioKind route}) dial;

  /// Сокет до сервера на связи (SipConnection.transportUp): без него REFER не уйдёт. Проверяем перед каждым REFER
  /// ([_refer]): связь может пропасть и посреди перевода — между двумя шагами объединения ([conference]).
  final bool Function() connected;

  /// Сообщить человеку, почему перевод не удался: [CallFailure.transfer] или [CallFailure.offline].
  final void Function(CallFailure reason) failed;

  /// Перевод закончился — любым итогом (кроме сброса [reset] и закрытия [close]); [busy] уже снят.
  final void Function() done;

  /// Сколько ждать от АТС итога перевода. Не дождались — считаем, что не вышло, звонки не трогаем.
  static const _timeout = Duration(seconds: 15);

  /// Идёт перевод: АТС ещё не дала итог. В это время второй перевод не начинаем, а удержание не трогаем —
  /// снятие звонка с удержания посреди перевода ему помешало бы.
  bool get busy => _busy;
  bool _busy = false;

  /// Идёт объединение в конференцию ([conference]). В это время движок отвечает входящим «занято», а звук
  /// ушедшего звонка не отпускает: следом будет вызов в комнату (SipEngine._onNewCall, SipEngine._clearCall).
  bool get conferencing => _busy && _conferencing;
  bool _conferencing = false;

  /// Человек сам нажал «Завершить» посреди нынешнего перевода ([hungUp]). В объединении это значит «в комнату
  /// не идём»; а если звонков из-за этого не осталось — сбоя перевода нет.
  bool _left = false;

  /// Номер нынешнего перевода. Меняется с каждым новым переводом и при [reset] — так запоздавший итог
  /// прежнего перевода узнаёт, что он уже никому не нужен.
  int _round = 0;

  /// Ожидания ответов АТС: чтобы отменить их при закрытии движка и прервать, когда звонок, по которому ушла
  /// просьба, закончился ([callGone]).
  final Set<_ReferWait> _waits = {};

  /// Движок закрыт: запоздавшие ответы АТС больше ничего не меняют.
  bool _closed = false;

  /// Что сказать человеку, если нынешний перевод не удался ([_run]): обычно [CallFailure.transfer], а если
  /// очередной REFER не ушёл из-за обрыва связи ([_refer]) — [CallFailure.offline].
  CallFailure _failure = CallFailure.transfer;

  /// Ведёт один перевод от начала до конца: держит отметку «занято», пока [steps] не дадут итог (true — сбоя нет:
  /// АТС перевела или звонков уже нет; false — говорим человеку [_failure]), а потом возвращает всё к обычному
  /// порядку. [steps] спрашивают у `stale`,
  /// нужен ли ещё их итог: пока ждали АТС, движок могли закрыть, а звонки — убрать ([reset]). [conference] — это
  /// объединение в конференцию ([conferencing]).
  ///
  /// Кто снимает удержанный звонок с удержания, если текущий закончился посреди перевода:
  ///
  ///   SipEngine._clearCall: удержанный занимает место текущего, но пока [busy] — с удержания его НЕ снимает
  ///   (АТС как раз переводит этот звонок, снятие помешало бы);
  ///   здесь, когда пришёл итог (любой, в том числе конец звонка, по которому ждали итог, — [callGone]):
  ///     если удержанный с начала перевода (`parked`) теперь текущий и всё ещё на удержании — снимаем ([resume]);
  ///     после удачного «Соединить» или объединения его уже убрали ([drop]) — снимать нечего.
  ///
  /// Поэтому, пока [busy], движок не трогает удержание и через свои кнопки («Удержать», «Поменять»,
  /// «Сначала поговорить», ответ на второй звонок).
  void _run(Future<bool> Function(bool Function() stale) steps, {bool conference = false}) {
    final round = ++_round;
    // Кто был на удержании, когда перевод начался.
    final parked = held();
    bool stale() => _closed || round != _round;
    _busy = true;
    _conferencing = conference;
    _left = false;
    _failure = CallFailure.transfer;
    unawaited(
      // Сбой посреди шагов — тоже «не вышло»: иначе отметка «занято» осталась бы навсегда.
      steps(stale)
          .catchError((Object e, StackTrace stack) {
            diagnosticsLog.error('SipTransfer.run', e, stack: stack, text: 'шаги перевода прервались');
            return false;
          })
          .then((ok) {
            if (stale()) return;
            _busy = false;
            _conferencing = false;
            final now = current();
            if (now != null && identical(now, parked) && held() == null && (call.value?.held ?? false)) resume(now);
            if (!ok) failed(_failure);
            done();
          }),
    );
  }

  /// Перевод без консультации: АТС сама соединит собеседника с новым номером, после чего мы кладём трубку.
  /// Отказала в самом переводе (4xx на REFER) — разговор продолжается, а человек узнаёт о сбое. 202 — АТС взялась;
  /// если после этого она сама закрыла наш звонок, перевод состоялся ([callGone]).
  void blind(String target) {
    final to = dialTarget(target);
    final leg = current();
    if (to.isEmpty || _closed || _busy || leg == null || call.value?.phase != CallPhase.active) return;
    if (_offline()) return;
    _run((stale) async {
      final ok = await _refer(leg, to);
      if (ok && !stale()) drop([leg]);
      // Собеседник мог положить трубку раньше, чем АТС приняла просьбу: звонка уже нет, и сообщать
      // «перевод не удался» незачем.
      return ok || leg.session.isEnded();
    });
  }

  /// Оба звонка соединены и ни один перевод не идёт — можно соединять или объединять.
  /// Вызов «Сначала поговорить», на который ещё не ответили (since == null), соединять нельзя.
  bool get _ready {
    final c = call.value;
    final h = other.value;
    if (_closed || _busy || current() == null || held() == null || c == null || h == null) return false;
    return c.phase == CallPhase.active && c.since != null && h.phase == CallPhase.active;
  }

  /// Сокет переподключается — REFER не уйдёт, а ждать итога было бы нечего: сразу говорим «нет связи»
  /// (как при наборе и «Сначала поговорить»). true — переводить не начинаем.
  bool _offline() {
    if (connected()) return false;
    failed(CallFailure.offline);
    return true;
  }

  /// «Соединить»: перевод с консультацией (RFC 5589). REFER уходит по удержанному звонку, а в Refer-To — адрес
  /// текущего собеседника с заголовком Replaces, указывающим на наш разговор с ним. АТС соединяет удержанного
  /// с текущим вместо нас. Заголовок Replaces собирает сама sip_ua (refer_subscriber.dart, sendRefer).
  void connectCalls() {
    if (!_ready || _offline()) return;
    final current = this.current()!;
    final held = this.held()!;
    final replaces = ReplacesOf.from(current.session);
    final to = current.session.remote_identity?.uri?.toString();
    if (replaces == null || to == null) {
      failed(CallFailure.transfer);
      return;
    }
    _run((stale) async {
      final ok = await _refer(held, to, replaces: replaces);
      // АТС соединила собеседников (NOTIFY 200 или 202 и её BYE — в любом порядке, см. [callGone]): убираем
      // оба звонка (сначала удержанный, потом текущий — так текущий не «оживит» удержанный при завершении).
      // История пишется как обычно. Отказала — звонки остаются как были: человек продолжает говорить
      // с текущим, первый — на удержании.
      if (ok && !stale()) drop([held, current]);
      // Человек сам положил оба звонка ([hungUp]) — звонков нет по его воле, это не сбой.
      return ok || (_left && held.session.isEnded());
    });
  }

  /// Объединение в конференцию: обоих собеседников АТС переводит в комнату [room], потом входим туда сами.
  ///
  /// Пока оно идёт ([conferencing]), входящие получают «занято»: после первого перевода место второго звонка
  /// свободно, после второго — и текущего, и входящий занял бы его раньше, чем мы позвоним в комнату. Тогда
  /// собеседники остались бы в комнате без нас. Отклонять входящие на время любого перевода незачем: после
  /// остальных переводов нам звонить некуда.
  ///
  /// «Завершить» посреди объединения ([hungUp]) отменяет вход в комнату: второго собеседника туда не переводим
  /// и сами не звоним. Сбоем это не считается — так решил человек.
  void conference(String room, {String? name}) {
    final to = dialTarget(room);
    if (to.isEmpty || !_ready || _offline()) return;
    final current = this.current()!;
    final held = this.held()!;
    // Пока идёт объединение, «Соединить» и повторное «Объединить» недоступны.
    _run(conference: true, (stale) async {
      // Первым в комнату уходит удержанный собеседник: текущий разговор при этом не прерывается,
      // и если АТС откажет, ничего не изменится. Если же человек сам положил оба звонка — сбоя нет.
      // 202 — АТС взялась; если потом она сама закрыла удержанный звонок (бывает раньше NOTIFY 200), он в комнате.
      if (!await _refer(held, to) || stale()) return _left && held.session.isEnded();
      // Куда идёт звук, запоминаем до того, как уберём последний звонок: в комнате он пойдёт туда же.
      var route = call.value?.route ?? AudioKind.earpiece;
      drop([held]);
      // Человек сам нажал «Завершить» ([hungUp]): второго не переводим, в комнату не идём.
      if (_left) return true;
      // Текущий собеседник мог за это время положить трубку — тогда переводить некого, но первый уже
      // ждёт в комнате, и мы всё равно идём к нему.
      if (identical(this.current(), current) && !current.session.isEnded()) {
        // Редкий случай: первого АТС перевела, второго — нет (отказала или связь пропала, тогда REFER и не уходит,
        // см. [_refer]). Разговор со вторым продолжается; первый ждёт в комнате, сообщаем о сбое.
        final moved = await _refer(current, to);
        if (stale()) return false;
        // Трубку на этом звонке человек уже положил сам — итог перевода не важен, убирать звонок незачем.
        if (_left) return true;
        // Звонка со вторым уже нет ([callGone]): или АТС после 202 сама закрыла его (moved), или он положил трубку
        // до 202. В обоих случаях первый уже ждёт в комнате, и мы идём к нему.
        final gone = !identical(this.current(), current);
        if (!moved && !gone) return false;
        route = call.value?.route ?? route;
        if (!gone) drop([current]);
      }
      // Оба собеседника в комнате — входим сами обычным звонком. Место к этому времени свободно (входящие
      // получали «занято»); если всё же нет — в комнату не идём, но и не молчим: человек узнаёт о сбое.
      if (this.current() != null || this.held() != null || call.value != null || other.value != null) return false;
      dial(to, name: name, route: route);
      return true;
    });
  }

  /// Просит АТС перевести собеседника по звонку [leg] на адрес [to] (REFER) и ждёт её ответа:
  /// true — АТС перевела или после 202 сама закрыла звонок [leg] ([callGone]); false — отказала, не ответила
  /// за [_timeout], REFER не удалось отправить (в том числе нет связи) или [leg] закончился до 202.
  /// [replaces] — с каким нашим разговором соединить (перевод с консультацией).
  ///
  /// Итог приходит в NOTIFY с кодом ответа новой стороны (refer_subscriber.dart, receiveNotify): 2xx — перевела,
  /// 3xx–6xx — нет. Отказ на сам REFER (например, 403 или 501) — тоже «нет».
  Future<bool> _refer(sip.Call leg, String to, {ReplacesOf? replaces}) {
    // Сокет оборван — библиотеку не зовём: она отказала бы прямо внутри refer(), но подписку на ход перевода
    // оставила бы висеть (refer_subscriber.dart, sendRefer(); rtc_session.dart, refer()). Тогда NOTIFY следующего
    // перевода по этому звонку (без id) получил бы 400, и отказ АТС мы узнали бы только через [_timeout].
    if (!connected()) {
      _failure = CallFailure.offline;
      return Future.value(false);
    }
    final wait = _ReferWait(leg);
    void finish(bool ok) {
      _waits.remove(wait);
      wait.finish(ok);
    }

    wait.timer = Timer(_timeout, () => finish(false));
    _waits.add(wait);
    // Подписка — до отправки: без связи отказ приходит прямо внутри refer() (non_invite_client.dart, send()).
    // Обработчики из 'eventHandlers' библиотека ставит до отправки (refer_subscriber.dart, sendRefer).
    final handlers = EventManager()
      // 202: АТС взялась. Итога ещё нет; если теперь она сама закроет звонок [leg], перевод состоялся ([callGone]).
      ..on(refer.EventReferRequestSucceeded(), (refer.EventReferRequestSucceeded _) => wait.accepted = true)
      ..on(refer.EventReferAccepted(), (refer.EventReferAccepted _) => finish(true))
      ..on(refer.EventReferFailed(), (refer.EventReferFailed _) => finish(false))
      ..on(refer.EventReferRequestFailed(), (refer.EventReferRequestFailed _) => finish(false));
    try {
      final sent = leg.session.refer(to, <String, dynamic>{'eventHandlers': handlers, 'replaces': ?replaces});
      // null — звонок не в том состоянии, чтобы отправить REFER (rtc_session.dart, refer()).
      if (sent == null) finish(false);
    } catch (e, stack) {
      diagnosticsLog.error('SipTransfer.refer', e, stack: stack, text: 'REFER не отправлен');
      // Адрес не разобрался (rtc_session.dart, refer(): normalizeTarget).
      finish(false);
    }
    return wait.done.future;
  }

  /// Звонок [leg] закончился (движок убрал его с экрана): итога перевода по нему больше не ждём — иначе «занято»
  /// держалось бы весь [_timeout]. 202 — АТС взялась; если после этого она сама закрыла нашу ветку, перевод
  /// состоялся (NOTIFY 200 может прийти позже — библиотека ответит на него 481). Отказ приходит как 202 и NOTIFY
  /// с ошибкой, без BYE. 202 не было — собеседник положил трубку сам: перевода нет.
  void callGone(sip.Call leg) {
    for (final wait in _waits.where((w) => identical(w.leg, leg)).toList()) {
      _waits.remove(wait);
      wait.finish(wait.accepted);
    }
  }

  /// Человек сам нажал «Завершить» (SipEngine.hangUp) посреди перевода. В объединении в комнату не идём
  /// ([conference]); если трубку положил собеседник, сюда не попадаем, и объединение идёт дальше.
  void hungUp() {
    if (_busy) _left = true;
  }

  /// Звонков больше нет (подключение к АТС остановлено): итогов переводов не ждём и о сбое не сообщаем.
  void reset() {
    _round++;
    _busy = false;
    _conferencing = false;
    _left = false;
    _stopWaiting();
  }

  /// Движок закрывают: ответов АТС больше не ждём.
  void close() {
    _closed = true;
    _stopWaiting();
  }

  void _stopWaiting() {
    for (final wait in _waits) {
      wait.timer.cancel();
    }
    _waits.clear();
  }
}

/// Одно ожидание итога перевода: по какому звонку ушёл REFER, срок ожидания и сам итог.
class _ReferWait {
  _ReferWait(this.leg);

  final sip.Call leg;
  final done = Completer<bool>();
  late final Timer timer;

  /// АТС взялась за перевод (ответ 202 на REFER).
  bool accepted = false;

  void finish(bool ok) {
    timer.cancel();
    if (!done.isCompleted) done.complete(ok);
  }
}

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/settings/settings_controller.dart';
import '../../../core/utils/ref_listen.dart';
import '../../../session/engine_provider.dart';
import '../../../sip/call_engine.dart';
import '../../../sip/models/call_info.dart';
import '../../contacts/state/contact_names.dart';
import 'dnd_rejected_controller.dart';
import 'live_calls.dart';

/// Звонки, которые сейчас видит человек: текущий и второй — такими, какими их только что назвал движок.
///
/// Это единственное место, где состояние приложения слушает звонки движка ([CallEngine.call]
/// и [CallEngine.other]) и где решается, что из них показывать:
///
///  - имя из контактов; если там номера нет — то, что прислала АТС. Контакты могут догрузиться уже во время звонка
///    (приложение разбудил push — адресная книга и справочник ещё читаются): тогда имя появится, как только
///    они готовы;
///  - правило «Не беспокоить» ([_dndBlocks]): заблокированный входящий отклоняется и не показывается вовсе.
///
/// Оба поля движка ведёт одна подписка, поэтому решение о звонке принимается один раз и одинаково для всех.
/// Остальные берут звонки отсюда: `callProvider` и `otherCallProvider` отдают экранам по одному звонку,
/// `liveCallsProvider` — оба разом, но уже без «дыр» в момент, когда звонки меняются местами.
class ShownCallsController extends Notifier<LiveCalls> {
  /// Номера ([CallInfo.id]) звонков, которые движок назвал в прошлый раз, — чтобы отличить только что
  /// пришедший звонок от того, что уже был.
  Set<int> _known = const {};

  /// Звонки, отклонённые правилом «Не беспокоить». Пока отказ идёт до АТС, движок их ещё держит,
  /// но человек их не видит. Номер забываем, как только звонок пропал из движка.
  final _blocked = <int>{};

  @override
  LiveCalls build() {
    final engine = ref.watch(engineProvider);
    _blocked.clear();
    _known = const {};
    if (engine == null) return const LiveCalls();
    // Имена могут появиться позже самого звонка (см. [_named]) — тогда пересчитываем звонки. Подпиской, а не
    // ref.watch: пересборка забыла бы, какие звонки уже видели и какие отклонило «Не беспокоить».
    ref.listen(contactNamesProvider, (_, _) => _update(engine));
    ref.listenTo(engine.call, () => _update(engine));
    ref.listenTo(engine.other, () => _update(engine));
    // Звонки, которые у движка уже есть, — не новые: «Не беспокоить» их не трогает.
    final calls = _namedCalls(engine);
    _known = {for (final call in calls.all) call.id};
    return calls;
  }

  /// «Не беспокоить» — одно правило на оба звонка. Решается один раз, когда звонок появился: новый входящий
  /// при включённом режиме блокируется. Звонок, который человек уже видел, режим не отбирает, даже если
  /// его включили позже.
  bool _dndBlocks(CallInfo call) =>
      !_known.contains(call.id) && call.phase == CallPhase.incoming && ref.read(settingsProvider).dnd;

  /// Движок изменил одно из своих полей (или сменились имена в контактах): решаем, что теперь видит человек.
  /// При смене имён новых звонков нет, так что «Не беспокоить» тут никого не отклонит.
  void _update(CallEngine engine) {
    final calls = _namedCalls(engine);
    final blockedNow = calls.all.where(_dndBlocks).toList();
    _known = {for (final call in calls.all) call.id};
    _blocked
      ..retainAll(_known)
      ..addAll(blockedNow.map((call) => call.id));
    state = LiveCalls(current: _visible(calls.current), other: _visible(calls.other));

    // Отклоняем в самом конце, когда своё уже записано: движок может убрать звонок сразу, прямо внутри
    // команды, — тогда мы попадём сюда ещё раз, уже с новыми значениями его полей.
    for (final call in blockedNow) {
      // Журналу звонков: такого звонка среди живых не будет, а в историю он должен попасть (пропущенным).
      ref.read(dndRejectedProvider.notifier).report(call);
      // Звонящему — «занято». Команду даём тому полю движка, где этот звонок стоит сейчас.
      if (engine.call.value?.id == call.id) {
        engine.reject();
      } else if (engine.other.value?.id == call.id) {
        engine.rejectOther(busy: true);
      }
    }
  }

  CallInfo? _visible(CallInfo? call) => call == null || _blocked.contains(call.id) ? null : call;

  /// Оба звонка движка, уже с именами из контактов.
  LiveCalls _namedCalls(CallEngine engine) =>
      LiveCalls(current: _named(engine.call.value), other: _named(engine.other.value));

  /// Имя из контактов или справочника; номера там нет — остаётся присланное. Не наоборот: присланное имя звонящий
  /// выбирает сам и мог бы назваться вашим знакомым.
  ///
  /// Имена могут появиться позже самого звонка: приложение разбудил push, а адресная книга и справочник
  /// ещё читаются; или человек сохранил контакт во время разговора. За их сменой следит подписка из [build].
  ///
  /// Звонки (`callProvider`) от справочника не зависят: возможности АТС (они приходят вместе со справочником)
  /// движку передаёт отдельная связка — video_permission_bridge.dart. Иначе вход в учётную запись замыкал
  /// провайдеры в круг: справочник → связь с АТС → уведомления → звонки → возможности АТС → справочник.
  CallInfo? _named(CallInfo? call) {
    if (call == null) return call;
    final known = ref.read(contactNamesProvider).nameOf(call.number, dialed: !call.incoming);
    return known == null || known == call.name ? call : call.withName(known);
  }
}

final shownCallsProvider = NotifierProvider<ShownCallsController, LiveCalls>(ShownCallsController.new);

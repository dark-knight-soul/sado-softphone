import 'package:flutter/foundation.dart';

import '../core/diagnostics/diagnostics_log.dart';

/// Событие от телефона (нажата кнопка в уведомлении, открыта ссылка, пришёл push) — так, как его видят
/// договоры: на него можно только подписаться. Сообщить о событии («нажать „Ответить“ в уведомлении»)
/// может только сама связь с телефоном — у неё в руках [PhoneEvent] с методом [PhoneEvent.emit].
///
/// Слушателей может быть несколько, и каждый отписывается сам: [listen] возвращает функцию отписки —
/// её отдают в `ref.onDispose`.
abstract interface class PhoneEventListenable<T> {
  /// Подписывает [listener]; возвращает функцию, которая его отписывает.
  VoidCallback listen(void Function(T value) listener);
}

/// Событие телефона вместе с рассылкой. Создаёт и рассылает его реализация связи с телефоном (Android или
/// «ничего нет»), в тестах — подделка телефона; остальным оно отдаётся как [PhoneEventListenable].
///
/// Раньше на каждое событие было одно поле: кто присвоил последним, тот и слушал, а после закрытия провайдера
/// в поле оставалась ссылка на уже закрытый объект.
///
/// Слушатели вызываются сразу, в том же порядке, в каком подписались (не «когда-нибудь потом», как у Stream):
/// нажатие «Ответить» в уведомлении должно сработать немедленно. Ошибка одного слушателя остальным не мешает:
/// она пишется в журнал сбоев, а событие идёт дальше.
class PhoneEvent<T> implements PhoneEventListenable<T> {
  final _listeners = <void Function(T value)>[];

  /// Есть ли подписчики — чтобы тест мог проверить, что после закрытия никто не остался подписан.
  bool get hasListeners => _listeners.isNotEmpty;

  @override
  VoidCallback listen(void Function(T value) listener) {
    _listeners.add(listener);
    return () {
      _listeners.remove(listener);
    };
  }

  /// Сообщает о событии всем подписчикам. Вызывает его только сама связь с телефоном (и тесты вместо неё).
  void emit(T value) {
    // Идём по копии: слушатель может отписаться прямо во время вызова.
    for (final listener in List.of(_listeners)) {
      try {
        listener(value);
      } catch (error, stack) {
        // Только тип ошибки и строка кода: в тексте ошибки и в самом событии бывают номер и ссылка с паролем.
        diagnosticsLog.error('PhoneEvent.emit', error, stack: stack, text: 'слушатель события телефона упал');
        if (kDebugMode) debugPrint('SADO: слушатель события телефона упал: $error\n$stack');
      }
    }
  }
}

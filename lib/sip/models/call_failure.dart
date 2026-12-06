/// Почему звонок не состоялся — чтобы показать человеку понятную причину.
/// [transfer] — АТС не соединила двух собеседников (см. `CallEngine.connectCalls`); оба звонка при этом остаются.
enum CallFailure { busy, rejected, noAnswer, unavailable, micDenied, offline, other, transfer }

/// Одно событие «звонок не удался». Отдельный объект, чтобы два одинаковых сбоя подряд
/// не слиплись в один.
class CallFailureEvent {
  CallFailureEvent(this.kind);

  final CallFailure kind;
}

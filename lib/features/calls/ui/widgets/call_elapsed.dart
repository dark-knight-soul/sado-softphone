import 'dart:async';

import 'package:clock/clock.dart';
import 'package:material_ui/material_ui.dart';

/// Сколько прошло с [from] в виде «мм:сс». Начало в будущем (часы телефона перевели) — «00:00».
String _elapsedSince(DateTime from) {
  final d = clock.now().difference(from);
  final total = d.isNegative ? 0 : d.inSeconds;
  final mm = (total ~/ 60).toString().padLeft(2, '0');
  final ss = (total % 60).toString().padLeft(2, '0');
  return '$mm:$ss';
}

/// Таймер разговора. Раз в секунду перерисовывает только сам себя, а не весь экран.
class CallElapsed extends StatefulWidget {
  const CallElapsed({super.key, required this.since, required this.style});

  /// Когда начался разговор. null — это ещё не известно: тогда отсчёт идёт с момента, когда таймер появился
  /// на экране (и не начинается заново при каждой перерисовке экрана).
  final DateTime? since;
  final TextStyle style;

  @override
  State<CallElapsed> createState() => _CallElapsedState();
}

class _CallElapsedState extends State<CallElapsed> {
  late final Timer _timer;

  /// С какого момента считать, пока время начала разговора не известно.
  final DateTime _shownAt = clock.now();

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Text(_elapsedSince(widget.since ?? _shownAt), style: widget.style);
}

/// Подпись под именем на экране звонка: слово фазы («Вызов…», «На удержании») или, в разговоре, время.
///
/// Для озвучки это «живая область»: сменилось слово [word] (собеседник ответил, звонок встал на удержание) —
/// озвучка сама его скажет, фокус не сдвигается. Время идёт в value: мосты Android и iOS объявляют живую
/// область при смене label, поэтому таймер каждую секунду не зачитывается. Новую живую область мосты тоже
/// объявляют: когда экран появился, Android и iOS один раз скажут фазу после названия экрана. Поэтому узел
/// один во всех фазах: смена фазы объявляет фазу, а перестройка экрана (клавиши, «Ещё») лишнего не объявляет.
/// Исключение — строку закрывало окно (перевод, выбор звука): скрытый узел мосты забывают и, когда он вернулся,
/// говорят фазу ещё раз. Это то же правило «экран появился — название и фаза»: экран снова на виду.
class CallStatusLine extends StatefulWidget {
  const CallStatusLine({super.key, required this.word, required this.style, this.ticking = false, this.since});

  /// Слово фазы звонка. На экране — пока не идёт отсчёт; озвучке называется всегда.
  final String word;

  /// Идёт разговор: на экране время вместо [word].
  final bool ticking;

  /// Когда начался разговор; null — не известно, тогда отсчёт с момента, когда пошёл таймер (как у [CallElapsed]).
  final DateTime? since;
  final TextStyle style;

  @override
  State<CallStatusLine> createState() => _CallStatusLineState();
}

class _CallStatusLineState extends State<CallStatusLine> {
  Timer? _timer;

  /// С какого момента считать, пока время начала разговора не известно.
  DateTime _startedAt = clock.now();

  @override
  void initState() {
    super.initState();
    if (widget.ticking) _start();
  }

  @override
  void didUpdateWidget(CallStatusLine old) {
    super.didUpdateWidget(old);
    if (widget.ticking == old.ticking) return;
    if (widget.ticking) {
      _startedAt = clock.now();
      _start();
    } else {
      _timer?.cancel();
      _timer = null;
    }
  }

  void _start() => _timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final time = widget.ticking ? _elapsedSince(widget.since ?? _startedAt) : null;
    return Semantics(
      container: true,
      liveRegion: true,
      label: widget.word,
      value: time,
      excludeSemantics: true,
      child: Text(time ?? widget.word, style: widget.style),
    );
  }
}

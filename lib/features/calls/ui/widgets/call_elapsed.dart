import 'dart:async';

import 'package:clock/clock.dart';
import 'package:material_ui/material_ui.dart';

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
  Widget build(BuildContext context) {
    final d = clock.now().difference(widget.since ?? _shownAt);
    final total = d.isNegative ? 0 : d.inSeconds;
    final mm = (total ~/ 60).toString().padLeft(2, '0');
    final ss = (total % 60).toString().padLeft(2, '0');
    return Text('$mm:$ss', style: widget.style);
  }
}

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/ref_listen.dart';

/// Сегодняшний день: полночь, с которой он начался.
///
/// От него история считает «Сегодня», «Вчера» и «Раньше». Обновляется сам, когда наступает следующий день:
///
///  - по таймеру, заведённому до ближайшей полуночи, — если приложение в это время открыто;
///  - при возврате в приложение — если оно было свёрнуто и телефон спал (таймер во сне мог не сработать)
///    или человек перевёл часы.
///
/// Время берётся из `package:clock`, как и везде в приложении: тест подставляет свои часы через `withClock`.
final todayProvider = Provider<DateTime>((ref) {
  DateTime dayOf(DateTime time) => DateTime(time.year, time.month, time.day);

  final now = clock.now();
  final today = dayOf(now);
  final tomorrow = DateTime(now.year, now.month, now.day + 1);
  // Небольшой запас: таймер, сработавший на мгновение раньше полуночи, застал бы ещё вчерашний день.
  // Если такое всё же случится — провайдер пересчитается и заведёт таймер заново.
  final timer = Timer(tomorrow.difference(now) + const Duration(milliseconds: 100), ref.invalidateSelf);
  ref.onDispose(timer.cancel);
  ref.listenAppLifecycle((state) {
    if (state == AppLifecycleState.resumed && dayOf(clock.now()) != today) ref.invalidateSelf();
  });
  return today;
});

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app.dart';
import 'app/bootstrap.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Провайдеры и фоновая работа (уведомления, история, ссылки) запускаются в bootstrap(), а не экранами:
  // на Android код может работать и без окна.
  final container = await bootstrap();
  runApp(UncontrolledProviderScope(container: container, child: const SadoApp()));
}

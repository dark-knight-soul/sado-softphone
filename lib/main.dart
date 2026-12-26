import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app.dart';
import 'app/bootstrap.dart';
import 'core/utils/quiet_console.dart';

// Привязка Flutter и запуск — внутри одной зоны: всё, что приложение делает дальше, наследует её молчание.
Future<void> main() => withQuietConsole(_start);

Future<void> _start() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Провайдеры и фоновая работа (уведомления, история, ссылки) запускаются в bootstrap(), а не экранами:
  // на Android код может работать и без окна.
  final container = await bootstrap();
  runApp(UncontrolledProviderScope(container: container, child: const SadoApp()));
}

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'update_check.dart';
// Сама проверка подключается только там, где она собирается; в браузере — заглушка.
import 'update_check_web.dart' if (dart.library.io) 'update_check_io.dart';

/// На телефоне — запрос к GitHub, в браузерной версии — заглушка, которая говорит, что проверки здесь нет
/// (`supported` — false): по этому ответу настройки и прячут кнопку.
///
/// Лежит отдельно от update_check.dart, чтобы файлы не подключали друг друга по кругу:
/// обе реализации подключают update_check.dart, а этот файл — их.
final updateCheckerProvider = Provider<UpdateChecker>((ref) => createUpdateChecker());

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'directory_client.dart';
// Настоящие запросы подключаются только там, где они собираются; в браузере — заглушка.
import 'directory_client_web.dart' if (dart.library.io) 'directory_client_io.dart';

/// Кто ходит за справочником: на телефоне — запросы к АТС, в браузере — заглушка. В тестах подменяется.
///
/// Лежит отдельно от directory_client.dart, чтобы файлы не подключали друг друга по кругу:
/// обе реализации подключают directory_client.dart, а этот файл — их.
final directoryClientProvider = Provider<DirectoryClient>((ref) => createDirectoryClient());

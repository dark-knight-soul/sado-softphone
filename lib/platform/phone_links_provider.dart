import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'phone_links.dart';
import 'phone_providers.dart';

/// Ссылки, сканер QR-кода и браузер: экран входа, «О приложении» и входящие ссылки (app/links_bridge.dart).
final phoneLinksProvider = Provider<PhoneLinks>((ref) => ref.watch(callKeeperProvider));

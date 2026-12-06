import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'phone_providers.dart';
import 'phone_settings.dart';

/// Разрешения, мелодия и значок — для экрана настроек.
final phoneSettingsProvider = Provider<PhoneSettings>((ref) => ref.watch(callKeeperProvider));

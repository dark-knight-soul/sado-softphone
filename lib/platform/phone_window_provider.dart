import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'phone_providers.dart';
import 'phone_window.dart';

/// Окно приложения на телефоне: экран звонка (перевод под блокировкой) и экран входа (показанный пароль).
final phoneWindowProvider = Provider<PhoneWindow>((ref) => ref.watch(callKeeperProvider));

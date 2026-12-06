import 'package:flutter/widgets.dart' show WidgetsBinding;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../settings/settings_controller.dart';
import 'strings.dart';

/// Надписи на языке приложения там, где нет экрана (уведомление о звонке, название конференции):
/// язык из настроек, а если он не выбран — язык телефона.
///
/// Это функция, а не провайдер: язык телефона могут сменить, пока приложение работает,
/// и спрашивать его нужно каждый раз заново. Узнать о смене можно через `listenLocales` (core/utils/ref_listen.dart).
///
/// Язык телефона берём у привязки Flutter, а не прямо у `PlatformDispatcher.instance`: в приложении это одно и то
/// же, а в тестах так работает подмена языка телефона.
S currentStrings(Ref ref) =>
    S.byCode(ref.read(settingsProvider).lang ?? WidgetsBinding.instance.platformDispatcher.locale.languageCode);

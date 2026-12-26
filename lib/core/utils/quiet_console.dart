import 'dart:async';

import 'package:flutter/foundation.dart';

/// Подробный журнал SIP для разбора неполадок на телефоне: сборка с `--dart-define=SADO_SIP_LOG=true`.
const verboseSipLog = bool.fromEnvironment('SADO_SIP_LOG');

/// Молчать ли в консоли телефона (logcat): в собранном приложении — да, если его не собрали для разбора неполадок.
const quietConsole = kReleaseMode && !verboseSipLog;

/// Выполняет [body] так, что `print` внутри ничего не печатает (если [quiet]).
///
/// Библиотеки печатают сами и о наших правилах не знают: sip_ua, не разобрав ответ АТС, печатает его целиком —
/// с номерами и именами. В logcat это прочтёт любой, у кого телефон подключён к компьютеру.
R withQuietConsole<R>(R Function() body, {bool quiet = quietConsole}) =>
    quiet ? runZoned(body, zoneSpecification: ZoneSpecification(print: (_, _, _, _) {})) : body();

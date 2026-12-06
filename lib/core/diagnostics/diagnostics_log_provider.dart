import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'diagnostics_log.dart';

/// Журнал сбоев — для экранов (кнопка «Скопировать журнал» в «О приложении»):
/// `ref.read(diagnosticsLogProvider).export(header: …)` отдаёт его одним текстом.
///
/// Пишут в журнал напрямую (`diagnosticsLog` из diagnostics_log.dart): так могут и движок звонков без
/// Riverpod, и общий перехват ошибок до появления провайдеров. Провайдер нужен, чтобы экран брал журнал
/// так же, как всё остальное, а тест экрана мог подставить свой.
final diagnosticsLogProvider = Provider<DiagnosticsLog>((ref) => diagnosticsLog);

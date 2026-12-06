import 'package:flutter/widgets.dart';

/// Перепроверка при возврате в приложение. Виджет с этой примесью вызывает [recheck] один раз при появлении
/// и потом каждый раз, когда человек вернулся в приложение (например, из системного окна настроек, где он
/// мог дать разрешение или сменить мелодию).
///
/// ```dart
/// class _RowState extends State<Row> with RecheckOnResume<Row> {
///   @override
///   Future<void> recheck() async { … }
/// }
/// ```
mixin RecheckOnResume<T extends StatefulWidget> on State<T> {
  late final _observer = _ResumeObserver(recheck);

  /// Прочитать состояние заново. После ожидания (`await`) проверяйте `mounted`: виджет могли убрать.
  void recheck();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(_observer);
    recheck();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(_observer);
    super.dispose();
  }
}

/// Следит за тем, свёрнуто приложение или на экране, и сообщает о возврате.
class _ResumeObserver with WidgetsBindingObserver {
  _ResumeObserver(this.onResume);

  final VoidCallback onResume;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) onResume();
  }
}

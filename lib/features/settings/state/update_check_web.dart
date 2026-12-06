import 'update_check.dart';

/// В браузерной версии проверки нет ([UpdateChecker.supported] — false): APK ей не нужен, и настройки
/// не показывают кнопку проверки. Если check() всё же вызовут — честно отвечает «не удалось»,
/// а не «последняя версия».
UpdateChecker createUpdateChecker() => _NoUpdateChecker();

class _NoUpdateChecker implements UpdateChecker {
  @override
  bool get supported => false;

  @override
  Future<UpdateResult> check() async => const UpdateFailed();
}

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/diagnostics/diagnostics_log_provider.dart';
import '../../../../core/l10n/strings.dart';
import '../../../../core/theme/sado_style.dart';
import '../../../../core/widgets/list_group.dart';
import '../../../../core/widgets/min_tap_target.dart';
import '../../../../core/widgets/section_label.dart';
import '../../../../platform/phone_links_provider.dart';
import '../../state/app_version.dart';
import '../../state/update_check.dart';
import '../../state/update_checker_provider.dart';
import 'setting_note.dart';

/// Раздел «О приложении» внизу настроек: номер версии, ручная проверка обновлений и журнал сбоев.
/// Приложение раздаётся APK-файлом с GitHub, само оно о новых версиях не узнаёт. Обращаемся
/// к GitHub только по нажатию — ни при запуске, ни в фоне, как обещано человеку.
///
/// Журнал сбоев приложение никуда не отправляет: кнопка кладёт его в буфер обмена, а кому его переслать,
/// решает сам человек. Номеров, паролей и текстов ошибок в журнале нет (см. core/diagnostics).
class AboutSection extends ConsumerStatefulWidget {
  const AboutSection({super.key});

  @override
  ConsumerState<AboutSection> createState() => _AboutSectionState();
}

class _AboutSectionState extends ConsumerState<AboutSection> {
  bool _checking = false;
  UpdateResult? _result;

  Future<void> _check() async {
    // Журнал берём до ожидания: после него экрана (а с ним и ref) может уже не быть.
    final log = ref.read(diagnosticsLogProvider);
    setState(() {
      _checking = true;
      _result = null;
    });
    // Сбои сети проверка ловит сама и отвечает «не удалось». Если же она всё-таки упала (ошибка в коде),
    // говорим то же «не удалось проверить», а кнопка снова нажимается — иначе она осталась бы выключенной
    // с крутилкой до перезапуска приложения.
    UpdateResult result = const UpdateFailed();
    try {
      result = await ref.read(updateCheckerProvider).check();
    } catch (error, stack) {
      log.error('AboutSection.check', error, stack: stack, text: 'проверка обновлений упала');
    } finally {
      if (mounted) {
        setState(() {
          _checking = false;
          _result = result;
        });
      }
    }
  }

  Future<void> _copyLog() async {
    final s = S.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final log = ref.read(diagnosticsLogProvider);
    // Первая строка — версия и платформа: без них по журналу не понять, о какой сборке речь.
    // Без kIsWeb здесь не обойтись: в браузере defaultTargetPlatform называет систему компьютера или телефона
    // («windows», «android»), а по журналу нужно видеть, что это браузерная сборка.
    final platform = kIsWeb ? 'web' : defaultTargetPlatform.name;
    try {
      await Clipboard.setData(ClipboardData(text: log.export(header: 'SADO $appVersion ($platform)')));
    } catch (error, stack) {
      // Буфер обмена не принял текст (бывает в браузере без разрешения) — «Скопировано» не говорим.
      log.error('AboutSection.copyLog', error, stack: stack, text: 'буфер обмена не принял журнал');
      return;
    }
    if (!mounted) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(s.logCopied)));
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final p = SadoStyle.of(context).palette;
    final result = _result;
    // В браузерной версии проверки нет (APK ей не нужен): кнопку и пояснение не показываем, номер версии и журнал
    // оставляем. Итог проверки бывает только после нажатия кнопки, поэтому отдельно его не прячем.
    final canCheck = ref.watch(updateCheckerProvider).supported;
    // Как и остальные разделы, отдаёт свои строки в общий список настроек.
    return SliverList.list(
      key: const Key('settings.about'),
      children: [
        SectionLabel(s.about),
        ListGroup(
          dividerIndent: 16,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Text(
                s.versionLabel(appVersion),
                key: const Key('settings.version'),
                style: TextStyle(fontSize: 16, color: p.text),
              ),
            ),
            if (canCheck)
              // Как у «Скопировать журнал» ниже: высота не меньше 48 точек, и для озвучки экрана строка — отдельная
              // кнопка (MinTapTarget делает её своим элементом), а не продолжение «Версия …» над ней.
              MinTapTarget(
                child: Semantics(
                  button: true,
                  enabled: !_checking,
                  child: InkWell(
                    key: const Key('settings.checkUpdates'),
                    onTap: _checking ? null : _check,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(s.checkUpdates, style: TextStyle(fontSize: 16, color: p.accent)),
                          ),
                          if (_checking)
                            SizedBox(
                              key: const Key('settings.updateProgress'),
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2, color: p.muted),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            // Журнал сбоев — и в браузерной версии тоже. Высота строки — не меньше 48 точек, как у кнопки.
            MinTapTarget(
              // Для озвучки экрана: строка — кнопка (на вид это понятно по цвету текста).
              child: Semantics(
                button: true,
                child: InkWell(
                  key: const Key('settings.copyLog'),
                  onTap: _copyLog,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                    child: Text(s.copyLog, style: TextStyle(fontSize: 16, color: p.accent)),
                  ),
                ),
              ),
            ),
          ],
        ),
        if (result != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
            // Итог появляется не там, где нажимали, — озвучка экрана зачитывает его сама, как только он появился.
            child: Semantics(
              container: true,
              liveRegion: true,
              child: Text(
                switch (result) {
                  UpToDate() => s.upToDate,
                  UpdateAvailable(:final version) => s.updateAvailable(version),
                  UpdateFailed() => s.updateFailed,
                },
                key: const Key('settings.updateStatus'),
                style: TextStyle(
                  fontSize: 14,
                  color: switch (result) {
                    UpToDate() => p.success,
                    UpdateAvailable() => p.text,
                    UpdateFailed() => p.danger,
                  },
                ),
              ),
            ),
          ),
        if (result is UpdateAvailable)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                key: const Key('settings.openRelease'),
                onPressed: () => ref.read(phoneLinksProvider).openUrl(result.url),
                child: Text(s.openDownload),
              ),
            ),
          ),
        if (canCheck) SettingNote(s.updateNote),
      ],
    );
  }
}

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/l10n/strings.dart';
import '../core/settings/app_themes.dart';
import '../core/settings/settings_controller.dart';
import '../core/theme/overlay_style.dart';
import '../core/theme/sado_style.dart';
import '../features/account/ui/login_screen.dart';
import '../features/calls/state/call_controller.dart';
import '../features/calls/state/call_failure_provider.dart';
import '../features/calls/state/other_call_controller.dart';
import '../features/calls/ui/call_screen.dart';
import '../features/calls/ui/incoming_call_screen.dart';
import '../features/calls/ui/widgets/call_screen_exit.dart';
import '../session/session_controller.dart';
import '../sip/models/call_failure.dart';
import '../sip/models/call_info.dart';
import 'covered_touch_controller.dart';
import 'home_shell.dart';

/// Корень приложения: оформление (стиль, набор значков, светлая или тёмная тема) и язык из настроек,
/// а внутри — [RootView], который решает, какой экран показать.
///
/// Перестраивается, только когда меняется то, от чего зависит вид всего приложения: темы
/// (`appThemesProvider` — стиль и значки), режим темы или язык. Остальные настройки его не трогают.
class SadoApp extends ConsumerWidget {
  const SadoApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themes = ref.watch(appThemesProvider);
    final themeMode = ref.watch(settingsProvider.select((v) => v.themeMode));
    final lang = ref.watch(settingsProvider.select((v) => v.lang));
    return MaterialApp(
      title: 'SADO',
      debugShowCheckedModeBanner: false,
      theme: themes.light,
      darkTheme: themes.dark,
      // В настройках — свой перечень без Material (см. AppThemeMode); здесь переводим его в ThemeMode.
      themeMode: switch (themeMode) {
        AppThemeMode.system => ThemeMode.system,
        AppThemeMode.light => ThemeMode.light,
        AppThemeMode.dark => ThemeMode.dark,
      },
      locale: lang == null ? null : Locale(lang),
      supportedLocales: S.supportedLocales,
      localeResolutionCallback: S.resolveLocale,
      localizationsDelegates: const [S.delegate, ...GlobalMaterialLocalizations.delegates],
      home: const RootView(),
    );
  }
}

/// Решает, что показывать: вход или основное приложение, и поверх — экран звонка, если звонок идёт.
class RootView extends ConsumerWidget {
  const RootView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final signedIn = ref.watch(sessionProvider.select((a) => a != null));
    final phase = ref.watch(callProvider.select((c) => c?.phase));
    // Звонок появился или закончился — убираем всё, что открыто поверх: нижние окна (иначе экран звонка
    // оказался бы под ними, а окно перевода пережило бы сам разговор) и клавиатуру телефона.
    // То же, когда звонки меняются местами (окно перевода иначе перевело бы уже другого собеседника)
    // и когда во время разговора звонит второй — карточка с «Ответить» не должна оказаться под окном.
    // Убираем сразу, без плавного ухода: экран звонка виден и поверх блокировки, и уезжающая форма контакта показала бы
    // имя и номер тому, у кого в руках запертый телефон.
    void closeOverlays() {
      final navigator = Navigator.of(context);
      while (true) {
        late Route<Object?> top;
        navigator.popUntil((route) {
          top = route;
          return true;
        });
        if (top.isFirst) break;
        navigator.removeRoute(top);
      }
      FocusManager.instance.primaryFocus?.unfocus();
    }

    // Вышли из учётной записи (сами или приложение вышло само) — сообщения внизу экрана и открытые окна,
    // оставшиеся от неё, убираем. Иначе «Контакт удалён · Вернуть» (а с программой чтения с экрана оно само
    // не уходит) или окно контакта висели бы уже поверх экрана входа.
    ref.listen(sessionProvider.select((a) => a != null), (was, now) {
      if (was != true || now) return;
      ScaffoldMessenger.of(context).clearSnackBars();
      closeOverlays();
    });
    // Слушатель и так срабатывает только при смене значения — сравнивать прежнее с новым не нужно.
    ref.listen(callProvider.select((c) => c?.id), (_, _) => closeOverlays());
    ref.listen(otherCallProvider.select((c) => c?.phase == CallPhase.incoming), (_, ringing) {
      if (ringing) closeOverlays();
    });
    ref.listen(callFailureProvider, (prev, next) {
      final failure = next.value;
      // При смене учётной записи источник сообщений перезапускается и ещё «помнит» прошлое — его не повторяем.
      if (next.isLoading || failure == null || identical(prev?.value, failure)) return;
      final s = S.of(context);
      final text = switch (failure.kind) {
        CallFailure.busy => s.failBusy,
        CallFailure.rejected => s.failRejected,
        CallFailure.noAnswer => s.failNoAnswer,
        CallFailure.unavailable => s.failUnavailable,
        CallFailure.micDenied => s.failMic,
        CallFailure.offline => s.failOffline,
        CallFailure.other => s.failOther,
        CallFailure.transfer => s.failConnect,
      };
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(text)));
    });
    ref.listen(coveredTouchProvider, (_, _) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(S.of(context).coveredByOtherApp)));
    });
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayFor(SadoStyle.of(context).palette.bg),
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Во время звонка до главного экрана не должна дотянуться и клавиатура: экран звонка виден поверх
          // блокировки, и с внешней клавиатуры (Tab, Enter) под ним открывались бы контакты и настройки.
          ExcludeFocus(excluding: phase != null, child: signedIn ? const HomeShell() : const LoginScreen()),
          // Экран звонка проявляется не сразу, а виден он и поверх блокировки: без этого фона в первые кадры сквозь него
          // просвечивали бы история и контакты.
          if (phase != null) ColoredBox(color: SadoStyle.of(context).palette.bg),
          // Экран звонка лежит поверх главного. Пока он на виду, озвучка экрана не должна «видеть» под ним
          // клавиши набора и вкладки: на глаз их нет, а палец с озвучкой на них попадал бы.
          // Экраны звонка появляются и уходят плавно. Уходящий экран дорисовывает свой последний звонок
          // и ничего не нажимает — так устроены сами экраны. Что он уходит, экран узнаёт и от самого
          // переключателя ([CallScreenExit]): пока он гаснет, такой же звонок мог прийти снова.
          BlockSemantics(
            blocking: phase != null,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              // Своя обёртка без ключа: стандартная берёт ключ у самого экрана, и когда такой же экран возвращается,
              // пока прежний ещё гаснет (два входящих подряд), на виду оказываются два одинаковых ключа — ошибка.
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: CallScreenExit(animation: animation, child: child),
              ),
              child: switch (phase) {
                null => const SizedBox.shrink(key: ValueKey('call.none')),
                CallPhase.incoming => const IncomingCallScreen(key: ValueKey('call.incoming')),
                _ => const CallScreen(key: ValueKey('call.active')),
              },
            ),
          ),
        ],
      ),
    );
  }
}

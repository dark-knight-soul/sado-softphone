import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../storage/prefs_provider.dart';
import '../theme/style_ids.dart';

/// Светлая или тёмная тема — или как в телефоне. Свой перечень, а не `ThemeMode` из Material: настройки читает
/// и слой session, а оформление ему ни к чему. В `ThemeMode` его переводит корень приложения (`app/app.dart`).
/// Имена — те же, что у `ThemeMode`, и сохраняются в настройках: не переименовывать, иначе пропадёт выбор,
/// сохранённый раньше.
enum AppThemeMode { system, light, dark }

/// Как отвечать на входящий звонок. Имя (`name`) сохраняется в настройках — не переименовывать.
enum AnswerMode {
  /// Две кнопки: «Отклонить» и «Принять».
  buttons,

  /// Ручку тянут вверх, чтобы ответить, вниз — чтобы отклонить.
  swipe,

  /// Кружок ведут вправо по дорожке; «Отклонить» — отдельной кнопкой.
  slider,

  /// Ручка в середине «пилюли»: вправо — ответить, влево — отклонить.
  pill,

  /// Как принято в выбранном стиле: «Купертино» — ползунок, «Материал» — «пилюля», остальные — кнопки.
  auto,
}

/// Настройки приложения на один момент: оформление, язык, способ ответа и то, как принимать звонки.
///
/// Объект неизменяемый: каждое изменение — новый объект (его выдаёт [SettingsController]). Два объекта
/// с одинаковыми значениями равны, поэтому экран, который следит за одной настройкой, не перестраивается
/// из-за другой.
@immutable
class Settings {
  const Settings({
    required this.styleId,
    required this.themeMode,
    required this.lang,
    required this.answerMode,
    required this.iconSet,
    required this.backgroundLink,
    required this.pushWake,
    required this.systemCalls,
    required this.dnd,
    required this.phoneContacts,
  });

  final SadoStyleId styleId;
  final AppThemeMode themeMode;

  /// Код языка (`ru`, `uz`, `en`) или null — как в системе.
  final String? lang;
  final AnswerMode answerMode;
  final IconSetId iconSet;

  /// Оставаться на связи с АТС, когда приложение свёрнуто (постоянная фоновая служба).
  final bool backgroundLink;

  /// Вместо постоянной связи — «будить по звонку»: в покое приложение уходит со связи, а при звонке АТС
  /// будит телефон push-уведомлением. Действует, только если на телефоне есть push (см. push_info_controller.dart).
  final bool pushWake;

  /// Режим «будить по звонку» выбран и действует: без «Звонков в фоне» его и на экране нет.
  bool get wakeByPush => backgroundLink && pushWake;

  /// Пробный режим «Системные звонки»: сообщать системе звонков телефона о звонках приложения
  /// (см. system_calls_bridge.dart). По умолчанию выключен.
  final bool systemCalls;

  /// «Не беспокоить»: входящие не звонят, звонящий слышит «занято».
  final bool dnd;

  /// Показывать в «Контактах» адресную книгу телефона (читается на телефоне, никуда не копируется).
  final bool phoneContacts;

  /// [lang] передаётся отдельной функцией, потому что его нужно уметь сбрасывать в null.
  Settings copyWith({
    SadoStyleId? styleId,
    AppThemeMode? themeMode,
    String? Function()? lang,
    AnswerMode? answerMode,
    IconSetId? iconSet,
    bool? backgroundLink,
    bool? pushWake,
    bool? systemCalls,
    bool? dnd,
    bool? phoneContacts,
  }) => Settings(
    styleId: styleId ?? this.styleId,
    themeMode: themeMode ?? this.themeMode,
    lang: lang == null ? this.lang : lang(),
    answerMode: answerMode ?? this.answerMode,
    iconSet: iconSet ?? this.iconSet,
    backgroundLink: backgroundLink ?? this.backgroundLink,
    pushWake: pushWake ?? this.pushWake,
    systemCalls: systemCalls ?? this.systemCalls,
    dnd: dnd ?? this.dnd,
    phoneContacts: phoneContacts ?? this.phoneContacts,
  );

  @override
  bool operator ==(Object other) =>
      other is Settings &&
      other.styleId == styleId &&
      other.themeMode == themeMode &&
      other.lang == lang &&
      other.answerMode == answerMode &&
      other.iconSet == iconSet &&
      other.backgroundLink == backgroundLink &&
      other.pushWake == pushWake &&
      other.systemCalls == systemCalls &&
      other.dnd == dnd &&
      other.phoneContacts == phoneContacts;

  @override
  int get hashCode => Object.hash(
    styleId,
    themeMode,
    lang,
    answerMode,
    iconSet,
    backgroundLink,
    pushWake,
    systemCalls,
    dnd,
    phoneContacts,
  );
}

/// Хранит настройки и меняет их по одной: `setStyle`, `setLang`, `setDnd` и т. д.
///
/// При запуске читает сохранённое на телефоне (чего там нет — берёт значение по умолчанию), а каждое
/// изменение сразу и показывает ([state]), и записывает на телефон — после перезапуска оно на месте.
/// Экраны берут настройки через [settingsProvider] и следят только за нужным полем:
/// `ref.watch(settingsProvider.select((s) => s.dnd))`.
class SettingsController extends Notifier<Settings> {
  static const _kStyle = 'style';
  static const _kTheme = 'themeMode';
  static const _kLang = 'lang';
  static const _kAnswer = 'answerMode';
  static const _kIcons = 'iconSet';
  static const _kBackground = 'backgroundLink';
  static const _kPushWake = 'pushWake';
  static const _kSystemCalls = 'systemCalls';
  static const _kDnd = 'dnd';
  static const _kPhoneContacts = 'phoneContacts';

  SharedPreferences get _prefs => ref.read(prefsProvider);

  @override
  Settings build() {
    final p = ref.watch(prefsProvider);
    return Settings(
      styleId: SadoStyleId.values.asNameMap()[p.getString(_kStyle)] ?? SadoStyleId.emerald,
      themeMode: AppThemeMode.values.asNameMap()[p.getString(_kTheme)] ?? AppThemeMode.system,
      lang: p.getString(_kLang),
      answerMode: AnswerMode.values.asNameMap()[p.getString(_kAnswer)] ?? AnswerMode.auto,
      iconSet: IconSetId.values.asNameMap()[p.getString(_kIcons)] ?? IconSetId.outlined,
      backgroundLink: p.getBool(_kBackground) ?? true,
      pushWake: p.getBool(_kPushWake) ?? false,
      systemCalls: p.getBool(_kSystemCalls) ?? false,
      dnd: p.getBool(_kDnd) ?? false,
      phoneContacts: p.getBool(_kPhoneContacts) ?? false,
    );
  }

  void setStyle(SadoStyleId id) {
    state = state.copyWith(styleId: id);
    unawaited(_prefs.setString(_kStyle, id.name));
  }

  void setThemeMode(AppThemeMode mode) {
    state = state.copyWith(themeMode: mode);
    unawaited(_prefs.setString(_kTheme, mode.name));
  }

  void setLang(String? lang) {
    state = state.copyWith(lang: () => lang);
    if (lang == null) {
      unawaited(_prefs.remove(_kLang));
    } else {
      unawaited(_prefs.setString(_kLang, lang));
    }
  }

  void setAnswerMode(AnswerMode mode) {
    state = state.copyWith(answerMode: mode);
    unawaited(_prefs.setString(_kAnswer, mode.name));
  }

  void setBackgroundLink(bool on) {
    state = state.copyWith(backgroundLink: on);
    unawaited(_prefs.setBool(_kBackground, on));
  }

  void setPushWake(bool on) {
    state = state.copyWith(pushWake: on);
    unawaited(_prefs.setBool(_kPushWake, on));
  }

  void setSystemCalls(bool on) {
    state = state.copyWith(systemCalls: on);
    unawaited(_prefs.setBool(_kSystemCalls, on));
  }

  void setDnd(bool on) {
    state = state.copyWith(dnd: on);
    unawaited(_prefs.setBool(_kDnd, on));
  }

  void setPhoneContacts(bool on) {
    state = state.copyWith(phoneContacts: on);
    unawaited(_prefs.setBool(_kPhoneContacts, on));
  }

  void setIconSet(IconSetId id) {
    state = state.copyWith(iconSet: id);
    unawaited(_prefs.setString(_kIcons, id.name));
  }
}

final settingsProvider = NotifierProvider<SettingsController, Settings>(SettingsController.new);

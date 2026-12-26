import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../theme/style_ids.dart';
import '../utils/formatting.dart';

part 'strings_de.dart';
part 'strings_en.dart';
part 'strings_es.dart';
part 'strings_fr.dart';
part 'strings_it.dart';
part 'strings_pt.dart';
part 'strings_ru.dart';
part 'strings_tr.dart';
part 'strings_uz.dart';

/// Все надписи приложения. Каждый язык — в своём файле `strings_<код>.dart`. Получить: `S.of(context)`.
///
/// Сделано обычными классами, без генератора кода: если в одном из языков забыть
/// надпись, приложение просто не соберётся.
abstract class S {
  const S();

  static S of(BuildContext context) => Localizations.of<S>(context, S)!;

  static const LocalizationsDelegate<S> delegate = _SDelegate();

  /// Как назвать собеседника: имя, а если его нет — номер; если скрыт и номер — «Неизвестный номер».
  String caller(String? name, String number) => name ?? (number.isEmpty ? unknownCaller : formatNumber(number));

  /// Название экрана входящего для озвучки: «Входящий звонок: Анна», с видео — «Входящий видеозвонок: Анна» (при
  /// ответе включится своя камера — человек должен знать об этом заранее). [who] — уже готовое [caller].
  String incomingFrom(String who, {bool video = false}) => '${video ? incomingVideoCall : incomingCall}: $who';

  /// Название экрана идущего видеоразговора для озвучки: «Видеозвонок: Анна». Когда собеседник ответил на
  /// видеовызов, по этому названию слышно, что разговор начался. С входящим видеозвонком не совпадает
  /// ([incomingFrom]): иначе их не различить на слух. [who] — уже готовое [caller].
  String videoCallWith(String who) => '$videoCall: $who';

  /// Название экрана исходящего вызова для озвучки: «Вызов: Анна», с видео — «Видеовызов: Анна». [who] — уже
  /// готовое [caller].
  String outgoingTo(String who, {bool video = false}) => '${video ? outgoingVideoCall : outgoingCall}: $who';

  /// Название карточки второго звонка для озвучки: «Второй звонок: Анна». [who] — уже готовое [caller].
  String secondCallFrom(String who) => '$secondCall: $who';

  /// Подпись под кнопкой разговора: [label] как есть, а если это длинное слово из [buttonBreaks] — оно же
  /// с мягким переносом. Только для рисования под кнопкой: в озвучку и в другие окна идёт обычная надпись.
  String buttonLabel(String label) {
    for (final word in buttonBreaks) {
      if (word.replaceAll('\u00AD', '') == label) return word;
    }
    return label;
  }

  /// Подписи кнопок разговора, которые при крупном шрифте не помещаются в строку, — с мягким переносом
  /// ('\u00AD'): там подпись перенесётся, с дефисом, а не обрежется многоточием. У большинства языков пусто.
  List<String> get buttonBreaks => const [];

  /// Все языки приложения: код → надписи.
  static const _all = <String, S>{
    'en': _En(),
    'ru': _Ru(),
    'uz': _Uz(),
    'de': _De(),
    'es': _Es(),
    'fr': _Fr(),
    'it': _It(),
    'pt': _Pt(),
    'tr': _Tr(),
  };

  /// Названия языков на них самих, в порядке показа в настройках.
  static const languageNames = <String, String>{
    'uz': 'Oʻzbek',
    'ru': 'Русский',
    'en': 'English',
    'de': 'Deutsch',
    'es': 'Español',
    'fr': 'Français',
    'it': 'Italiano',
    'pt': 'Português',
    'tr': 'Türkçe',
  };

  /// Языки телефона, для которых перевода нет, но русский обычно понятнее английского.
  static const _preferRussian = {'kk', 'ky', 'tg', 'tk', 'be'};

  /// Какой язык приложения показать при таком языке телефона: свой, если перевод есть,
  /// иначе английский (а для языков из [_preferRussian] — русский).
  static String resolveCode(String code) {
    if (_all.containsKey(code)) return code;
    return _preferRussian.contains(code) ? 'ru' : 'en';
  }

  /// Надписи по коду языка — там, где нет экрана (например, для уведомления о звонке).
  static S byCode(String code) => _all[resolveCode(code)]!;

  static final supportedLocales = [for (final code in _all.keys) Locale(code)];

  /// Выбор языка по языку телефона — для `MaterialApp.localeResolutionCallback`.
  static Locale resolveLocale(Locale? device, Iterable<Locale> supported) =>
      Locale(resolveCode(device?.languageCode ?? 'en'));

  // Вход
  String get tagline;
  String get server;
  String get number;
  String get password;
  String get signIn;
  String get signInQr;
  String get qrHint;
  String get fieldRequired;

  // Нижнее меню
  String get tabDial;
  String get tabHistory;
  String get tabContacts;
  String get tabMore;

  // Набор номера
  String online(String number);
  String get call;
  String get calling;

  // История
  String get history;
  String get filterAll;
  String get filterMissed;
  String get missed;

  /// Что означает значок в строке истории — для озвучки экрана (на глаз это видно по стрелке). У пропущенного
  /// значок не называется: «пропущен» и так написано в строке.
  String get historyIncoming;
  String get historyOutgoing;
  String minutes(int n);
  String get yesterday;

  // Контакты
  String get contacts;
  String get searchHint;
  String get employees;
  String get departments;
  String get statusFree;
  String get statusBusy;
  String get statusOffline;
  String get group;
  String get nothingFound;

  // Звонок
  String get incomingCall;

  /// Входящий видеозвонок — только для названия экрана в озвучке («Входящий видеозвонок: Анна»). Видимая подпись
  /// на экране входящего и в уведомлении — короткая, [videoCall].
  String get incomingVideoCall;

  /// Исходящий вызов, пока не ответили, — для названия экрана в озвучке («Вызов: Анна»), без многоточия.
  String get outgoingCall;

  /// То же с видео («Видеовызов: Анна»): отличается от входящего видео ([videoCall]).
  String get outgoingVideoCall;
  String get unknownCaller;
  String get decline;
  String get accept;
  String get answerVerb;
  String get silent;
  String get secureHd;

  /// Подписи кнопок разговора — обычные слова, без мягких переносов: они же идут в озвучку, в окно звука и
  /// в окно перевода. Где длинную подпись можно перенести под самой кнопкой — см. [buttonLabel].
  String get mic;
  String get keypad;
  String get speaker;
  String get soundOutput;
  String get outputEarpiece;
  String get outputBluetooth;
  String get outputWired;
  String get hold;
  String get onHold;

  /// Подпись карточки второго звонка, который звонит во время разговора.
  String get secondCall;

  /// Кнопка «поменять местами» текущий разговор и разговор на удержании.
  String get swapCalls;

  /// Перевод с консультацией: кнопка в окне перевода «сначала поговорить с тем, кому переводим».
  String get talkFirst;

  /// Кнопка «соединить» текущего собеседника с удержанным (и уйти из разговора).
  String get connectCalls;

  /// Кнопка «объединить» оба разговора в конференцию и подпись самого звонка-конференции.
  String get mergeCalls;
  String get conference;

  /// Запись разговора: кнопка «записать» и пометка «идёт запись».
  String get record;
  String get recordingOn;

  /// Видеозвонок: название и кнопки камеры на его экране. [cameraOn] и [cameraOff] — состояние камеры для
  /// озвучки («Камера включена»), как [micOn] и [micMuted] у микрофона, а не действие кнопки.
  String get videoCall;
  String get cameraOn;
  String get cameraOff;
  String get switchCamera;

  /// АТС не соединила двух собеседников.
  String get failConnect;
  String get inCall;
  String get transfer;
  String get addCall;
  String get hangUp;

  // Настройки
  String get settings;
  String get style;
  String get theme;
  String get themeSystem;
  String get themeLight;
  String get themeDark;
  String get themeAlwaysDark;
  String get language;
  String get langSystem;
  String get account;
  String get signOut;
  String get demo;
  String get demoIncoming;
  String get demoNote;
  // Вход: ход и ошибки
  String get tryDemo;
  String get insecureServer;
  // Ссылка настройки (QR-код от администратора)
  String get setupFilled;
  String get setupSignedIn;
  String get pasteSetup;
  String get noSetupInClipboard;

  /// Сканер QR-кода: подсказка на экране камеры.
  String get scanHint;

  /// В прочитанном QR-коде нет ссылки настройки.
  String get scanNotSetup;

  /// Камеры нет или к ней не дали доступ.
  String get scanNoCamera;
  String get signingIn;
  String get errAuth;
  String get errNetwork;
  String get errOther;

  // Связь с АТС
  String linkConnecting(String number);
  String linkOffline(String number);
  String linkAuth(String number);

  // Пустые списки
  String seconds(int n);
  String get historyEmpty;

  // Почему звонок не удался
  String get failBusy;
  String get failRejected;
  String get failNoAnswer;
  String get failUnavailable;
  String get failMic;
  String get failOffline;
  String get failOther;

  // Ответ на входящий и значки
  String get swipeUpToAnswer;
  String get swipeDownToDecline;
  String get slideToAnswer;
  String get answerBy;
  String get answerButtons;
  String get answerSwipe;
  String get answerSlider;
  String get iconSet;
  String get iconsOutlined;
  String get iconsFilled;
  String get iconsRounded;

  // Звонки в фоне
  String get background;
  String get backgroundOn;
  String get backgroundOff;
  String get backgroundNote;

  /// Режим «будить по звонку» (push): заголовок и пояснение.
  String get pushWake;
  String get pushWakeNote;

  /// Пробный режим «Системные звонки»: телефон знает о звонках приложения (гарнитура, машина, сотовый звонок).
  String get systemCalls;
  String get systemCallsNote;
  String get batteryAsk;
  String get batteryOk;
  String get autostartAsk;
  String get autostartNote;
  String get notifAsk;
  String get notifNote;
  String get missedCallTitle;
  String missedCallsTitle(int count);
  String get fullScreenAsk;
  String get fullScreenNote;
  String get tabHome;
  String get tabKeypad;
  String get today;
  String get yesterdayTitle;
  String get earlier;
  String get answerAuto;
  String get appIcon;

  // О приложении и проверка обновлений
  String get about;
  String versionLabel(String version);
  String get checkUpdates;
  String get updateNote;
  String get upToDate;
  String updateAvailable(String version);
  String get openDownload;
  String get updateFailed;

  // Журнал сбоев: кнопка в «О приложении» и сообщение после копирования
  String get copyLog;
  String get logCopied;

  // Контакты, перевод, «Не беспокоить»
  String get answerPill;
  String get newContact;
  String get editContact;
  String get contactName;
  String get save;
  String get delete;

  /// Сообщение после удаления контакта и кнопка в нём, возвращающая контакт.
  String get contactDeleted;
  String get undo;
  String get cancel;
  String get noContacts;
  String get showPhoneContacts;
  String get fromPhone;

  /// Телефон не дал читать контакты (человек отказал сейчас или раньше).
  String get contactsDenied;

  /// Заголовок своих контактов, когда ниже идёт справочник сотрудников с АТС.
  String get myContacts;
  String get phoneContactsTitle;
  String get transferTitle;
  String get transferHint;
  String get dnd;
  String get dndNote;
  String get ringtone;
  String get ringtoneDefault;
  String get ringVibration;
  String dndStatus(String number);

  /// Общие «Включено» и «Выключено» для переключателей настроек.
  String get switchOn;
  String get switchOff;

  // Названия кнопок-значков для озвучки экрана (на экране этих слов нет).

  /// «Стереть» последнюю цифру набранного номера.
  String get backspace;

  // Подсказки озвучки к нажатию: что сделает нажатие или долгое нажатие, если это не видно из названия.

  /// Долгое нажатие на «Стереть» стирает весь номер.
  String get eraseAll;

  /// Долгое нажатие на «0» ставит «+».
  String get typePlus;

  /// Нажатие «Позвонить» при пустом поле подставляет последний набранный номер (звонок — вторым нажатием).
  String get fillLastNumber;

  /// «Глаз» в поле пароля.
  String get showPassword;
  String get hidePassword;

  /// Закрыть клавиши донабора во время разговора.
  String get hideKeypad;

  /// Кнопка микрофона в разговоре: что с ним сейчас.
  String get micOn;
  String get micMuted;

  /// Поле «Сервер» заполнено, но это не адрес АТС.
  String get badServer;

  /// Перевести или соединить звонок с заблокированного экрана нельзя.
  String get unlockFirst;

  /// Касание не принято: поверх SADO чужое окно.
  String get coveredByOtherApp;

  /// Вопрос при выходе: удалить ли свои контакты с телефона.
  String get signOutContacts;
  String get signOutContactsNote;
  String get signOutErase;
  String get signOutKeep;

  /// Выход из учётной записи не удался (например, телефон не дал стереть сохранённый пароль).
  String get signOutFailed;

  String styleName(SadoStyleId id);
}

class _SDelegate extends LocalizationsDelegate<S> {
  const _SDelegate();

  @override
  bool isSupported(Locale locale) => S._all.containsKey(locale.languageCode);

  @override
  Future<S> load(Locale locale) => SynchronousFuture<S>(S.byCode(locale.languageCode));

  @override
  bool shouldReload(_SDelegate old) => false;
}

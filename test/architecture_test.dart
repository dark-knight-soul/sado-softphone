import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Слои приложения и кого каждому из них можно подключать (сверху вниз — от нижнего к верхнему).
///
///  - `core` — модели, тема, переводы, общие виджеты, настройки приложения: ни от кого не зависит;
///  - `sip` — движок звонков: знает только `core`;
///  - `platform` — связь с телефоном: узкие договоры (служба звонков, система звонков, push, ссылки,
///    настройки телефона), у каждого свой провайдер в своём файле, адресная книга: `core` и `sip`;
///  - `session` — кто вошёл и связь с АТС: учётная запись, владелец движка, пароль, сведения о push,
///    «сон» в режиме «будить по звонку». Только то, что нужно всем возможностям, поэтому лежит ниже них;
///    нужное одной возможности лежит в её `state/`;
///  - `features` — экраны и состояние по возможностям приложения: всё, кроме `app`;
///  - `app` — сборка приложения целиком: можно всё.
///
/// Чего этот тест не видит. Все правила ниже смотрят на строки `import`, а не на то, чем код пользуется.
/// Если файл из `state/` отдаст движок звонков через свой провайдер, экран доберётся до него без единой
/// запрещённой строки `import` — и тест этого не заметит. Такое ловится только чтением кода: провайдеры
/// для экранов отдают готовое состояние и команды, а не сам движок.
const _allowed = <String, Set<String>>{
  'core': {'core'},
  'sip': {'core', 'sip'},
  'platform': {'core', 'sip', 'platform'},
  'session': {'core', 'sip', 'platform', 'session'},
  'features': {'core', 'sip', 'platform', 'session', 'features'},
  'app': {'core', 'sip', 'platform', 'session', 'features', 'app'},
};

/// Какая возможность (`features/<имя>/`) какую может подключать. Себя — всегда, остальное — только по этой
/// таблице. Стрелки идут в одну сторону, кругов нет:
///
/// ```
/// dialer ──► calls ──► history ──► contacts
///    │         └──────────────────────▲
///    └────────────────────────────────┤
/// settings ──► calls, contacts        │
/// account (ни от кого не зависит)
/// ```
///
///  - `contacts` и `account` — основание: других возможностей не знают. «Позвонить» экрану контактов
///    передаёт главный экран (`app/home_shell.dart`); у `account` — экран входа и ссылка настройки;
///  - `history` берёт у контактов имена и окно «сохранить контакт»;
///  - `calls` берёт у контактов имена и возможности АТС (из справочника), а в историю пишет звонки;
///  - `dialer` начинает звонки, сохраняет номера в контакты и помнит номер, пришедший по ссылке `tel:`;
///  - `settings` — включает показ контактов телефона и «Системные звонки», показывает пробный входящий.
const _featureMayImport = <String, Set<String>>{
  'account': {},
  'contacts': {},
  'history': {'contacts'},
  'calls': {'contacts', 'history'},
  'dialer': {'calls', 'contacts'},
  'settings': {'calls', 'contacts'},
};

/// Круги подключений между файлами, о которых известно и которые уберут отдельно. Новых кругов быть не должно;
/// когда круг из этого списка исчезнет, тест попросит убрать и запись. Сейчас таких кругов нет.
const _knownFileCycles = <({Set<String> files, String why})>[];

/// Файлы, которым пока можно отдавать чужие объявления через `export`. В остальных местах всё подключается
/// напрямую: по строкам `import` должно быть видно, откуда что взялось. Сейчас таких файлов нет — ни в
/// приложении, ни в движке звонков.
const _knownReExports = <String, String>{};

/// Что экраны (`features/*/ui/`) и сборка приложения (`app/`) могут подключать из `session/`. Список —
/// разрешающий: всё, чего в нём нет (владелец движка, сам `engineProvider`, хранилище пароля, передача
/// сведений о push и то, что появится в `session/` позже), экранам закрыто, пока файл не внесут сюда явно.
/// Из `sip/` им можно только модели (`sip/models/`) — ни договор `CallEngine`, ни имитацию, ни настоящий
/// движок. Так по строкам `import` видно, что экран движком не управляет: он берёт готовое состояние.
const _sessionForScreens = <String, String>{
  'session/session_controller.dart': 'кто вошёл, вход и выход',
  'session/link_controller.dart': 'состояние связи с АТС',
  'session/push_info_controller.dart': 'есть ли на телефоне push — для настроек',
};

/// Что экраны (`features/*/ui/`) и сборка приложения (`app/`) могут подключать из `platform/`. Список
/// разрешающий, по файлам: узкий провайдер — свой файл рядом с договором, поэтому экран, которому нужны настройки
/// телефона, не получает вместе с ними фоновую службу звонка (`callServiceProvider`), систему звонков
/// (`phoneCallSystemProvider`) или push (`phonePushProvider`). Ими пользуется состояние (`features/*/state/`,
/// `session/`), а экран берёт у него готовое. Адресной книги здесь тоже нет: экраны берут контакты телефона
/// у `phoneContactListProvider`. Если разрешением никто больше не пользуется, тест попросит убрать запись.
const _platformForScreens = <String, String>{
  'platform/phone_settings_provider.dart': 'разрешения, мелодия и значок — строки экрана настроек',
  'platform/phone_settings.dart': 'договор настроек телефона: что ответил телефон про мелодию (RingSettings)',
  'platform/phone_window_provider.dart':
      'окно приложения: разблокировать телефон перед переводом (экран звонка), не показывать открытый пароль '
      'на снимках экрана (экран входа)',
  'platform/phone_links_provider.dart':
      'сканер QR-кода (экран входа), страница выпуска в браузере («О приложении»), входящие ссылки '
      '(app/links_bridge.dart)',
  'platform/phone_links.dart': 'договор ссылок: чем кончилось сканирование QR-кода (QrScan) — экран входа',
};

/// Исключения из [_sessionForScreens] — по одному файлу сборки приложения, каждое со своей причиной. Экранам
/// исключений нет. Если файл перестал подключать то, что ему здесь разрешено, тест попросит убрать запись.
const _sessionExceptions = <String, Map<String, String>>{
  'app/bootstrap.dart': {
    'session/engine_provider.dart':
        'запуск — единственное место, которому положено будить движок: он держит его в списке фоновой работы',
    'session/push_sleep_controller.dart': 'сон в режиме «будить по звонку» — тоже строка списка фоновой работы',
  },
  'app/overrides.dart': {
    'session/account_data.dart': 'сборка подставляет, что стирается при выходе из учётной записи',
    'session/call_in_progress_provider.dart': 'сборка подставляет ответ «идёт ли звонок» из calls/',
  },
};

/// Что слои ниже экранов (`sip`, `platform`, `session`) могут брать из `core/`. В core лежит и общее для всех
/// (модели, чистые помощники), и нужное только экранам (тема, общие виджеты, переводы), и то, что держится
/// на Riverpod (настройки, хранилище, помощник подписки). Список разрешающий: путь с «/» на конце — папка
/// целиком, иначе — один файл. Нужно ещё что-то — внесите строку с причиной.
const _coreForLayer = <String, Map<String, String>>{
  'sip': {
    'core/models/': 'модели: учётная запись, контакт, сведения о push',
    'core/utils/': 'чистые помощники: номер телефона, форматирование (кроме закрытого ниже)',
    'core/diagnostics/diagnostics_log.dart': 'журнал сбоев — чистый Dart',
  },
  'platform': {
    'core/models/': 'модели: контакт, сведения о push',
    'core/utils/': 'помощники: номер телефона, форматирование, подписки внутри провайдеров',
    'core/diagnostics/diagnostics_log.dart': 'журнал сбоев: отказы телефона на границе с Kotlin',
  },
  'session': {
    'core/models/': 'модели: учётная запись, сведения о push',
    'core/utils/': 'помощники, в том числе подписки внутри провайдеров (ref_listen.dart)',
    'core/storage/': 'хранилище настроек: где лежит сохранённая учётная запись',
    'core/diagnostics/diagnostics_log.dart': 'журнал сбоев: сбои входа и подключения к АТС',
  },
};

/// Файлы внутри разрешённых папок, которые слою всё же закрыты.
const _coreDeniedForLayer = <String, Map<String, String>>{
  'sip': {
    'core/utils/ref_listen.dart': 'помощник подписки внутри провайдеров Riverpod, а движок про Riverpod не знает',
  },
};

/// Исключения из списка выше — по одному файлу, каждое со своей причиной. Если файл перестал подключать то,
/// что ему здесь разрешено, тест попросит убрать запись.
///
/// Настройки (`core/settings/settings_controller.dart`) — это и поведение (звонки в фоне, «будить по звонку»),
/// и оформление (стиль, тема, значки). Слою session нужно только поведение, но файл один; разделить его —
/// отдельная задача. Material с ним не приходит: тема и имена стилей в настройках — свои перечни без Material.
const _coreExceptions = <String, Map<String, String>>{
  'session/engine_owner.dart': {
    'core/settings/settings_controller.dart': 'подключаться ли с push: звонки в фоне и режим «будить по звонку»',
  },
  'session/push_info_controller.dart': {
    'core/settings/settings_controller.dart': 'спрашивать ли телефон о push: выбран ли режим «будить по звонку»',
  },
};

/// Пакеты оформления: виджеты Material и Cupertino. Ниже экранов они не нужны — хватает flutter/foundation.dart
/// и flutter/widgets.dart.
bool _isDesign(String package) =>
    package.startsWith('package:material_ui/') ||
    package.startsWith('package:cupertino_ui/') ||
    package == 'package:flutter/material.dart' ||
    package == 'package:flutter/cupertino.dart';

/// Пакеты Riverpod: движок звонков про них не знает.
bool _isRiverpod(String package) =>
    package.startsWith('package:flutter_riverpod/') ||
    package.startsWith('package:riverpod/') ||
    package.startsWith('package:hooks_riverpod/');

/// Файлы, которые можно подключать только из перечисленных мест, каждое — со своей причиной (тестам можно
/// всё: они не в lib). Так по строкам `import` видно, что владелец движка один, движки создаёт только фабрика,
/// телефон для учётной записи выбирает одно место, а возможности (`features/`) ни владельца, ни имитации,
/// ни фабрики не знают. Настоящий движок (`sip/real/`)
/// закрыт отдельным правилом ниже.
const _onlyImportedBy = <String, Map<String, String>>{
  'session/engine_owner.dart': {
    'session/engine_provider.dart': 'отдаёт движок того, кто вошёл: спрашивает его у владельца',
    'session/session_controller.dart': 'вход: владелец готовит движок и проверяет пароль на АТС',
    'session/push_registration.dart': 'сообщить АТС сведения о push — значит зарегистрироваться заново',
    'session/push_sleep_controller.dart': 'сон в режиме «будить по звонку»: усыпить и разбудить движок',
  },
  'session/engine_factory_provider.dart': {
    'session/engine_owner.dart': 'движки создаёт только владелец — через фабрику',
  },
  'sip/demo_engine.dart': {
    'session/engine_factory_provider.dart': 'фабрика: учётной записи демонстрации — имитация',
    'sip/real_engine_web.dart': 'заглушка настоящего движка в браузере построена на имитации',
  },
  'sip/real_engine_io.dart': {
    'session/engine_factory_provider.dart': 'фабрика выбирает настоящий движок там, где он собирается',
  },
  'sip/real_engine_web.dart': {'session/engine_factory_provider.dart': 'фабрика выбирает заглушку в браузере'},
  // Телефон для учётной записи (у демонстрации — заменители) выбирает только session/account_phone.dart.
  // Возьми кто-то эти провайдеры напрямую — демонстрация снова начала бы уведомлять о пропущенных,
  // сообщать системе телефона о ненастоящих звонках и регистрировать push.
  'platform/call_service_provider.dart': {
    'session/account_phone.dart': 'выбор службы звонка по учётной записи (у демонстрации — без пропущенных)',
  },
  'platform/phone_call_system_provider.dart': {
    'session/account_phone.dart': 'выбор системы звонков по учётной записи (у демонстрации — «ничего нет»)',
  },
  'platform/phone_push_provider.dart': {
    'session/account_phone.dart': 'выбор push по учётной записи (у демонстрации push нет)',
    'session/push_sleep_controller.dart':
        'push «проснись» — событие самого телефона, а не учётной записи; в демонстрации режим не действует '
        '(activePushInfoProvider — null), и сон этого события не ждёт',
    'features/calls/state/call_notifications_bridge.dart':
        'push «проснись» — событие самого телефона: службу он поднимает, кто бы ни вошёл, и убрать лишнюю нужно '
        'и без учётной записи, и в демонстрации',
  },
  'platform/demo_call_service.dart': {
    'session/account_phone.dart': 'служба звонка демонстрации подставляется только здесь',
  },
};

/// Где можно проверять, демонстрация ли это (`isDemo`), — с причиной. Демонстрацию не проверяют флагами по всему
/// коду, а подставляют ей реализации — как движок: имитацию выбирает фабрика движков, а пароль, push, службу
/// звонка и систему звонков — session/account_phone.dart. Остались решения о том, что показать человеку, и о
/// содержимом самой демонстрации. Нужна новая проверка — сначала подумайте о подстановке. Если файл больше не
/// проверяет isDemo, тест попросит убрать запись.
const _isDemoAllowed = <String, String>{
  'core/models/account.dart': 'само определение: в поле «Сервер» слово demo',
  'session/engine_factory_provider.dart': 'выбор движка: демонстрации — имитация',
  'session/account_phone.dart': 'выбор заменителей: пароль, push, служба звонка, система звонков',
  'features/calls/state/call_notifications_bridge.dart':
      'что показать в шторке: «на связи» у демонстрации нет — связи с АТС нет. Подставить службу, у которой '
      '«на связи» значит «убрать», можно, но тогда шторку убирали бы при каждой смене связи',
  'features/contacts/state/directory_data.dart':
      'у демонстрации нет сервера — адрес справочника не из чего строить (иначе спросили бы сервер «demo»)',
  'features/contacts/state/phone_contact_list_controller.dart':
      'показывать ли контакты телефона (и строку в настройках): в демонстрации — только образец',
  'features/contacts/state/contacts_controller.dart': 'образец контактов, на телефон не сохраняется',
  'features/history/state/history_controller.dart': 'образец истории, на телефон не сохраняется',
  'features/settings/ui/settings_screen.dart':
      'какие разделы показать: «Звонки в фоне» у настоящей учётной записи, «Демонстрация» — у демонстрации',
  'features/settings/ui/widgets/general_section.dart': 'показывать ли строки мелодии входящих',
};

// Директива может занимать несколько строк (условное подключение) и стоять в любых кавычках.
final _directive = RegExp(r'''^\s*(import|export)\s+([^;]+);''', multiLine: true);
final _quoted = RegExp(r'''['"]([^'"]+\.dart)['"]''');

/// Любой класс с родителем: `class Имя extends Родитель`.
final _subclass = RegExp(r'class\s+(\w+)\s+extends\s+(\w+)');

/// Родители, с которых начинается класс состояния Riverpod: Notifier, AsyncNotifier, StreamNotifier
/// (и их старые AutoDispose- и Family-варианты).
final _riverpodNotifier = RegExp(r'^(AutoDispose)?(Family)?(Async|Stream)?Notifier$');

/// Имена всех классов состояния в [files]: наследники Notifier из Riverpod и наследники этих наследников
/// (`class B extends AController` — тоже класс состояния, хотя слова Notifier в его строке нет).
Set<String> _notifierClasses(Iterable<File> files) {
  final parentOf = <String, String>{
    for (final file in files)
      for (final m in _subclass.allMatches(file.readAsStringSync())) m.group(1)!: m.group(2)!,
  };
  final found = <String>{
    for (final entry in parentOf.entries)
      if (_riverpodNotifier.hasMatch(entry.value)) entry.key,
  };
  // Повторяем, пока находятся новые наследники: цепочка может быть длиннее одного шага.
  while (true) {
    final more = {
      for (final entry in parentOf.entries)
        if (found.contains(entry.value) && !found.contains(entry.key)) entry.key,
    };
    if (more.isEmpty) return found;
    found.addAll(more);
  }
}

/// Провайдер класса состояния: `final имяProvider = NotifierProvider<Класс, …>`.
final _notifierProvider = RegExp(r'final\s+(\w+)\s*=\s*\w*NotifierProvider(?:\.\w+)?<\s*(\w+)\s*,');

/// Путь файла от папки `lib` (с прямыми косыми чертами).
String _own(File file) {
  final path = file.path.replaceAll(r'\', '/');
  return path.substring(path.indexOf('lib/') + 4);
}

/// Пути всех файлов, которые подключает [file] из своего же приложения (от папки `lib`).
/// [only] — учитывать только `import` или только `export`; по умолчанию — и то и другое.
Iterable<String> _ownImports(File file, {String? only}) sync* {
  final dir = file.absolute.parent.uri;
  for (final directive in _directive.allMatches(file.readAsStringSync())) {
    if (only != null && directive.group(1) != only) continue;
    for (final m in _quoted.allMatches(directive.group(2)!)) {
      final target = m.group(1)!;
      if (target.startsWith('dart:')) continue;
      if (target.startsWith('package:')) {
        if (target.startsWith('package:sado/')) yield target.substring('package:sado/'.length);
        continue;
      }
      final resolved = dir.resolve(target).path;
      yield resolved.substring(resolved.lastIndexOf('/lib/') + '/lib/'.length);
    }
  }
}

/// Чужие пакеты, которые подключает [file] (`package:…`, кроме своего приложения; `dart:` не в счёт).
Iterable<String> _packageImports(File file) sync* {
  for (final directive in _directive.allMatches(file.readAsStringSync())) {
    for (final m in _quoted.allMatches(directive.group(2)!)) {
      final target = m.group(1)!;
      if (target.startsWith('package:') && !target.startsWith('package:sado/')) yield target;
    }
  }
}

/// Подключения всех файлов lib: свои файлы и чужие пакеты — для проверок «по цепочке».
typedef _ImportGraph = ({Map<String, Set<String>> own, Map<String, Set<String>> packages});

/// Цепочка подключений от [start] до чужого пакета, для которого [bad] отвечает true:
/// `[start, b.dart, c.dart, package:x/x.dart]`; null — такого пути нет.
List<String>? _chainTo(String start, _ImportGraph graph, bool Function(String package) bad) {
  final parent = <String, String?>{start: null};
  final queue = [start];
  for (var i = 0; i < queue.length; i++) {
    final node = queue[i];
    for (final package in graph.packages[node] ?? const <String>{}) {
      if (!bad(package)) continue;
      final chain = [package];
      for (String? at = node; at != null; at = parent[at]) {
        chain.insert(0, at);
      }
      return chain;
    }
    for (final next in graph.own[node] ?? const <String>{}) {
      if (parent.containsKey(next)) continue;
      parent[next] = node;
      queue.add(next);
    }
  }
  return null;
}

/// Тело провайдера [name] в [text]: всё между первой «{» после `name =` и парной ей «}»; пусто — не нашли.
String _bodyOf(String text, String name) {
  final start = RegExp('\\b$name\\s*=').firstMatch(text);
  if (start == null) return '';
  final open = text.indexOf('{', start.end);
  if (open < 0) return '';
  var depth = 0;
  for (var i = open; i < text.length; i++) {
    if (text[i] == '{') depth++;
    if (text[i] == '}' && --depth == 0) return text.substring(open + 1, i);
  }
  return '';
}

/// Начало обработчика ошибки: `catch (…)`, `} on Тип {` (без catch), `.catchError(` и `onError: (`.
final _handlerStart = RegExp(r'\bcatch\s*\(|\}\s*on\s+[A-Z]\w*(?:<[^>]*>)?\s*\{|\.catchError\(|\bonError:\s*\(');

/// Обработчики ошибок в [text]: номер строки, где обработчик начинается, и его тело (у однострочного — остаток
/// строки).
///
/// Блок находим по отступам, а не по скобкам: код отформатирован `dart format` (это проверяет CI), поэтому тело —
/// строки с отступом больше, чем у строки начала, до первой строки на её отступе, которая начинается с
/// закрывающей скобки. Скобки в комментариях и строках («(» в пояснении, «}» в сообщении) так ничего не сбивают.
List<({int line, String body})> _errorHandlers(String text) {
  final lines = text.split('\n');
  final found = <({int line, String body})>[];
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final trimmed = line.trimLeft();
    if (trimmed.startsWith('//')) continue;
    // Код строки без пояснения в конце.
    final comment = line.indexOf(' //');
    final code = (comment < 0 ? line : line.substring(0, comment)).trimRight();
    final start = _handlerStart.firstMatch(code);
    if (start == null) continue;
    final rest = line.substring(start.start);
    // `.catchError(…)`, закрытый на той же строке, — однострочный, даже если строка кончается «{» чего-то другого
    // (`f().catchError((Object _) => false).then((_) {`).
    if (start.group(0) == '.catchError(') {
      final close = _closingParen(code, start.end - 1);
      if (close >= 0) {
        found.add((line: i + 1, body: code.substring(start.start, close + 1)));
        continue;
      }
    }
    // Тело на следующих строках: блок `{ … }` или аргументы `.catchError(` с переносом.
    final closer = code.endsWith('{') ? '}' : (code.endsWith('(') ? ')' : null);
    if (closer == null) {
      found.add((line: i + 1, body: rest));
      continue;
    }
    final indent = line.length - trimmed.length;
    final body = StringBuffer()..writeln(rest);
    for (var j = i + 1; j < lines.length; j++) {
      final next = lines[j];
      final nextTrimmed = next.trimLeft();
      if (nextTrimmed.startsWith(closer) && next.length - nextTrimmed.length <= indent) break;
      body.writeln(next);
    }
    found.add((line: i + 1, body: body.toString()));
  }
  return found;
}

/// Парная «)» для «(» в позиции [open] одной строки кода; -1 — скобка закрывается на другой строке.
/// Скобки внутри строк в кавычках не считаются.
int _closingParen(String code, int open) {
  var depth = 0;
  String? quote;
  for (var i = open; i < code.length; i++) {
    final c = code[i];
    if (quote != null) {
      if (c == r'\') {
        i++;
      } else if (c == quote) {
        quote = null;
      }
      continue;
    }
    if (c == "'" || c == '"') {
      quote = c;
    } else if (c == '(') {
      depth++;
    } else if (c == ')' && --depth == 0) {
      return i;
    }
  }
  return -1;
}

/// Запись в журнал сбоев: напрямую (`diagnosticsLog.error(…)`) или через журнал, взятый у провайдера
/// (`final log = ref.read(diagnosticsLogProvider)` → `log.error(…)`).
final _journalWrite = RegExp(r'\b(?:diagnosticsLog|log)\.(?:error|note)\(');

/// Пометка «сюда журнал не нужен» — с причиной.
final _noJournalMark = RegExp(r'//\s*без журнала:\s*\S');

/// Файлы, где обработчики ошибок пишут в журнал через свой `_report(…)`: он же сообщает и в отладочную консоль.
/// Тест проверяет, что `_report` в этих файлах действительно пишет в журнал.
const _reportsToJournal = <String, String>{
  'platform/android_call_keeper.dart': 'отказы телефона: журнал и подробности для отладочной консоли',
  'platform/android_phone_book.dart': 'отказы адресной книги: журнал и подробности для отладочной консоли',
};

/// Тело `_report` в файле: от объявления до «}» на его отступе; пусто — не нашли.
String _reportBody(String text) {
  final start = RegExp(r'^( *)(?:static )?void _report\(', multiLine: true).firstMatch(text);
  if (start == null) return '';
  final end = text.indexOf('\n${start.group(1)}}', start.end);
  return end < 0 ? '' : text.substring(start.end, end);
}

/// Возможность, которой принадлежит файл (`features/<имя>/…`), или null — файл не из возможностей.
String? _featureOf(String own) {
  final parts = own.split('/');
  return parts.length >= 3 && parts.first == 'features' ? parts[1] : null;
}

/// Группы файлов, которые подключают друг друга по кругу (в каждой группе — два файла и больше).
/// Алгоритм Тарьяна: одна группа — один «узел» из взаимно достижимых файлов.
List<Set<String>> _cycles(Map<String, Set<String>> graph) {
  final index = <String, int>{};
  final low = <String, int>{};
  final stack = <String>[];
  final onStack = <String>{};
  final found = <Set<String>>[];
  var counter = 0;

  void visit(String node) {
    index[node] = low[node] = counter++;
    stack.add(node);
    onStack.add(node);
    for (final next in graph[node] ?? const <String>{}) {
      if (!graph.containsKey(next)) continue;
      if (!index.containsKey(next)) {
        visit(next);
        if (low[next]! < low[node]!) low[node] = low[next]!;
      } else if (onStack.contains(next) && index[next]! < low[node]!) {
        low[node] = index[next]!;
      }
    }
    if (low[node] == index[node]) {
      final group = <String>{};
      while (true) {
        final top = stack.removeLast();
        onStack.remove(top);
        group.add(top);
        if (top == node) break;
      }
      if (group.length > 1 || (graph[node]?.contains(node) ?? false)) found.add(group);
    }
  }

  for (final node in graph.keys) {
    if (!index.containsKey(node)) visit(node);
  }
  return found;
}

String _sorted(Iterable<String> items) => (items.toList()..sort()).join(', ');

/// `push_sleep_controller` → `PushSleepController`.
String _pascal(String snake) => [
  for (final part in snake.split('_'))
    if (part.isNotEmpty) part[0].toUpperCase() + part.substring(1),
].join();

void main() {
  final lib = Directory('lib');
  final files = lib.listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart')).toList();
  final _ImportGraph graph = (
    own: {for (final file in files) _own(file): _ownImports(file).toSet()},
    packages: {for (final file in files) _own(file): _packageImports(file).toSet()},
  );
  final known = {for (final file in files) _own(file)};

  test('слои не подключают то, что лежит выше них', () {
    final problems = <String>[];
    for (final file in files) {
      final own = _own(file);
      final layer = own.split('/').first;
      if (own == 'main.dart') continue; // точка входа, ей можно всё
      final allowed = _allowed[layer];
      if (allowed == null) {
        problems.add('$own лежит в папке «$layer», которой нет среди слоёв — добавьте её в правила этого теста');
        continue;
      }
      for (final target in _ownImports(file)) {
        final targetLayer = target.split('/').first;
        if (targetLayer.endsWith('.dart')) {
          problems.add('$own подключает $target — точку входа подключать нельзя');
        } else if (!allowed.contains(targetLayer)) {
          problems.add('$own (слой $layer) подключает $target (слой $targetLayer)');
        }
      }
    }
    expect(problems, isEmpty, reason: problems.join('\n'));
  });

  test('sip, platform и session берут из core только разрешённое', () {
    final problems = <String>[];
    final usedExceptions = <String>{};
    for (final file in files) {
      final own = _own(file);
      final layer = own.split('/').first;
      final allowed = _coreForLayer[layer];
      if (allowed == null) continue;
      final denied = _coreDeniedForLayer[layer] ?? const <String, String>{};
      for (final target in _ownImports(file)) {
        if (!target.startsWith('core/')) continue;
        if (_coreExceptions[own]?.containsKey(target) ?? false) {
          usedExceptions.add('$own → $target');
          continue;
        }
        final why = denied[target];
        if (why != null) {
          problems.add('$own подключает $target — слою $layer это закрыто: $why');
        } else if (!allowed.keys.any((path) => path.endsWith('/') ? target.startsWith(path) : target == path)) {
          problems.add('$own (слой $layer) подключает $target — из core слою можно только: ${_sorted(allowed.keys)}');
        }
      }
    }
    expect(problems, isEmpty, reason: problems.join('\n'));

    // Списки не должны расходиться с кодом: разрешённое существует, исключением кто-то пользуется.
    final missing = [
      for (final rules in [..._coreForLayer.values, ..._coreDeniedForLayer.values, ..._coreExceptions.values])
        for (final path in rules.keys)
          if (!known.any((own) => path.endsWith('/') ? own.startsWith(path) : own == path)) path,
    ];
    expect(missing, isEmpty, reason: 'Этих файлов и папок в lib нет — поправьте списки разрешённого из core: $missing');
    final stale = [
      for (final entry in _coreExceptions.entries)
        for (final target in entry.value.keys)
          if (!usedExceptions.contains('${entry.key} → $target')) '${entry.key} → $target',
    ];
    expect(stale, isEmpty, reason: 'Эти исключения больше не нужны — уберите их из списка:\n${stale.join('\n')}');
  });

  test('ниже экранов (sip, platform, session, state/) Material не доходит ни напрямую, ни по цепочке', () {
    // Ниже экранов хватает flutter/foundation.dart и flutter/widgets.dart: оформление — дело экранов.
    // Смотрим и на то, что подключают подключённые файлы: иначе Material приходит через «безобидный» файл core.
    bool isBelowScreens(String own) =>
        own.startsWith('sip/') ||
        own.startsWith('platform/') ||
        own.startsWith('session/') ||
        (own.startsWith('features/') && own.contains('/state/'));

    final problems = <String>[];
    for (final own in known.where(isBelowScreens)) {
      final chain = _chainTo(own, graph, _isDesign);
      if (chain != null) problems.add(chain.join(' → '));
    }
    expect(problems, isEmpty, reason: 'До Material доходят:\n${problems.join('\n')}');
  });

  test('журнал сбоев — чистый Dart: им может пользоваться любой слой, и движок звонков тоже', () {
    const path = 'core/diagnostics/diagnostics_log.dart';
    expect(known, contains(path));
    expect(graph.own[path], isEmpty, reason: '$path не должен подключать файлы приложения');
    expect(
      graph.packages[path]!.where((package) => !package.startsWith('package:clock/')),
      isEmpty,
      reason: '$path подключает только dart: и package:clock — без Flutter и Riverpod',
    );
  });

  test('владельца движка, фабрики движков и телефона для учётной записи, имитацию подключают только по списку', () {
    final problems = <String>[];
    final used = <String>{};
    for (final file in files) {
      final own = _own(file);
      for (final target in _ownImports(file)) {
        final allowed = _onlyImportedBy[target];
        if (allowed == null) continue;
        if (allowed.containsKey(own)) {
          used.add('$own → $target');
        } else {
          problems.add('$own подключает $target — его подключают только: ${_sorted(allowed.keys)}');
        }
      }
    }
    expect(
      problems,
      isEmpty,
      reason:
          'Движком владеет один владелец (session/engine_owner.dart), создаёт движки одна фабрика '
          '(session/engine_factory_provider.dart), телефон для учётной записи выбирает session/account_phone.dart:'
          '\n${problems.join('\n')}',
    );

    final missing = [
      for (final entry in _onlyImportedBy.entries)
        for (final path in [entry.key, ...entry.value.keys])
          if (!known.contains(path)) path,
    ];
    expect(missing, isEmpty, reason: 'Этих файлов в lib нет — поправьте _onlyImportedBy: $missing');
    final stale = [
      for (final entry in _onlyImportedBy.entries)
        for (final importer in entry.value.keys)
          if (!used.contains('$importer → ${entry.key}')) '$importer → ${entry.key}',
    ];
    expect(
      stale,
      isEmpty,
      reason: 'Эти разрешения больше не нужны — уберите их из _onlyImportedBy:\n${stale.join('\n')}',
    );
  });

  test('возможности подключают друг друга только по таблице', () {
    final problems = <String>[];
    for (final file in files) {
      final own = _own(file);
      final feature = _featureOf(own);
      if (feature == null) continue;
      final allowed = _featureMayImport[feature];
      if (allowed == null) {
        problems.add('$own: возможности «$feature» нет в таблице — добавьте её и решите, что ей можно подключать');
        continue;
      }
      for (final target in _ownImports(file)) {
        final other = _featureOf(target);
        if (other == null || other == feature || allowed.contains(other)) continue;
        problems.add(
          '$own (возможность $feature) подключает $target (возможность $other). '
          'Общее вынесите в слой ниже (session, core) или передайте через app',
        );
      }
    }
    expect(problems, isEmpty, reason: problems.join('\n'));
  });

  test('в таблице возможностей нет кругов', () {
    for (final entry in _featureMayImport.entries) {
      final unknown = entry.value.difference(_featureMayImport.keys.toSet());
      expect(unknown, isEmpty, reason: 'У «${entry.key}» в таблице указаны возможности, которых нет: $unknown');
    }
    final cycles = _cycles(_featureMayImport);
    expect(cycles, isEmpty, reason: 'Возможности зависят друг от друга по кругу: ${cycles.map(_sorted).join(' | ')}');
  });

  test('внутри возможности — только папки state/ и ui/ (части экранов — в ui/widgets/)', () {
    const allowedFolders = {'state', 'ui', 'ui/widgets'};
    final problems = <String>[];
    for (final file in files) {
      final own = _own(file);
      final feature = _featureOf(own);
      if (feature == null) {
        if (own.startsWith('features/')) problems.add('$own лежит прямо в features/ — положите в папку возможности');
        continue;
      }
      final parts = own.split('/');
      final folder = parts.sublist(2, parts.length - 1).join('/');
      if (!allowedFolders.contains(folder)) {
        problems.add(
          folder.isEmpty
              ? '$own лежит прямо в папке возможности: состояние — в state/, экраны и виджеты — в ui/'
              : '$own: папки «$folder» в возможности быть не должно (можно: ${_sorted(allowedFolders)})',
        );
      }
    }
    expect(problems, isEmpty, reason: problems.join('\n'));
  });

  test('состояние (state/) не подключает экраны (ui/)', () {
    final problems = <String>[];
    for (final file in files) {
      final own = _own(file);
      if (!own.contains('/state/')) continue;
      for (final target in _ownImports(file)) {
        if (target.contains('/ui/')) problems.add('$own подключает $target');
      }
    }
    expect(problems, isEmpty, reason: 'Состояние не должно знать про экраны:\n${problems.join('\n')}');
  });

  test('файлы не подключают друг друга по кругу', () {
    final known = {for (final cycle in _knownFileCycles) _sorted(cycle.files): cycle.why};
    final cycles = {for (final group in _cycles(graph.own)) _sorted(group)};

    final fresh = cycles.difference(known.keys.toSet());
    expect(
      fresh,
      isEmpty,
      reason:
          'Файлы подключают друг друга по кругу — вынесите общее в отдельный файл:\n'
          '${fresh.map((c) => '  $c').join('\n')}',
    );
    final gone = known.keys.toSet().difference(cycles);
    expect(
      gone,
      isEmpty,
      reason:
          'Этих кругов больше нет (или они изменились) — обновите список известных исключений:\n'
          '${gone.map((c) => '  $c — ${known[c]}').join('\n')}',
    );
  });

  test('скрытых ре-экспортов нет: всё подключается напрямую', () {
    final problems = <String>[];
    final seen = <String>{};
    for (final file in files) {
      final own = _own(file);
      if (_ownImports(file, only: 'export').isEmpty) continue;
      seen.add(own);
      if (!_knownReExports.containsKey(own)) {
        problems.add('$own отдаёт чужие объявления через export — подключайте их там, где они нужны');
      }
    }
    expect(problems, isEmpty, reason: problems.join('\n'));
    final gone = _knownReExports.keys.toSet().difference(seen);
    expect(gone, isEmpty, reason: 'В этих файлах export больше нет — уберите их из списка исключений: $gone');
  });

  test('имена состояния: класс …Controller, один на файл …_controller.dart, провайдер по имени класса', () {
    final problems = <String>[];
    final checked = files.where((file) => !_own(file).startsWith('sip/')).toList();
    final notifiers = _notifierClasses(checked);
    for (final file in checked) {
      final own = _own(file);
      final text = file.readAsStringSync();
      final name = own.split('/').last;
      final classes = [
        for (final m in _subclass.allMatches(text))
          if (notifiers.contains(m.group(1))) m.group(1)!,
      ];
      if (classes.length > 1) {
        problems.add('$own: в файле несколько классов состояния (${classes.join(', ')}) — у каждого свой файл');
      }
      for (final type in classes) {
        if (!type.endsWith('Controller')) {
          problems.add('$own: класс состояния $type должен называться …Controller');
        }
        if (!name.endsWith('_controller.dart')) {
          problems.add('$own: в файле лежит класс состояния $type — файл должен называться …_controller.dart');
        }
      }
      if (name.endsWith('_controller.dart')) {
        final main = _pascal(name.substring(0, name.length - '.dart'.length));
        if (!classes.contains(main)) {
          problems.add('$own: файл назван по классу $main, но такого класса состояния в нём нет');
        }
      }
      for (final m in _notifierProvider.allMatches(text)) {
        final provider = m.group(1)!;
        final type = m.group(2)!;
        final base = type.endsWith('Controller') ? type.substring(0, type.length - 'Controller'.length) : type;
        final expected = '${base[0].toLowerCase()}${base.substring(1)}Provider';
        if (provider != expected) {
          problems.add('$own: провайдер класса $type должен называться $expected, а не $provider');
        }
      }
    }
    expect(problems, isEmpty, reason: problems.join('\n'));
  });

  test('движок звонков не знает про Riverpod и экраны приложения — ни напрямую, ни по цепочке', () {
    // По цепочке тоже: файл движка может подключить «безобидный» файл core, а тот — Riverpod или Material.
    // Исключений у движка нет.
    final problems = <String>[];
    for (final own in known.where((own) => own.startsWith('sip/'))) {
      final chain = _chainTo(own, graph, (package) => _isRiverpod(package) || _isDesign(package));
      if (chain != null) problems.add(chain.join(' → '));
    }
    expect(problems, isEmpty, reason: 'Движок доходит до Riverpod или Material:\n${problems.join('\n')}');
  });

  test('экраны и сборка приложения берут из sip/ только модели, а из session/ — только разрешённое', () {
    final problems = <String>[];
    final usedExceptions = <String>{};
    for (final file in files) {
      final own = _own(file);
      final isScreen = own.startsWith('app/') || (own.startsWith('features/') && own.contains('/ui/'));
      if (!isScreen) continue;
      for (final target in _ownImports(file)) {
        if (target.startsWith('sip/')) {
          if (!target.startsWith('sip/models/')) {
            problems.add('$own подключает $target — из sip/ экрану можно только модели (sip/models/)');
          }
        } else if (target.startsWith('session/')) {
          if (_sessionForScreens.containsKey(target)) continue;
          if (_sessionExceptions[own]?.containsKey(target) ?? false) {
            usedExceptions.add('$own → $target');
            continue;
          }
          problems.add(
            '$own подключает $target — из session/ экранам и app/ можно только: ${_sorted(_sessionForScreens.keys)}',
          );
        }
      }
    }
    expect(
      problems,
      isEmpty,
      reason:
          'Экрану нужен провайдер из state/ или разрешённый файл session/, а из sip/ — только модели:\n'
          '${problems.join('\n')}',
    );

    // Списки не должны расходиться с кодом: разрешённый файл существует, исключением кто-то пользуется.
    final missing = _sessionForScreens.keys.where((path) => !known.contains(path));
    expect(missing, isEmpty, reason: 'Этих файлов в session/ больше нет — поправьте список разрешённого: $missing');
    final stale = [
      for (final entry in _sessionExceptions.entries)
        for (final target in entry.value.keys)
          if (!usedExceptions.contains('${entry.key} → $target')) '${entry.key} → $target',
    ];
    expect(stale, isEmpty, reason: 'Эти исключения больше не нужны — уберите их из списка:\n${stale.join('\n')}');
  });

  test('экраны и сборка приложения берут из platform/ только разрешённое: телефон — по делу, а не целиком', () {
    final problems = <String>[];
    final used = <String>{};
    for (final file in files) {
      final own = _own(file);
      final isScreen = own.startsWith('app/') || (own.startsWith('features/') && own.contains('/ui/'));
      if (!isScreen) continue;
      for (final target in _ownImports(file)) {
        if (!target.startsWith('platform/')) continue;
        if (_platformForScreens.containsKey(target)) {
          used.add(target);
        } else {
          problems.add(
            '$own подключает $target — из platform/ экранам и app/ можно только: '
            '${_sorted(_platformForScreens.keys)}',
          );
        }
      }
    }
    expect(
      problems,
      isEmpty,
      reason:
          'Фоновая служба, система звонков и push — дело состояния (features/*/state/, session/), а экран берёт '
          'у него готовое:\n${problems.join('\n')}',
    );

    // Списки не должны расходиться с кодом: разрешённое существует и им кто-то пользуется.
    final missing = _platformForScreens.keys.where((path) => !known.contains(path));
    expect(missing, isEmpty, reason: 'Этих файлов в lib нет — поправьте список для platform/: $missing');
    final stale = _platformForScreens.keys.where((path) => !used.contains(path));
    expect(stale, isEmpty, reason: 'Этим разрешением больше никто не пользуется — уберите его: $stale');
  });

  test('библиотеки SIP и WebRTC подключает только настоящий движок', () {
    final problems = <String>[];
    for (final file in files) {
      final path = file.path.replaceAll(r'\', '/');
      if (path.contains('lib/sip/real/')) continue;
      final text = file.readAsStringSync();
      for (final package in ['sip_ua', 'flutter_webrtc']) {
        if (text.contains('package:$package/')) problems.add('$path подключает $package');
      }
    }
    expect(problems, isEmpty, reason: problems.join('\n'));
  });

  test('настоящий движок и связь с Android подключают только их фабрики', () {
    // Остальной код работает с договорами (CallEngine, CallKeeper, PhoneBook и узкие договоры телефона)
    // и не должен зависеть от того, чем они выполнены: тогда имитацию и подделку телефона можно поставить
    // на их место.
    // Любая Android-реализация слоя platform (связь с телефоном, адресная книга и те, что появятся) — только из
    // провайдеров, которые выбирают реализацию.
    const androidChoosers = {'platform/phone_providers.dart', 'platform/phone_book_provider.dart'};
    bool mayImport(String own, String target) {
      if (target.startsWith('sip/real/')) return own.startsWith('sip/real/') || own == 'sip/real_engine_io.dart';
      if (target.startsWith('platform/android_')) return androidChoosers.contains(own);
      return true;
    }

    final problems = <String>[];
    for (final file in files) {
      final own = _own(file);
      for (final target in _ownImports(file)) {
        if (!mayImport(own, target)) problems.add('$own подключает $target');
      }
    }
    expect(
      problems,
      isEmpty,
      reason:
          'Настоящий движок создаёт только sip/real_engine_io.dart, связь с Android (platform/android_*.dart) — '
          'только ${_sorted(androidChoosers)}:\n${problems.join('\n')}',
    );
  });

  test('каналы связи с телефоном открывает только слой platform', () {
    final problems = <String>[];
    for (final file in files) {
      final path = file.path.replaceAll(r'\', '/');
      if (path.contains('lib/platform/')) continue;
      final text = file.readAsStringSync();
      if (text.contains('MethodChannel(') || text.contains('EventChannel(')) problems.add(path);
    }
    expect(problems, isEmpty, reason: 'Канал к телефону вне lib/platform:\n${problems.join('\n')}');
  });

  test('общий «сторож» телефона виден только слою platform: остальным — узкие договоры', () {
    // callKeeperProvider нужен, чтобы подменить телефон целиком (в тестах). Коду приложения он не нужен:
    // каждый берёт провайдер только того дела, которым занят (callServiceProvider, phonePushProvider…, каждый
    // в своём файле platform/…_provider.dart), иначе по строкам кода снова не будет видно, кто чем на телефоне
    // пользуется.
    final problems = <String>[];
    for (final file in files) {
      final own = _own(file);
      if (own.startsWith('platform/')) continue;
      if (file.readAsStringSync().contains('callKeeperProvider')) problems.add(own);
    }
    expect(problems, isEmpty, reason: 'Возьмите узкий провайдер (platform/…_provider.dart):\n${problems.join('\n')}');
  });

  test('события телефона — только подпиской с отпиской, без полей-колбэков', () {
    // Поле вида `void Function()? onAccept` нельзя «отписать»: после закрытия провайдера телефон продолжал бы
    // звать закрытый объект. Событие (PhoneEvent) при подписке возвращает функцию отписки.
    final callbackField = RegExp(
      r'^\s*(?:void Function\([^)]*\)|VoidCallback|ValueChanged<[^>]+>)\?\s+on[A-Z]\w*\s*;',
      multiLine: true,
    );
    final problems = <String>[];
    for (final file in files) {
      final own = _own(file);
      if (!own.startsWith('platform/')) continue;
      if (callbackField.hasMatch(file.readAsStringSync())) problems.add(own);
    }
    expect(problems, isEmpty, reason: 'Замените поле-колбэк на PhoneEvent:\n${problems.join('\n')}');
  });

  test('о событии телефона сообщает только сама связь с телефоном: договоры отдают одну подписку', () {
    // Договор (CallService, PhonePush…) отдаёт событие как PhoneEventListenable — у него нет emit, и код
    // приложения не может «нажать „Ответить“» вместо телефона. Рассылает события только связь с Android;
    // NoopCallKeeper их объявляет, но не рассылает (рассылают подделки в тестах).
    const emitters = {'platform/android_call_keeper.dart'};
    final emit = RegExp(r'\.emit\(');
    final fullEvent = RegExp(r'^\s*PhoneEvent<[^>]*>\s+get\s+on[A-Z]', multiLine: true);
    final emitting = <String>{};
    final exposed = <String>[];
    for (final file in files) {
      final own = _own(file);
      final text = file.readAsStringSync();
      if (emit.hasMatch(text)) emitting.add(own);
      if (fullEvent.hasMatch(text)) exposed.add(own);
    }
    expect(
      emitting.difference(emitters),
      isEmpty,
      reason: 'emit вызывает только связь с телефоном: подпишитесь (listen), а не рассылайте',
    );
    expect(emitting, containsAll(emitters), reason: 'список устарел: android_call_keeper больше не рассылает события');
    expect(
      exposed,
      isEmpty,
      reason: 'В договоре событие — PhoneEventListenable, а не PhoneEvent:\n${exposed.join('\n')}',
    );
  });

  test('пойманная ошибка не пропадает молча: в обработчике запись в журнал или пометка «без журнала: причина»', () {
    // Иначе сбой на телефоне человека не оставляет следа, и по журналу из «О приложении» его не найти.
    // Годится: diagnosticsLog.error/note(…) или log.error/note(…) (журнал от провайдера), rethrow, `_report(…)`
    // в файлах из [_reportsToJournal] — или пометка `// без журнала: причина`.
    final problems = <String>[];
    final reporting = <String>{};
    for (final file in files) {
      final own = _own(file);
      final text = file.readAsStringSync();
      for (final handler in _errorHandlers(text)) {
        final body = handler.body;
        if (_journalWrite.hasMatch(body) || _noJournalMark.hasMatch(body)) continue;
        if (RegExp(r'\brethrow\b').hasMatch(body)) continue;
        if (_reportsToJournal.containsKey(own) && body.contains('_report(')) {
          reporting.add(own);
          continue;
        }
        problems.add('$own:${handler.line}: ${body.split('\n').first.trim()}');
      }
    }
    expect(
      problems,
      isEmpty,
      reason:
          'Запишите сбой в журнал (только место, короткий текст и тип ошибки — без номеров, паролей и текста '
          'ошибки) или поставьте пометку «// без журнала: причина»:\n${problems.join('\n')}',
    );
    for (final entry in _reportsToJournal.entries) {
      final text = File('lib/${entry.key}').readAsStringSync();
      expect(_journalWrite.hasMatch(_reportBody(text)), isTrue, reason: '${entry.key}: _report не пишет в журнал');
    }
    expect(reporting, _reportsToJournal.keys.toSet(), reason: 'список _reportsToJournal устарел');
  });

  test('разбор обработчиков ошибок для правила выше: находит все виды и границы блоков', () {
    // Образец в том виде, в каком его оставляет dart format.
    const sample = r'''
void a() {
  try {
    x();
  } catch (e, stack) {
    diagnosticsLog.error('a', e, stack: stack);
    // Скобка в пояснении: )
    if (y) {
      z('}');
    }
  }
  // Пояснение про catch (e) — это не обработчик.
  try {
    x();
  } on FormatException {
    return;
  }
  unawaited(f().catchError((Object _) {}));
  g().then((_) {
    h();
  }, onError: (Object e, StackTrace stack) {
    // без журнала: так надо
  });
  k().catchError(
    (Object e, StackTrace stack) => log.error('k', e),
  );
  m().catchError((Object _) => false).then((_) {
    diagnosticsLog.note('m', 'не к обработчику');
  });
}
''';
    final handlers = _errorHandlers(sample);
    expect([for (final h in handlers) h.line], [4, 14, 17, 20, 23, 26]);
    final ok = [for (final h in handlers) _journalWrite.hasMatch(h.body) || _noJournalMark.hasMatch(h.body)];
    // Запись в журнал за пределами обработчика (строка 27) ему не засчитывается.
    expect(ok, [true, false, false, true, true, false]);
  });

  test('вне экранов за жизнью приложения следят одним способом — через ref.listenAppLifecycle', () {
    // Помощник (core/utils/ref_listen.dart) сам снимает наблюдателя, когда провайдер закрывается.
    // Виджетам можно по-своему: у них для этого есть dispose().
    final problems = <String>[];
    for (final file in files) {
      final own = _own(file);
      final isState = own.startsWith('platform/') || own.startsWith('session/') || own.contains('/state/');
      if (!isState) continue;
      final text = file.readAsStringSync();
      if (text.contains('WidgetsBindingObserver') || text.contains('.addObserver(')) problems.add(own);
    }
    expect(problems, isEmpty, reason: 'Используйте ref.listenAppLifecycle:\n${problems.join('\n')}');
  });

  test('фоновую работу (…_bridge.dart) запускает только app/bootstrap.dart', () {
    // Иначе связка снова окажется привязана к экрану и перестанет работать, когда окна нет.
    final problems = <String>[];
    for (final file in files) {
      final own = _own(file);
      if (own == 'app/bootstrap.dart') continue;
      for (final target in _ownImports(file)) {
        if (!target.endsWith('_bridge.dart')) continue;
        problems.add('$own подключает $target');
      }
    }
    expect(problems, isEmpty, reason: problems.join('\n'));
  });

  test('каждая связка (…_bridge.dart) подключена и запущена в app/bootstrap.dart', () {
    // Обратная сторона правила выше: связку, которую забыли внести в список фоновой работы, никто не
    // запустит — подключать её больше некому. Файл есть, тесты самой связки зелёные, а в приложении её нет.
    final bootstrap = files.singleWhere((file) => _own(file) == 'app/bootstrap.dart');
    final imported = _ownImports(bootstrap).toSet();
    // Только тело списка фоновой работы и без комментариев: закомментированная строка списка — это не запуск,
    // и `ref.listen` где-то ещё в файле (в другом провайдере) — тоже.
    final text = _bodyOf(bootstrap.readAsStringSync().replaceAll(RegExp(r'//.*'), ''), 'backgroundWorkProvider');
    expect(text, isNotEmpty, reason: 'В app/bootstrap.dart не нашлось тела backgroundWorkProvider');
    final providerOf = RegExp(r'^final\s+(\w+Provider)\s*=', multiLine: true);
    final problems = <String>[];
    var bridges = 0;
    for (final file in files) {
      final own = _own(file);
      if (!own.endsWith('_bridge.dart')) continue;
      bridges++;
      if (!imported.contains(own)) problems.add('$own не подключён в app/bootstrap.dart');
      final providers = [for (final m in providerOf.allMatches(file.readAsStringSync())) m.group(1)!];
      if (providers.isEmpty) problems.add('$own: в связке нет провайдера, который можно запустить');
      for (final provider in providers) {
        // Запущена — значит, её слушают в списке фоновой работы: `ref.listen(имяProvider, …)`.
        if (!RegExp('ref\\.listen\\(\\s*$provider\\s*,').hasMatch(text)) {
          problems.add('$own: $provider не запущен в backgroundWorkProvider (нет ref.listen($provider, …))');
        }
      }
    }
    expect(bridges, greaterThan(0), reason: 'Связок не нашлось — правило проверяет пустоту');
    expect(problems, isEmpty, reason: problems.join('\n'));
  });

  test('демонстрацию (isDemo) проверяют только в перечисленных местах', () {
    final word = RegExp(r'\bisDemo\b');
    final problems = <String>[];
    final seen = <String>{};
    for (final file in files) {
      final own = _own(file);
      // Комментарии не в счёт: проверка — это код.
      if (!word.hasMatch(file.readAsStringSync().replaceAll(RegExp(r'//.*'), ''))) continue;
      seen.add(own);
      if (!_isDemoAllowed.containsKey(own)) {
        problems.add(
          '$own проверяет isDemo — демонстрации подставляют реализации (session/account_phone.dart, '
          'фабрика движков), а не проверяют её по месту',
        );
      }
    }
    for (final own in _isDemoAllowed.keys.where((own) => !seen.contains(own))) {
      problems.add('$own больше не проверяет isDemo — уберите его из _isDemoAllowed');
    }
    expect(problems, isEmpty, reason: problems.join('\n'));
  });

  test('в lib нет файлов длиннее 1000 строк (кроме переводов)', () {
    final long = <String>[];
    for (final file in files) {
      final path = file.path.replaceAll(r'\', '/');
      if (path.contains('/l10n/')) continue;
      final count = file.readAsLinesSync().length;
      if (count > 1000) long.add('$path — $count строк');
    }
    expect(long, isEmpty, reason: 'Большой файл пора разбить:\n${long.join('\n')}');
  });
}

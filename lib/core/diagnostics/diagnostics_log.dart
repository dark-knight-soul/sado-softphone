import 'dart:collection';

import 'package:clock/clock.dart';

/// Журнал сбоев: последние события и пойманные ошибки — в памяти телефона, чтобы человек мог скопировать
/// их (экран «О приложении») и сам прислать разработчику, когда что-то пошло не так.
///
/// Журнал никуда не отправляется и на диск не пишется: закрыли приложение — он пропал. Хранятся только
/// последние [capacity] записей, старые вытесняются.
///
/// Это чистый Dart — без Flutter и Riverpod, — чтобы писать в него могли все слои, в том числе движок
/// звонков (`sip/`), который про Riverpod не знает (это проверяет test/architecture_test.dart).
///
/// ## Что можно писать
///
///  - [place] — где: класс и действие или канал, постоянными словами («EngineOwner.prepare»);
///  - [note] — что случилось, тоже постоянными словами («телефон не ответил»);
///  - [error] — пойманную ошибку: в журнал попадает только её тип (`TimeoutException`) и строка кода,
///    где она возникла, но не её текст (`toString()`): в тексте ошибки бывают номер, адрес сервера, ссылка
///    настройки с паролем, ответ АТС.
///
/// ## Чего писать нельзя
///
/// Номера, имена, адреса серверов, ссылки (`sip:`, `wss://`, `sado://`), пароли, токены push, тексты
/// от АТС и от телефона — ничего, что пришло от человека или снаружи. На случай ошибки вызывающего кода
/// журнал ещё и сам вычищает из текста то, что похоже на номер, ссылку, адрес или пароль ([scrub]), но
/// это страховка, а не разрешение.
class DiagnosticsLog {
  DiagnosticsLog({this.capacity = 300}) : assert(capacity > 0);

  /// Сколько последних записей хранить.
  final int capacity;

  /// Самая длинная строка текста записи; длиннее — обрезается.
  static const maxText = 200;

  final _entries = ListQueue<DiagnosticsEntry>();
  var _dropped = 0;

  /// Записи от старой к новой.
  List<DiagnosticsEntry> get entries => List.unmodifiable(_entries);

  /// Сколько старых записей вытеснено новыми с начала работы (или с [clear]).
  int get dropped => _dropped;

  /// Записать событие без ошибки: [place] — где, [text] — что случилось (постоянными словами).
  void note(String place, String text) => _add(place: place, text: text);

  /// Записать пойманную ошибку. Пишется её тип и строка кода из [stack], где она возникла, — но не текст:
  /// в нём бывают личные данные. [text] — что делали, когда она случилась (постоянными словами).
  void error(String place, Object error, {StackTrace? stack, String text = ''}) =>
      _add(place: place, text: text, errorType: error.runtimeType.toString(), codeLine: codeLineOf(stack));

  /// Забыть всё записанное.
  void clear() {
    _entries.clear();
    _dropped = 0;
  }

  /// Журнал одним текстом — для кнопки «Скопировать журнал». [header] — первая строка (например, версия
  /// приложения: её знает экран, а не журнал).
  String export({String? header}) {
    final out = StringBuffer();
    if (header != null) out.writeln(header);
    if (_dropped > 0) out.writeln('… старых записей вытеснено: $_dropped');
    if (_entries.isEmpty) out.writeln('(записей нет)');
    for (final entry in _entries) {
      out.writeln(entry);
    }
    return out.toString();
  }

  void _add({required String place, required String text, String? errorType, String? codeLine}) {
    _entries.addLast(
      DiagnosticsEntry(
        time: clock.now(),
        place: _cut(scrub(place)),
        text: _cut(scrub(text)),
        errorType: errorType == null ? null : _cut(scrub(errorType)),
        codeLine: codeLine,
      ),
    );
    while (_entries.length > capacity) {
      _entries.removeFirst();
      _dropped++;
    }
  }

  static String _cut(String text) => text.length <= maxText ? text : '${text.substring(0, maxText)}…';

  // Значение после «password=», «token: » и похожих слов.
  static final _secret = RegExp(r'(pass(?:word)?|pwd|secret|token|key|пароль)\s*[=:]\s*\S+', caseSensitive: false);
  // Ссылка со схемой: sip:101@pbx, wss://pbx.example.com/ws, sado://setup?…, tel:+998….
  static final _uri = RegExp(r'\b[a-zA-Z][a-zA-Z0-9+.\-]*:(?://)?[^\s<>]+');
  // Адрес вида «кто@где».
  static final _address = RegExp(r'[^\s@<>]+@[^\s@<>]+');
  // Имя сервера из трёх частей и больше: pbx.example.com.
  static final _host = RegExp(r'\b[a-zA-Z0-9\-]+(?:\.[a-zA-Z0-9\-]+){2,}\b');
  // Цифры подряд (можно с пробелами, скобками, точками и дефисами между ними): номер, IP-адрес.
  static final _digits = RegExp(r'\+?\d(?:[\d\s().\-]*\d)?');

  /// Убирает из текста то, что может быть личным: пароли и токены после «password=» и похожих слов,
  /// ссылки и адреса, имена серверов и числа из трёх цифр и длиннее (номера, IP-адреса). Короткие числа
  /// («2 звонка») остаются.
  static String scrub(String text) => text
      .replaceAllMapped(_secret, (m) => '${m[1]}=<скрыто>')
      .replaceAll(_uri, '<ссылка>')
      .replaceAll(_address, '<адрес>')
      .replaceAll(_host, '<адрес>')
      .replaceAllMapped(_digits, (m) => m[0]!.replaceAll(RegExp(r'\D'), '').length >= 3 ? '<цифры>' : m[0]!);

  // Строка стека с файлом из пакета: «package:sado/x.dart:12:3» (телефон) или «package:sado/x.dart 12:3» (браузер).
  static final _frame = RegExp(r'(package:[\w./\-]+\.dart)[ :](\d+)');

  /// Где в коде возникла ошибка: первая строка [stack] из самого приложения (`package:sado/…`), а если такой
  /// нет — первая из любого пакета. Только файл и номер строки: имена и значения из стека не берём.
  static String? codeLineOf(StackTrace? stack) {
    if (stack == null) return null;
    final frames = _frame.allMatches(stack.toString()).toList();
    if (frames.isEmpty) return null;
    final own = frames.where((m) => m[1]!.startsWith('package:sado/'));
    final frame = own.isNotEmpty ? own.first : frames.first;
    return '${frame[1]}:${frame[2]}';
  }
}

/// Одна запись журнала сбоев.
class DiagnosticsEntry {
  const DiagnosticsEntry({required this.time, required this.place, required this.text, this.errorType, this.codeLine});

  /// Когда случилось (время телефона).
  final DateTime time;

  /// Где: класс и действие или канал.
  final String place;

  /// Что случилось — уже без того, что похоже на личные данные.
  final String text;

  /// Тип ошибки (`TimeoutException`, `PlatformException`…); null — запись о событии, а не об ошибке.
  final String? errorType;

  /// Где в коде возникла ошибка (`package:sado/session/engine_owner.dart:124`); null — неизвестно.
  final String? codeLine;

  /// Одна строка выгрузки: «2026-12-05 21:14:03.123  EngineOwner.prepare  [TimeoutException]  текст  @ файл:строка».
  @override
  String toString() {
    final parts = [
      _stamp(time),
      place,
      if (errorType != null) '[$errorType]',
      if (text.isNotEmpty) text,
      if (codeLine != null) '@ $codeLine',
    ];
    return parts.join('  ');
  }

  static String _stamp(DateTime t) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}:${two(t.second)}'
        '.${t.millisecond.toString().padLeft(3, '0')}';
  }
}

/// Журнал сбоев приложения — один на всё приложение, как `debugPrint`: в него пишут все слои, в том числе
/// движок звонков без Riverpod и общий перехват ошибок (app/bootstrap.dart), который ставится раньше,
/// чем появляются провайдеры. Экранам он отдаётся провайдером `diagnosticsLogProvider`
/// (diagnostics_log_provider.dart) — в тестах экранов его можно подменить своим журналом.
final diagnosticsLog = DiagnosticsLog();

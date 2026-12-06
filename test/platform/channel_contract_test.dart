// Договор Dart ↔ Kotlin: имена каналов, имена сообщений в обе стороны и ключи аргументов.
//
// Зачем. Связь с телефоном идёт по именам-строкам: Dart просит `_invoke('ring', …)`, Kotlin разбирает
// `"ring" ->`. Опечатка с любой стороны не даёт ни ошибки сборки, ни падения: Kotlin на незнакомое имя
// отвечает «не знаю такого», Dart это глотает (сбой телефона не должен ронять звонок), а незнакомое
// сообщение от Kotlin Dart просто пропускает. Этот тест читает исходники обеих сторон как текст
// (в духе test/architecture_test.dart) и сверяет их.
//
// Что сверяется:
//  - имена каналов (`MethodChannel(…)`) — в обе стороны;
//  - Dart → Kotlin: каждое имя из `_invoke('…')` / `invokeMethod('…')` есть среди веток `when (call.method)`,
//    и наоборот — у каждой ветки есть вызов из Dart;
//  - Kotlin → Dart: каждое имя из `send("…")` / `invokeMethod("…")` есть среди `case '…':` обработчика,
//    и наоборот;
//  - аргументы Dart → Kotlin: вид (ничего / одно значение / словарь) и ключи словаря.
//
// Чего тест не видит: ключи и значения ответов Kotlin (`mapOf("title" to …)`), содержимое сообщений
// Kotlin → Dart и строки-перечисления («answer», «speaker», «missed»). Разбор ответов и сообщений со стороны
// Dart проверяют соседние тесты этой папки и test/calls/system_calls_test.dart.
//
// Если код написан так, что имя не прочитать (имя в переменной, свой способ разбора), тест не молчит,
// а падает с просьбой научить его: тихий пропуск здесь хуже ложной тревоги.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Исходник в двух видах одной длины: [code] — без комментариев, [masked] — ещё и без содержимого строк
/// (кавычки на месте, внутри пробелы). По [masked] ищем скобки и слова, не боясь наткнуться на них внутри
/// строки или комментария; сами строки читаем из [code] по тому же месту.
class _Source {
  _Source(this.path, String text) {
    final code = StringBuffer();
    final masked = StringBuffer();
    void both(String s) {
      code.write(s);
      masked.write(s);
    }

    String spaces(String s) => s.replaceAll(RegExp(r'[^\n]'), ' ');
    void comment(String s) => both(spaces(s));
    void inString(String s) {
      code.write(s);
      masked.write(spaces(s));
    }

    // Стек того, внутри чего мы сейчас: код (в том числе код внутри `${…}` в строке) или строка.
    final stack = <_Frame>[_Frame()];
    var i = 0;
    while (i < text.length) {
      final top = stack.last;
      final quote = top.quote;
      if (quote == null) {
        if (text.startsWith('//', i)) {
          var end = text.indexOf('\n', i);
          if (end < 0) end = text.length;
          comment(text.substring(i, end));
          i = end;
        } else if (text.startsWith('/*', i)) {
          var end = text.indexOf('*/', i + 2);
          end = end < 0 ? text.length : end + 2;
          comment(text.substring(i, end));
          i = end;
        } else if (text.startsWith('"""', i) || text.startsWith("'''", i)) {
          both(text.substring(i, i + 3));
          stack.add(_Frame(quote: text.substring(i, i + 3)));
          i += 3;
        } else if (text[i] == '"' || text[i] == "'") {
          both(text[i]);
          stack.add(_Frame(quote: text[i]));
          i++;
        } else if (text[i] == '}' && top.template && top.depth == 0) {
          // Конец `${…}`: возвращаемся в строку.
          inString('}');
          stack.removeLast();
          i++;
        } else {
          if (text[i] == '{') top.depth++;
          if (text[i] == '}') top.depth--;
          both(text[i]);
          i++;
        }
      } else if (text.startsWith(quote, i)) {
        both(quote);
        stack.removeLast();
        i += quote.length;
      } else if (quote.length == 1 && text[i] == r'\' && i + 1 < text.length) {
        inString(text.substring(i, i + 2));
        i += 2;
      } else if (text.startsWith(r'${', i)) {
        inString(r'${');
        stack.add(_Frame(template: true));
        i += 2;
      } else {
        inString(text[i]);
        i++;
      }
    }
    this.code = code.toString();
    this.masked = masked.toString();
  }

  final String path;
  late final String code;
  late final String masked;

  /// «файл:строка» для сообщения об ошибке.
  String at(int index) => '$path:${'\n'.allMatches(code.substring(0, index)).length + 1}';

  /// Место скобки, которая закрывает скобку, стоящую в [open].
  int closing(int open) {
    var depth = 0;
    for (var i = open; i < masked.length; i++) {
      if ('({['.contains(masked[i])) depth++;
      if (')}]'.contains(masked[i]) && --depth == 0) return i;
    }
    throw StateError('${at(open)}: скобка не закрыта');
  }

  /// Части между [from] и [to], разделённые запятыми верхнего уровня: начало каждой и её текст из [code].
  List<({int start, String text})> parts(int from, int to) {
    final found = <({int start, String text})>[];
    var depth = 0;
    var start = from;
    void take(int end) {
      final raw = code.substring(start, end);
      final text = raw.trim();
      if (text.isNotEmpty) found.add((start: start + raw.indexOf(text), text: text));
    }

    for (var i = from; i < to; i++) {
      if ('({['.contains(masked[i])) depth++;
      if (')}]'.contains(masked[i])) depth--;
      if (masked[i] == ',' && depth == 0) {
        take(i);
        start = i + 1;
      }
    }
    take(to);
    return found;
  }

  /// Места в промежутке [from]..[to], где [pattern] встречается вне вложенных скобок.
  Iterable<Match> topLevel(Pattern pattern, int from, int to) sync* {
    final depthAt = List<int>.filled(to - from, 0);
    var depth = 0;
    for (var i = from; i < to; i++) {
      if (')}]'.contains(masked[i])) depth--;
      depthAt[i - from] = depth;
      if ('({['.contains(masked[i])) depth++;
    }
    for (final m in pattern.allMatches(masked.substring(from, to))) {
      if (depthAt[m.start] == 0) yield m;
    }
  }
}

class _Frame {
  _Frame({this.quote, this.template = false});

  /// Закрывающая кавычка строки; null — это код.
  final String? quote;

  /// Код внутри `${…}` в строке.
  final bool template;
  int depth = 0;
}

/// Текст простой строки (`"имя"` или `'имя'`, без подстановок) или null — это не простая строка.
String? _literal(String text) {
  final m = RegExp(r'''^(["'])([^"'$\\]*)\1$''').firstMatch(text.trim());
  return m?.group(2);
}

/// Что передаётся вместе с именем метода.
enum _ArgKind {
  none('ничего'),
  value('одно значение'),
  map('словарь');

  const _ArgKind(this.label);
  final String label;
}

/// Вызов метода (со стороны Dart) или ветка, которая его разбирает (со стороны Kotlin).
class _Method {
  _Method(this.where, this.kind, this.keys, {this.group = const []});

  final String where;
  final _ArgKind kind;
  final Set<String> keys;

  /// Kotlin: все имена одной ветки (`"standby", "show", "ring" ->`) — ключи у них общие.
  final List<String> group;
}

/// Одна сторона одного канала.
class _Channel {
  _Channel(this.where);

  final String where;

  /// Dart: что он вызывает. Kotlin: что он умеет разбирать.
  final toPhone = <String, List<_Method>>{};

  /// Dart: что он разбирает (`case`). Kotlin: что он шлёт. Имя → где.
  final fromPhone = <String, String>{};
}

class _Parsed {
  final channels = <String, _Channel>{};

  /// Что разобрать не удалось: тест обязан упасть, а не промолчать.
  final problems = <String>[];
}

/// Необязательные параметры типа после имени: `<T>`, `<List<Object?>>` (вложенность — до трёх уровней).
/// Скобки сведены в пары, чтобы `Future<T?> _invoke<T>(` не прочиталось как вызов `Future` с типом внутри.
const _typeArgs = r'(?:<(?:[^<>(){};]|<(?:[^<>(){};]|<[^<>(){};]*>)*>)*>)?';

// ---------------------------------------------------------------- Kotlin

_Parsed _parseKotlin(Map<String, String> files) {
  final parsed = _Parsed();
  final sources = [for (final e in files.entries) _Source(e.key, e.value)];
  final channelOf = <_Source, _Channel>{};

  // 1. Кто открывает канал и как он называется.
  for (final src in sources) {
    for (final other in RegExp(r'\b(EventChannel|BasicMessageChannel)\s*\(').allMatches(src.masked)) {
      parsed.problems.add('${src.at(other.start)}: ${other.group(1)} — такие каналы этот тест сверять не умеет');
    }
    final names = <String>{};
    for (final m in RegExp(r'\bMethodChannel\s*\(').allMatches(src.masked)) {
      final args = src.parts(m.end, src.closing(m.end - 1));
      final raw = args.length >= 2 ? args[1].text : '';
      var name = _literal(raw);
      if (name == null && RegExp(r'^\w+$').hasMatch(raw)) {
        // Имя канала в константе: `private const val CHANNEL = "…"` в том же файле.
        final constant = RegExp('\\bval\\s+$raw\\s*(?::\\s*String\\s*)?=\\s*("[^"\$\\\\]*")').firstMatch(src.code);
        name = constant == null ? null : _literal(constant.group(1)!);
      }
      if (name == null) {
        parsed.problems.add('${src.at(m.start)}: не могу прочитать имя канала в MethodChannel(…)');
      } else {
        names.add(name);
      }
    }
    if (names.length > 1) {
      parsed.problems.add('${src.path}: в файле несколько каналов ($names) — тест не знает, чьи в нём методы');
    } else if (names.length == 1) {
      channelOf[src] = parsed.channels.putIfAbsent(names.single, () => _Channel(src.path));
    }
  }

  // 2. Что Kotlin умеет разбирать: ветки `when (call.method) { "имя" -> … }`.
  for (final src in sources) {
    final whens = RegExp(r'\bwhen\s*\(\s*call\.method\s*\)\s*\{').allMatches(src.masked).toList();
    final handlers = RegExp(r'\bsetMethodCallHandler\s*(?!\(\s*null\b)').allMatches(src.masked).length;
    final channel = channelOf[src];
    if (channel == null) {
      if (whens.isNotEmpty || handlers > 0) {
        parsed.problems.add('${src.path}: разбирает сообщения, но канал открыт не в этом файле — тест не знает чей');
      }
      continue;
    }
    if (whens.length != handlers) {
      parsed.problems.add(
        '${src.path}: обработчиков канала — $handlers, а разборов `when (call.method)` — ${whens.length}: '
        'тест умеет читать только такой разбор',
      );
    }
    for (final when in whens) {
      final from = when.end;
      final to = src.closing(when.end - 1);
      final arrows = src.topLevel('->', from, to).map((m) => from + m.start).toList();
      // У каждой стрелки слева условие ветки: одно или несколько имён в кавычках либо `else`.
      final branches = <({int start, int arrow, List<String> names})>[];
      for (final arrow in arrows) {
        final before = src.masked.substring(from, arrow);
        final condition = RegExp(r'(?:^|[\n{};])\s*((?:"\s*"\s*,\s*)*"\s*"|else)\s*$').firstMatch(before);
        if (condition == null) {
          parsed.problems.add('${src.at(arrow)}: условие ветки `when (call.method)` — не имена в кавычках');
          continue;
        }
        final start = from + condition.start + condition.group(0)!.indexOf(condition.group(1)!);
        final names = [for (final m in RegExp(r'"([^"]*)"').allMatches(src.code.substring(start, arrow))) m.group(1)!];
        branches.add((start: start, arrow: arrow, names: names));
      }
      for (var i = 0; i < branches.length; i++) {
        final branch = branches[i];
        if (branch.names.isEmpty) continue; // else
        final bodyStart = branch.arrow + 2;
        final bodyEnd = i + 1 < branches.length ? branches[i + 1].start : to;
        final body = src.code.substring(bodyStart, bodyEnd);
        final maskedBody = src.masked.substring(bodyStart, bodyEnd);

        final keys = <String>{};
        var readsMap = false;
        var readsValue = false;
        for (final use in RegExp(r'\bcall\b(\.\w+)?').allMatches(maskedBody)) {
          switch (use.group(1)) {
            case '.argument' || '.hasArgument':
              readsMap = true;
              final key = RegExp('^\\.\\w+\\s*$_typeArgs\\s*\\(\\s*("[^"\$\\\\]*")\\s*\\)')
                  .firstMatch(body.substring(use.start + 'call'.length));
              if (key == null) {
                parsed.problems.add('${src.at(bodyStart + use.start)}: ключ аргумента — не строка в кавычках');
              } else {
                keys.add(_literal(key.group(1)!)!);
              }
            case '.arguments':
              readsValue = true;
            case '.method':
              break;
            default:
              parsed.problems.add(
                '${src.at(bodyStart + use.start)}: ветка «${branch.names.join('», «')}» отдаёт `call` дальше — '
                'тест не видит, какие аргументы она читает',
              );
          }
        }
        if (readsMap && readsValue) {
          parsed.problems.add(
            '${src.at(branch.arrow)}: ветка читает аргументы и по ключам, и целиком — тест так не умеет',
          );
        }
        final method = _Method(
          src.at(branch.start),
          readsMap ? _ArgKind.map : (readsValue ? _ArgKind.value : _ArgKind.none),
          keys,
          group: branch.names,
        );
        for (final name in branch.names) {
          channel.toPhone.putIfAbsent(name, () => []).add(method);
        }
      }
    }
  }

  // 3. Что Kotlin шлёт в Dart: `invokeMethod("имя", …)` и вызовы своей обёртки (`send("имя", …)`).
  //    Обёртка — функция, которая получает имя параметром и передаёт его в invokeMethod.
  final wrappers = <({String owner, String name, _Source src})>[];
  for (final src in channelOf.keys) {
    final owner = RegExp(r'\bobject\s+(\w+)').firstMatch(src.masked)?.group(1);
    for (final fn in RegExp(r'\bfun\s+(\w+)\s*\(\s*(\w+)\s*:\s*String\b').allMatches(src.masked)) {
      final open = src.masked.indexOf('{', src.closing(src.masked.indexOf('(', fn.start)));
      if (open < 0) continue;
      final body = src.masked.substring(open, src.closing(open));
      if (!RegExp('\\binvokeMethod\\s*\\(\\s*${fn.group(2)}\\b').hasMatch(body)) continue;
      if (owner == null) {
        parsed.problems.add('${src.at(fn.start)}: обёртка ${fn.group(1)} не в `object` — тест не найдёт её вызовы');
        continue;
      }
      wrappers.add((owner: owner, name: fn.group(1)!, src: src));
    }
  }

  void sent(_Source src, int open, _Channel channel, {required Set<String> passThrough}) {
    final args = src.parts(open + 1, src.closing(open));
    final first = args.isEmpty ? '' : args.first.text;
    final name = _literal(first);
    if (name != null) {
      channel.fromPhone.putIfAbsent(name, () => src.at(open));
    } else if (!passThrough.contains(first)) {
      parsed.problems.add('${src.at(open)}: имя сообщения для Dart — не строка в кавычках ($first)');
    }
  }

  for (final src in sources) {
    final channel = channelOf[src];
    // Внутри обёртки имя приходит параметром — это не отдельное сообщение.
    final params = {
      for (final fn in RegExp(r'\bfun\s+\w+\s*\(\s*(\w+)\s*:\s*String\b').allMatches(src.masked)) fn.group(1)!,
    };
    for (final m in RegExp(r'\binvokeMethod\s*\(').allMatches(src.masked)) {
      if (channel == null) {
        parsed.problems.add('${src.at(m.start)}: invokeMethod в файле без своего канала — тест не знает, чей он');
        continue;
      }
      sent(src, m.end - 1, channel, passThrough: params);
    }
    for (final wrapper in wrappers) {
      final target = channelOf[wrapper.src]!;
      // Из других файлов — `SadoEngine.send(…)`, в своём — просто `send(…)` (кроме самого объявления).
      final qualified = RegExp('\\b${wrapper.owner}\\s*\\.\\s*${wrapper.name}\\s*\\(');
      for (final m in qualified.allMatches(src.masked)) {
        sent(src, m.end - 1, target, passThrough: const {});
      }
      if (src != wrapper.src) continue;
      for (final m in RegExp('(?<![\\w.])${wrapper.name}\\s*\\(').allMatches(src.masked)) {
        if (RegExp(r'\bfun\s+$').hasMatch(src.masked.substring(0, m.start))) continue;
        sent(src, m.end - 1, target, passThrough: const {});
      }
    }
  }
  return parsed;
}

// ---------------------------------------------------------------- Dart

_Parsed _parseDart(Map<String, String> files) {
  final parsed = _Parsed();
  for (final entry in files.entries) {
    final src = _Source(entry.key, entry.value);
    for (final other in RegExp(r'\b(EventChannel|BasicMessageChannel)\s*\(').allMatches(src.masked)) {
      parsed.problems.add('${src.at(other.start)}: ${other.group(1)} — такие каналы этот тест сверять не умеет');
    }
    final names = <String>{};
    for (final m in RegExp(r'\bMethodChannel\s*\(').allMatches(src.masked)) {
      final args = src.parts(m.end, src.closing(m.end - 1));
      final name = args.isEmpty ? null : _literal(args.first.text);
      if (name == null) {
        parsed.problems.add('${src.at(m.start)}: не могу прочитать имя канала в MethodChannel(…)');
      } else {
        names.add(name);
      }
    }
    if (names.isEmpty) continue;
    if (names.length > 1) {
      parsed.problems.add('${src.path}: в файле несколько каналов ($names) — тест не знает, чьи в нём методы');
      continue;
    }
    final channel = parsed.channels.putIfAbsent(names.single, () => _Channel(src.path));

    // Обёртки над invokeMethod (сейчас это `_invoke`): функция, которая получает имя параметром.
    final wrappers = <String>{};
    final declarations = <int>{};
    final params = <String>{};
    for (final fn in RegExp('\\b(\\w+)\\s*$_typeArgs\\s*\\(\\s*String\\s+(\\w+)\\b').allMatches(src.masked)) {
      final close = src.closing(src.masked.indexOf('(', fn.start));
      final open = src.masked.indexOf('{', close);
      if (open < 0) continue;
      final body = src.masked.substring(open, src.closing(open));
      if (!RegExp('\\binvokeMethod\\s*$_typeArgs\\s*\\(\\s*${fn.group(2)}\\b').hasMatch(body)) continue;
      wrappers.add(fn.group(1)!);
      declarations.add(fn.start);
      params.add(fn.group(2)!);
    }

    // Что Dart вызывает.
    final callers = {'invokeMethod', ...wrappers}.map(RegExp.escape).join('|');
    for (final m in RegExp('\\b($callers)\\s*$_typeArgs\\s*\\(').allMatches(src.masked)) {
      if (declarations.contains(m.start)) continue;
      final open = m.end - 1;
      final args = src.parts(open + 1, src.closing(open));
      final first = args.isEmpty ? '' : args.first.text;
      final name = _literal(first);
      if (name == null) {
        // Внутри обёртки имя приходит параметром — это не отдельный вызов.
        if (m.group(1) == 'invokeMethod' && params.contains(first)) continue;
        parsed.problems.add('${src.at(m.start)}: имя метода для Kotlin — не строка в кавычках ($first)');
        continue;
      }
      var kind = _ArgKind.none;
      final keys = <String>{};
      if (args.length > 1) {
        final second = args[1];
        if (!second.text.startsWith('{')) {
          kind = _ArgKind.value;
        } else {
          kind = _ArgKind.map;
          final close = src.closing(second.start);
          for (final item in src.parts(second.start + 1, close)) {
            final key = RegExp(r'''^(["'][^"'$\\]*["'])\s*:''').firstMatch(item.text);
            if (key == null) {
              parsed.problems.add('${src.at(item.start)}: ключ аргумента «$name» — не строка в кавычках');
            } else {
              keys.add(_literal(key.group(1)!)!);
            }
          }
        }
      }
      channel.toPhone.putIfAbsent(name, () => []).add(_Method(src.at(m.start), kind, keys));
    }

    // Что Dart разбирает: `switch (call.method) { case 'имя': … }` в обработчике канала.
    final handlers = RegExp(r'\bsetMethodCallHandler\s*\((?!\s*null\b)').allMatches(src.masked).length;
    final switches = RegExp(r'\bswitch\s*\(\s*\w+\.method\s*\)\s*\{').allMatches(src.masked).toList();
    if (switches.length != handlers) {
      parsed.problems.add(
        '${src.path}: обработчиков канала — $handlers, а разборов `switch (call.method)` — ${switches.length}: '
        'тест умеет читать только такой разбор',
      );
    }
    for (final sw in switches) {
      final from = sw.end;
      final to = src.closing(sw.end - 1);
      for (final m in src.topLevel(RegExp(r'\bcase\b'), from, to)) {
        final start = from + m.start;
        final colon = src.masked.indexOf(':', start);
        final pattern = src.code.substring(start + 'case'.length, colon).trim();
        final alternatives = pattern.split('||').map(_literal).toList();
        if (alternatives.contains(null)) {
          parsed.problems.add('${src.at(start)}: `case $pattern` — не имя в кавычках');
          continue;
        }
        for (final name in alternatives) {
          channel.fromPhone.putIfAbsent(name!, () => src.at(start));
        }
      }
    }
  }
  return parsed;
}

// ---------------------------------------------------------------- сверка

/// Все расхождения между сторонами; пусто — договор соблюдён.
List<String> _mismatches({required Map<String, String> kotlin, required Map<String, String> dart}) {
  final k = _parseKotlin(kotlin);
  final d = _parseDart(dart);
  final problems = [
    for (final p in k.problems) 'Kotlin, не могу разобрать — $p',
    for (final p in d.problems) 'Dart, не могу разобрать — $p',
  ];

  for (final name in d.channels.keys.toSet().difference(k.channels.keys.toSet())) {
    problems.add('Dart открывает канал «$name» (${d.channels[name]!.where}), а Kotlin такого канала не слушает');
  }
  for (final name in k.channels.keys.toSet().difference(d.channels.keys.toSet())) {
    problems.add('Kotlin слушает канал «$name» (${k.channels[name]!.where}), а Dart такого канала не открывает');
  }

  for (final name in d.channels.keys.toSet().intersection(k.channels.keys.toSet())) {
    final dartSide = d.channels[name]!;
    final kotlinSide = k.channels[name]!;

    for (final call in dartSide.toPhone.entries) {
      final branches = kotlinSide.toPhone[call.key];
      if (branches == null) {
        problems.add(
          'Dart вызывает «${call.key}» (${call.value.first.where}), а Kotlin такого метода не знает '
          '(канал «$name», ${kotlinSide.where}) — вызов молча вернёт null',
        );
        continue;
      }
      if (branches.length > 1) {
        problems.add('Kotlin разбирает «${call.key}» дважды: ${branches.map((b) => b.where).join(' и ')}');
      }
      final branch = branches.first;
      for (final use in call.value) {
        if (use.kind != branch.kind) {
          problems.add(
            '«${call.key}»: Dart передаёт ${use.kind.label} (${use.where}), '
            'а Kotlin читает ${branch.kind.label} (${branch.where})',
          );
          continue;
        }
        for (final key in use.keys.difference(branch.keys)) {
          problems.add('«${call.key}»: Dart передаёт ключ «$key» (${use.where}), а Kotlin его не читает');
        }
      }
    }
    final keysChecked = <_Method>{};
    for (final handled in kotlinSide.toPhone.entries) {
      final branch = handled.value.first;
      if (!dartSide.toPhone.containsKey(handled.key)) {
        problems.add(
          'Kotlin умеет «${handled.key}» (${branch.where}), а Dart такого метода не вызывает '
          '(канал «$name») — лишняя ветка или опечатка в имени',
        );
        continue;
      }
      // Ключи у ветки общие для всех её имён: достаточно, чтобы каждый передавал хоть один из методов ветки.
      if (!keysChecked.add(branch)) continue; // об одной ветке — один раз
      final uses = [
        for (final sibling in branch.group)
          for (final use in dartSide.toPhone[sibling] ?? const <_Method>[])
            if (use.kind == _ArgKind.map) use,
      ];
      if (uses.isEmpty) continue; // словаря никто не передаёт — об этом уже сказано выше
      final passed = {for (final use in uses) ...use.keys};
      for (final key in branch.keys.difference(passed)) {
        problems.add(
          'Kotlin читает ключ «$key» в ветке «${branch.group.join('», «')}» (${branch.where}), '
          'а Dart его не передаёт',
        );
      }
    }

    for (final sent in kotlinSide.fromPhone.entries) {
      if (!dartSide.fromPhone.containsKey(sent.key)) {
        problems.add(
          'Kotlin шлёт «${sent.key}» (${sent.value}), а Dart его не разбирает '
          '(канал «$name», ${dartSide.where}) — сообщение пропадёт',
        );
      }
    }
    for (final handled in dartSide.fromPhone.entries) {
      if (!kotlinSide.fromPhone.containsKey(handled.key)) {
        problems.add(
          'Dart разбирает «${handled.key}» (${handled.value}), а Kotlin такого сообщения не шлёт '
          '(канал «$name») — лишняя ветка или опечатка в имени',
        );
      }
    }
  }
  return problems;
}

/// Исходники из папки: путь (с прямыми косыми чертами) → текст.
Map<String, String> _read(String dir, String extension, {bool Function(String path)? skip}) => {
  for (final file in Directory(dir).listSync(recursive: true).whereType<File>())
    if (file.path.endsWith(extension) && !(skip?.call(file.path.replaceAll(r'\', '/')) ?? false))
      file.path.replaceAll(r'\', '/'): file.readAsStringSync(),
};

/// Заменяет [from] на [to] в одном из файлов; место должно найтись ровно одно — иначе проверка проверяет не то.
Map<String, String> _spoil(Map<String, String> files, String fileEnd, String from, String to) {
  final path = files.keys.singleWhere((p) => p.endsWith(fileEnd));
  expect(from.allMatches(files[path]!).length, 1, reason: '«$from» должно встречаться в $fileEnd один раз');
  return {...files, path: files[path]!.replaceFirst(from, to)};
}

void main() {
  // Kotlin всех сборок (main, foss, gms), кроме тестов самого Kotlin.
  final kotlin = _read('android/app/src', '.kt', skip: (p) => p.contains('/src/test/') || p.contains('/androidTest/'));
  final dart = _read('lib', '.dart');

  test('имена каналов, методов и ключи аргументов в Dart и Kotlin совпадают', () {
    final problems = _mismatches(kotlin: kotlin, dart: dart);
    expect(problems, isEmpty, reason: 'Договор Dart ↔ Kotlin нарушен:\n${problems.join('\n')}');
  });

  test('разбор не пуст: найдены оба канала и сообщения в обе стороны', () {
    // Если код перепишут так, что этот тест перестанет что-либо находить, сверка «пусто с пустым»
    // прошла бы молча. Поэтому отдельно проверяем, что разбор видит то, что в коде заведомо есть.
    final k = _parseKotlin(kotlin);
    final d = _parseDart(dart);
    for (final side in [k, d]) {
      expect(side.channels.keys.toSet(), {'uz.sado.app/call', 'uz.sado.app/contacts'});
      final call = side.channels['uz.sado.app/call']!;
      expect(call.toPhone.length, greaterThan(30), reason: 'методов канала звонков должно быть больше тридцати');
      expect(call.toPhone.keys, containsAll(['standby', 'show', 'ring', 'systemCallStart', 'openUrl']));
      expect(call.fromPhone.keys, containsAll(['hangUp', 'accept', 'pushToken', 'systemRoutes', 'setupRequest']));
      expect(side.channels['uz.sado.app/contacts']!.toPhone.keys.toSet(), {'granted', 'request', 'list'});
    }
    // Ключи тоже прочитаны: у «ring» их пять с обеих сторон.
    const ringKeys = {'title', 'text', 'primary', 'secondary', 'silent'};
    expect(d.channels['uz.sado.app/call']!.toPhone['ring']!.single.keys, ringKeys);
    expect(k.channels['uz.sado.app/call']!.toPhone['ring']!.single.keys, ringKeys);
  });

  group('тест действительно ловит расхождение (портим копию исходника в памяти)', () {
    List<String> after(String side, String fileEnd, String from, String to) => _mismatches(
      kotlin: side == 'kotlin' ? _spoil(kotlin, fileEnd, from, to) : kotlin,
      dart: side == 'dart' ? _spoil(dart, fileEnd, from, to) : dart,
    );

    test('опечатка в имени метода в Dart', () {
      final problems = after('dart', 'android_call_keeper.dart', "_invoke<void>('standby'", "_invoke<void>('standBy'");
      expect(problems, hasLength(2));
      expect(problems, contains(allOf(contains('Dart вызывает «standBy»'), contains('Kotlin такого метода не знает'))));
      expect(problems, contains(allOf(contains('Kotlin умеет «standby»'), contains('Dart такого метода не вызывает'))));
    });

    test('опечатка в имени метода в Kotlin', () {
      final problems = after('kotlin', 'SadoEngine.kt', '"takePushWake" ->', '"takePushwake" ->');
      expect(problems, hasLength(2));
      expect(problems, contains(contains('Dart вызывает «takePushWake»')));
      expect(problems, contains(contains('Kotlin умеет «takePushwake»')));
    });

    test('опечатка в имени сообщения, которое шлёт Kotlin', () {
      final problems = after('kotlin', 'SystemCalls.kt', 'send("systemCallGone"', 'send("systemCallGon"');
      expect(problems, hasLength(2));
      expect(problems, contains(allOf(contains('Kotlin шлёт «systemCallGon»'), contains('Dart его не разбирает'))));
      expect(problems, contains(allOf(contains('Dart разбирает «systemCallGone»'), contains('Kotlin такого'))));
    });

    test('сообщение, отправленное напрямую через invokeMethod, тоже сверяется', () {
      final problems = after('kotlin', 'SadoEngine.kt', 'invokeMethod("pushToken"', 'invokeMethod("pushTokens"');
      expect(problems, contains(contains('Kotlin шлёт «pushTokens»')));
    });

    test('опечатка в `case` обработчика Dart', () {
      final problems = after('dart', 'android_call_keeper.dart', "case 'pushWake':", "case 'pushWoke':");
      expect(problems, hasLength(2));
      expect(problems, contains(contains('Kotlin шлёт «pushWake»')));
      expect(problems, contains(contains('Dart разбирает «pushWoke»')));
    });

    test('ключ аргумента назван по-разному', () {
      final inDart = after('dart', 'android_call_keeper.dart', "'secondary': declineLabel", "'second': declineLabel");
      expect(inDart, hasLength(2));
      expect(inDart, contains(allOf(contains('Dart передаёт ключ «second»'), contains('Kotlin его не читает'))));
      expect(inDart, contains(allOf(contains('Kotlin читает ключ «secondary»'), contains('Dart его не передаёт'))));

      final inKotlin = after(
        'kotlin',
        'SadoEngine.kt',
        'call.argument<Boolean>("held")',
        'call.argument<Boolean>("hold")',
      );
      expect(inKotlin, contains(contains('Dart передаёт ключ «held»')));
      expect(inKotlin, contains(contains('Kotlin читает ключ «hold»')));
    });

    test('одно значение вместо словаря', () {
      final problems = after(
        'dart',
        'android_call_keeper.dart',
        "_invoke<void>('systemCallState', {'id': id, 'held': held})",
        "_invoke<void>('systemCallState', held)",
      );
      expect(problems, [allOf(contains('Dart передаёт одно значение'), contains('Kotlin читает словарь'))]);
    });

    test('имя канала разошлось', () {
      final problems = after('dart', 'android_phone_book.dart', "'uz.sado.app/contacts'", "'uz.sado.app/contact'");
      expect(problems, hasLength(2));
      expect(problems, contains(contains('Dart открывает канал «uz.sado.app/contact»')));
      expect(problems, contains(contains('Kotlin слушает канал «uz.sado.app/contacts»')));
    });

    test('имя в переменной тест не пропускает молча', () {
      final inKotlin = after('kotlin', 'CallService.kt', 'SadoEngine.send("hangUp")', 'SadoEngine.send(name)');
      expect(inKotlin, contains(allOf(contains('Kotlin, не могу разобрать'), contains('не строка в кавычках'))));

      final inDart = after('dart', 'android_call_keeper.dart', "_invoke<void>('hide')", '_invoke<void>(name)');
      expect(inDart, contains(allOf(contains('Dart, не могу разобрать'), contains('не строка в кавычках'))));
    });
  });

  group('разбор исходников', () {
    test('строки и комментарии не путают разбор', () {
      final problems = _mismatches(
        kotlin: {
          'A.kt': '''
object A {
    private const val CHANNEL = "x/y"
    private var channel: MethodChannel? = null
    fun start(m: BinaryMessenger) {
        // MethodChannel(m, "x/old") — так было раньше
        channel = MethodChannel(m, CHANNEL).also { it.setMethodCallHandler { call, result -> handle(call, result) } }
    }
    fun send(method: String, argument: Any? = null) { channel?.invokeMethod(method, argument) }
    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "a",
            "b" -> {
                /* "zzz" -> не ветка */
                log("в строке } и -> и \\"c\\" -> тоже не ветка: \${call.argument<String>("k") ?: "{"}")
                result.success(listOf(1).map { it -> it })
            }
            "url" -> result.success("https://example.org/" + (call.arguments as? String))
            else -> result.notImplemented()
        }
    }
    fun ping() = send("ping")
}
''',
          'B.kt': 'object B { fun f() { A.send(\n  "pong",\n  mapOf("id" to 1),\n) } }',
        },
        dart: {
          'a.dart': '''
class A {
  A() {
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'ping' || 'pong':
          switch (call.arguments) {
            case 'вложенный': // не имя сообщения
          }
        default:
      }
    });
  }
  static const _channel = MethodChannel('x/y'); // не MethodChannel('x/z')
  Future<T?> _invoke<T>(String method, [Object? arguments]) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      return null;
    }
  }
  Future<void> a(String k) => _invoke<void>('a', {'k': k});
  Future<void> b() => _invoke<void>('b', {
    'k': '{не ключ: 1}',
  });
  Future<List<Object?>?> url(String s) => _invoke<List<Object?>>('url', s);
}
''',
        },
      );
      expect(problems, isEmpty, reason: problems.join('\n'));
    });

    test('свой способ разбора сообщений — повод упасть, а не промолчать', () {
      final problems = _mismatches(
        kotlin: {
          'A.kt': '''
object A {
    fun start(m: BinaryMessenger) {
        MethodChannel(m, "x/y").setMethodCallHandler { call, result ->
            if (call.method == "a") result.success(null) else dispatch(call, result)
        }
    }
}
''',
        },
        dart: {
          'a.dart': '''
class A {
  static const _channel = MethodChannel('x/y');
  Future<void> a() => _channel.invokeMethod<void>('a');
}
''',
        },
      );
      expect(problems, contains(allOf(contains('Kotlin, не могу разобрать'), contains('обработчиков канала — 1'))));
    });

    test('ветка, которая отдаёт call дальше, — тоже повод упасть', () {
      final problems = _mismatches(
        kotlin: {
          'A.kt': '''
object A {
    fun start(m: BinaryMessenger) {
        MethodChannel(m, "x/y").setMethodCallHandler { call, result ->
            when (call.method) {
                "a" -> doA(call, result)
            }
        }
    }
}
''',
        },
        dart: {
          'a.dart': '''
class A {
  static const _channel = MethodChannel('x/y');
  Future<void> a() => _channel.invokeMethod<void>('a', {'k': 1});
}
''',
        },
      );
      expect(problems, contains(contains('отдаёт `call` дальше')));
    });
  });
}

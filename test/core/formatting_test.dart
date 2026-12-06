import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sado/core/utils/formatting.dart';
import 'package:sado/sip/dial_target.dart';

void main() {
  test('formatNumber: девять цифр разбивает, остальное не трогает', () {
    expect(formatNumber('901234567'), '90 123 45 67');
    expect(formatNumber('1002'), '1002');
    expect(formatNumber('+99890123'), '+99890123');
    expect(formatNumber(''), '');
  });

  test('dialTarget: в адрес вызова попадают только знаки номера', () {
    expect(dialTarget('1002'), '1002');
    // Номер, как его пишут люди и ссылки tel:, — без пробелов, скобок, дефисов и точек.
    expect(dialTarget('+998 (90) 123-45-67'), '+998901234567');
    expect(dialTarget('+998 90 123 45 67'), '+998901234567');
    expect(dialTarget('+998-90-123-45-67'), '+998901234567');
    expect(dialTarget('(90) 123.45.67'), '901234567');
    // Служебные коды АТС: звёздочка и решётка остаются.
    expect(dialTarget('*43#'), '*43#');
    expect(dialTarget('*55'), '*55');
    expect(dialTarget('**12'), '**12');
    expect(dialTarget('*3 1002#'), '*31002#');
    // Имя абонента на АТС: буквы и дефис остаются.
    expect(dialTarget('reception'), 'reception');
    expect(dialTarget('sales-2'), 'sales-2');
    // Строка из контакта не должна увести вызов на посторонний сервер.
    expect(dialTarget('100@evil.example;transport=tcp'), '100evil.exampletransporttcp');
    expect(dialTarget('sip:100@host'), 'sip100host');
    expect(dialTarget(' <> '), '');
  });

  // Подпись дня в истории («сегодня», «вчера», дата) считается по календарю. Раньше её считали по часам между
  // местными полуночами, и в сутки перевода часов на летнее время (в них 23 часа) вчерашние звонки
  // показывались «сегодняшними».
  group('dayLabelOf: дни по календарю, перевод часов не мешает', () {
    test('каждый день двух лет в местном поясе: вчера — «вчера», позавчера — дата, сегодня — «сегодня»', () {
      // В поясе без перевода часов (как в Ташкенте) ошибку здесь не поймать — её ловит тест ниже, отдельным
      // процессом в поясе Берлина. Этот проверяет то же на машине, где перевод часов есть.
      for (var day = DateTime(2025, 1, 3); day.year < 2027; day = DateTime(day.year, day.month, day.day + 1)) {
        final now = DateTime(day.year, day.month, day.day, 0, 30);
        final where = '$now';
        expect(dayLabelOf(DateTime(day.year, day.month, day.day), now), DayLabel.today, reason: where);
        expect(dayLabelOf(DateTime(day.year, day.month, day.day - 1, 0, 10), now), DayLabel.yesterday, reason: where);
        expect(dayLabelOf(DateTime(day.year, day.month, day.day - 1, 23, 50), now), DayLabel.yesterday, reason: where);
        expect(dayLabelOf(DateTime(day.year, day.month, day.day - 2, 23, 50), now), DayLabel.earlier, reason: where);
      }
    });

    test(
      'пояс Берлина, ночь после перевода часов на летнее время: вчерашний звонок — «вчера»',
      () async {
        // Пояс задаём переменной TZ для отдельного процесса Dart: внутри теста его не сменить.
        final root = Platform.environment['FLUTTER_ROOT'];
        if (root == null) {
          markTestSkipped('не задан FLUTTER_ROOT — не найти dart для отдельного процесса');
          return;
        }
        final dart = '$root/bin/cache/dart-sdk/bin/dart';
        final dir = Directory.systemTemp.createTempSync('sado_day_label_');
        addTearDown(() => dir.deleteSync(recursive: true));
        final script = File('${dir.path}/check.dart')
          ..writeAsStringSync('''
import '${File('lib/core/utils/formatting.dart').absolute.uri}';

void main() {
  // 29 марта 2026 в Берлине часы переводят вперёд: в этих сутках 23 часа.
  final shifted = DateTime(2026, 3, 29).timeZoneOffset != DateTime(2026, 3, 30).timeZoneOffset;
  print('\$shifted \${dayLabelOf(DateTime(2026, 3, 29, 0, 10), DateTime(2026, 3, 30, 0, 30)).name}');
}
''');
        final run = await Process.run(dart, ['run', script.path], environment: {'TZ': 'Europe/Berlin'});
        expect(run.exitCode, 0, reason: '${run.stdout}${run.stderr}');
        final out = (run.stdout as String).trim();
        if (out.startsWith('false')) {
          markTestSkipped('пояс Europe/Berlin на этой машине не применился (нет данных о поясах)');
          return;
        }
        expect(out, 'true yesterday');
      },
      // В Windows Dart берёт пояс у системы, переменную TZ не читает.
      skip: Platform.isWindows ? 'в Windows пояс процесса переменной TZ не задать' : false,
      timeout: const Timeout(Duration(minutes: 2)),
    );
  });
}

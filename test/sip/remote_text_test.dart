// Имя и номер, присланные звонящим: что в них, решает он сам.
import 'package:flutter_test/flutter_test.dart';
import 'package:sado/sip/real/remote_text.dart';

void main() {
  test('обычное имя и номер не меняются', () {
    for (final text in ['Анна Каримова', '+998 90 123-45-67', '*55', 'Oʻtkir 😀', 'شركة']) {
      expect(cleanRemoteText(text), text);
    }
    expect(cleanRemoteText(null), '');
  });

  test('знаки, меняющие направление письма, невидимые и управляющие убираются', () {
    expect(cleanRemoteText('Банк \u202E7654321\u202C'), 'Банк 7654321');
    expect(cleanRemoteText('Бан\u200Bк\uFEFF'), 'Банк');
    expect(cleanRemoteText('Банк\r\nномер\u0000 1'), 'Банк  номер  1');
    expect(cleanRemoteText('\u200E\u200F\n'), '');
  });

  test('длинное обрезается, и смайлик на границе не ломается', () {
    expect(cleanRemoteText('x' * 1000000), 'x' * maxRemoteText);
    final cut = cleanRemoteText('😀' * 500);
    expect(cut.runes, hasLength(maxRemoteText));
    expect(cut.runes.toSet(), {0x1F600});
  });
}

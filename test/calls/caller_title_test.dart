// Как назван собеседник в уведомлении: чужому имени без номера не верим.
import 'package:flutter_test/flutter_test.dart';
import 'package:sado/core/l10n/strings.dart';
import 'package:sado/core/models/contact.dart';
import 'package:sado/features/calls/state/caller_title.dart';
import 'package:sado/features/contacts/state/contact_names.dart';
import 'package:sado/sip/models/call_info.dart';

void main() {
  final s = S.byCode('ru');
  final names = ContactNames(
    own: const [Contact(name: 'Мама', number: '1005')],
    colleagues: const [],
    phone: const [],
  );
  String title(String number, String? name, {bool incoming = true}) =>
      callerTitle(names, s, CallInfo(phase: CallPhase.active, number: number, name: name, incoming: incoming));

  test('своему контакту — его имя, как бы ни назвался звонящий', () {
    expect(title('1005', 'Банк'), 'Мама');
    expect(title('1005', null), 'Мама');
  });

  test('незнакомому — номер первым, даже если в имени поддельный номер', () {
    expect(title('1009', 'Банк · 1005'), '1009 · Банк · 1005');
    expect(title('1009', null), '1009');
    expect(title('', 'Банк'), 'Неизвестный номер · Банк');
  });

  test('комната конференции — без номера, но входящему так назваться нельзя', () {
    expect(title('*3123456', s.conference, incoming: false), s.conference);
    expect(title('1009', s.conference), '1009 · ${s.conference}');
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:sado/core/models/account.dart';

void main() {
  test('Account: адрес WebSocket и домен из того, что ввёл человек', () {
    const byName = Account(server: 'sado.company.uz', number: '1003');
    expect(byName.wsUrl, 'wss://sado.company.uz/ws');
    expect(byName.domain, 'sado.company.uz');
    expect(byName.secureTransport, isTrue);
    expect(byName.isDemo, isFalse);

    const full = Account(server: 'ws://192.0.2.10:8080/ws', number: '1007');
    expect(full.wsUrl, 'ws://192.0.2.10:8080/ws');
    expect(full.domain, '192.0.2.10');
    expect(full.secureTransport, isFalse);

    const withPort = Account(server: ' sado.company.uz:8443 ', number: '1003');
    expect(withPort.wsUrl, 'wss://sado.company.uz:8443/ws');
    expect(withPort.domain, 'sado.company.uz');

    expect(const Account(server: ' Demo ', number: '1003').isDemo, isTrue);
  });

  test('Account: учётные записи с разным доменом SIP — разные (другой адрес — другой движок)', () {
    const plain = Account(server: 'ws://127.0.0.1:8080/ws', number: '1003');
    const withDomain = Account(server: 'ws://127.0.0.1:8080/ws', number: '1003', sipDomain: 'pbx.example.com');
    const sameDomain = Account(server: 'ws://127.0.0.1:8080/ws', number: '1003', sipDomain: 'pbx.example.com');
    const otherDomain = Account(server: 'ws://127.0.0.1:8080/ws', number: '1003', sipDomain: 'pbx2.example.com');

    expect(withDomain.domain, 'pbx.example.com');
    expect(withDomain, sameDomain);
    expect(withDomain.hashCode, sameDomain.hashCode);
    expect(withDomain, isNot(plain));
    expect(withDomain, isNot(otherDomain));
  });
}

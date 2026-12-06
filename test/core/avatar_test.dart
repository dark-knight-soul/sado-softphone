import 'package:flutter_test/flutter_test.dart';
import 'package:sado/core/widgets/avatar.dart';

void main() {
  test('Avatar.initials: две буквы из имени, пусто для номера', () {
    expect(Avatar.initials('Азиз Каримов'), 'АК');
    expect(Avatar.initials('Склад'), 'С');
    expect(Avatar.initials('905550122'), '');
  });
}

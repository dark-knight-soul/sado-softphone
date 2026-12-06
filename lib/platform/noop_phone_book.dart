import '../core/models/contact.dart';
import 'phone_book.dart';

/// Там, где адресной книги нет (браузер), ничего не делает.
class NoopPhoneBook extends PhoneBook {
  @override
  Future<bool> granted() async => false;

  @override
  Future<bool> request() async => false;

  @override
  Future<List<Contact>> list() async => const [];
}

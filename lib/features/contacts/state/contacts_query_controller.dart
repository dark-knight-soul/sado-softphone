import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../session/session_controller.dart';

/// Текст поиска по контактам — один на всё приложение: его пишут и поле на экране контактов,
/// и верхняя строка главного экрана («Материал»).
class ContactsQueryController extends Notifier<String> {
  @override
  String build() {
    // Вышли из учётной записи или вошли в другую — поиск начинается с чистого листа:
    // следующему человеку не должен достаться чужой запрос.
    ref.watch(sessionProvider.select((account) => account?.number));
    return '';
  }

  void set(String value) => state = value;
}

final contactsQueryProvider = NotifierProvider<ContactsQueryController, String>(ContactsQueryController.new);

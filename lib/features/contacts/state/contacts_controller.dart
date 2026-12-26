import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/demo/demo_data.dart';
import '../../../core/diagnostics/diagnostics_log.dart';
import '../../../core/models/contact.dart';
import '../../../core/storage/prefs_provider.dart';
import '../../../core/utils/phone_number.dart';
import '../../../session/session_controller.dart';
import 'phone_contact_list_controller.dart';

/// Записная книжка: контакты, которые человек завёл в приложении сам. Хранится на телефоне;
/// у демонстрационной учётной записи — готовый образец.
///
/// Сотрудников из справочника АТС и контактов телефона здесь нет: у них свои провайдеры
/// (`directoryProvider`, [phoneContactListProvider]), экран контактов показывает их отдельными разделами,
/// а имя по номеру из всех трёх источников сразу ищет `contactNamesProvider`.
class ContactsController extends Notifier<List<Contact>> {
  static const _key = 'contacts';

  bool _demo = false;

  @override
  List<Contact> build() {
    final account = ref.watch(sessionProvider);
    _demo = account?.isDemo ?? false;
    if (account == null) return const [];
    if (_demo) return demoContacts;
    final raw = ref.watch(prefsProvider).getString(_key);
    if (raw == null) return const [];
    try {
      return _sorted([for (final item in jsonDecode(raw) as List) Contact.fromJson(item as Map<String, dynamic>)]);
    } catch (e, stack) {
      diagnosticsLog.error('ContactsController.build', e, stack: stack, text: 'сохранённые контакты не разобрались');
      return const [];
    }
  }

  /// По имени. Сортировка устойчивая: контакты с одинаковым именем не меняются местами — так
  /// возвращённый «Вернуть» контакт встаёт ровно туда, где был.
  List<Contact> _sorted(List<Contact> list) {
    final out = [...list];
    mergeSort(out, compare: (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return out;
  }

  void _set(List<Contact> next) {
    state = _sorted(next);
    if (!_demo) unawaited(ref.read(prefsProvider).setString(_key, jsonEncode([for (final c in state) c.toJson()])));
  }

  void add(Contact contact) => _set([...state, contact]);

  void replace(Contact old, Contact updated) => _set([for (final c in state) identical(c, old) ? updated : c]);

  /// Убирает контакт и возвращает место, где он стоял (-1 — его уже не было): по нему [restore] вернёт его.
  int remove(Contact contact) {
    final index = state.indexWhere((c) => identical(c, contact));
    _set([
      for (final c in state)
        if (!identical(c, contact)) c,
    ]);
    return index;
  }

  /// Возвращает удалённый контакт на прежнее место [index] (кнопка «Вернуть» в сообщении об удалении).
  /// Если он уже в книжке — ничего не делает: второе нажатие не создаёт копию.
  void restore(Contact contact, int index) {
    if (state.any((c) => identical(c, contact))) return;
    _set([...state]..insert(index.clamp(0, state.length), contact));
  }

  /// Есть ли контакты, которые человек завёл сам (образец демонстрации — не в счёт).
  bool get hasOwn => !_demo && state.isNotEmpty;

  /// Стирает контакты с телефона. Сам выход из учётной записи их не трогает (человек мог сменить АТС): об этом
  /// его спрашивают при выходе (settings/ui/widgets/account_section.dart).
  static Future<void> eraseStored(SharedPreferences prefs) async {
    await prefs.remove(_key);
  }
}

final contactsProvider = NotifierProvider<ContactsController, List<Contact>>(ContactsController.new);

/// Контакты телефона для показа: без тех, чей номер уже есть среди своих контактов.
final visiblePhoneContactsProvider = Provider<List<Contact>>((ref) {
  final own = {for (final c in ref.watch(contactsProvider)) contactKey(c.number)};
  return [
    for (final c in ref.watch(phoneContactListProvider))
      if (!own.contains(contactKey(c.number))) c,
  ];
});

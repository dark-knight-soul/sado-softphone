import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/account.dart';
import '../../../core/models/contact.dart';
import '../../../core/settings/settings_controller.dart';
import '../../../core/utils/ref_listen.dart';
import '../../../platform/phone_book_provider.dart';
import '../../../session/session_controller.dart';
import 'phone_contacts_denied_controller.dart';

/// Контакты телефона предлагаются тому, кто вошёл, — кроме демонстрационной учётной записи.
///
/// Платформу здесь не проверяем: где адресной книги нет (браузер), договор отвечает сам — разрешения нет
/// (`granted`/`request` — false), список пуст. А в браузере войти можно только в демонстрацию: настоящий
/// движок там отказывает во входе (sip/real_engine_web.dart).
bool phoneContactsAvailable(Account? account) => account != null && !account.isDemo;

/// Контакты телефона, загруженные в память. Нигде не сохраняются: каждый раз читаются заново.
class PhoneContactListController extends Notifier<List<Contact>> {
  @override
  List<Contact> build() {
    final on = ref.watch(settingsProvider.select((s) => s.phoneContacts));
    final available = phoneContactsAvailable(ref.watch(sessionProvider));
    // Вернулись в приложение: человек мог поменять адресную книгу или разрешение.
    ref.listenAppLifecycle((lifecycle) {
      if (lifecycle == AppLifecycleState.resumed) unawaited(refresh());
    });
    if (!on || !available) return const [];
    // Загрузка идёт после сборки: в build нельзя менять состояние.
    unawaited(Future.microtask(refresh));
    return const [];
  }

  /// Перечитывает адресную книгу — одним вызовом к телефону.
  Future<void> refresh() async {
    if (!ref.mounted) return;
    final on = ref.read(settingsProvider).phoneContacts;
    if (!on || !phoneContactsAvailable(ref.read(sessionProvider))) return;
    final source = ref.read(phoneBookProvider);
    final granted = await source.granted();
    final List<Contact> loaded;
    if (!granted) {
      loaded = const [];
    } else {
      final raw = await source.list();
      loaded = [...raw]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    }
    // Пока ждали телефон, человек мог выключить показ, выйти из учётной записи или закрыть приложение.
    if (!ref.mounted || !ref.read(settingsProvider).phoneContacts) return;
    if (!phoneContactsAvailable(ref.read(sessionProvider))) return;
    ref.read(phoneContactsDeniedProvider.notifier).report(denied: !granted);
    // Адресная книга перечитывается при каждом возвращении в приложение и всегда приходит новым списком.
    // Если в ней ничего не поменялось, прежний список оставляем: иначе каждый раз заново пересчитывались бы
    // разделы контактов, имена в звонках и истории — всё, что от него зависит.
    if (_sameContacts(state, loaded)) return;
    state = loaded;
  }

  /// Одни и те же ли контакты в двух списках (по порядку и по содержимому, а не «тот же объект»).
  static bool _sameContacts(List<Contact> a, List<Contact> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      final (x, y) = (a[i], b[i]);
      if (x.name != y.name || x.number != y.number || x.presence != y.presence || x.isGroup != y.isGroup) {
        return false;
      }
    }
    return true;
  }

  /// Просит разрешение и, если дали, включает показ. Отказ ничего не меняет, но о нём сообщает ответ:
  /// false — телефон не дал читать контакты (экран скажет об этом человеку), true — разрешение есть.
  Future<bool> enable() async {
    if (!await ref.read(phoneBookProvider).request()) return false;
    if (!ref.mounted) return true;
    if (ref.read(settingsProvider).phoneContacts) {
      // Показ и так включён, доступ вернули: настройка не меняется, сама книга не перечитается — читаем здесь.
      await refresh();
    } else {
      ref.read(settingsProvider.notifier).setPhoneContacts(true);
    }
    return true;
  }
}

final phoneContactListProvider = NotifierProvider<PhoneContactListController, List<Contact>>(
  PhoneContactListController.new,
);

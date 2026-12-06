import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/contact.dart';
import '../../../core/utils/ref_listen.dart';
import '../../../session/engine_provider.dart';
import 'contacts_controller.dart';
import 'directory_controller.dart';
import 'directory_data.dart';

/// Статусы своих контактов и коллег из справочника по данным АТС: номер → свободен / говорит / не в сети.
///
/// Просит движок следить за номерами из записной книжки и пересказывает, что сообщила АТС.
/// Если АТС статусы не отдаёт (нет подписки или номера ей неизвестны), словарь просто пуст —
/// в списке контактов тогда виден один номер, как раньше.
///
/// Подписка начинается, когда статусы впервые понадобились экрану контактов. Он строится вместе с главным
/// экраном, поэтому на деле — сразу после входа или запуска, а не когда человек открыл вкладку. Дальше
/// движок следит за номерами до выхода из учётной записи, даже если экран контактов закрыт; список номеров
/// обновляется, когда меняются свои контакты или справочник.
class ContactStatusController extends Notifier<Map<String, Presence>> {
  @override
  Map<String, Presence> build() {
    final engine = ref.watch(engineProvider);
    if (engine == null) return const {};
    final contacts = ref.watch(contactsProvider);
    final colleagues = ref.watch(directoryProvider)?.entries ?? const <DirectoryEntry>[];
    // Сначала свои контакты: движок следит не больше чем за несколькими десятками номеров,
    // и при длинном справочнике место должно достаться тем, кого человек выбрал сам.
    engine.watchPresence({
      for (final c in contacts)
        if (!c.isGroup) c.number,
      for (final e in colleagues) e.number,
    });
    ref.listenTo(engine.presence, () => state = engine.presence.value);
    return engine.presence.value;
  }
}

final contactStatusProvider = NotifierProvider<ContactStatusController, Map<String, Presence>>(
  ContactStatusController.new,
);

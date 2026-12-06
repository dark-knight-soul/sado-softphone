import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/strings.dart';
import '../state/phone_contact_list_controller.dart';

/// «Показать контакты телефона» — кнопка на экране контактов и переключатель в настройках. Просит у телефона
/// разрешение и, если дали, включает показ. Если не дали (отказали сейчас или раньше, и телефон больше не
/// спрашивает), говорит об этом сообщением внизу экрана: иначе нажатие выглядело бы так, будто ничего не
/// случилось. Открыть настройки приложения отсюда нельзя — телефон такого не умеет, поэтому сообщение
/// подсказывает, где дать разрешение.
Future<void> askPhoneContacts(BuildContext context, WidgetRef ref) async {
  // Всё нужное — до ожидания: пока телефон спрашивает человека, экран может уйти.
  final messenger = ScaffoldMessenger.of(context);
  final denied = S.of(context).contactsDenied;
  if (await ref.read(phoneContactListProvider.notifier).enable()) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(denied)));
}

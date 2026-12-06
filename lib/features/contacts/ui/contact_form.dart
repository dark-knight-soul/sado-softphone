import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/strings.dart';
import '../../../core/models/contact.dart';
import '../../../core/widgets/sheet_title.dart';
import '../state/contacts_controller.dart';

/// Открывает окно создания или изменения контакта. [number] — заранее подставленный номер
/// (например, при сохранении из истории).
///
/// [context] — экран, с которого окно открыли (не строка списка: её список может убрать, пока окно открыто).
/// Если к закрытию окна этого экрана уже нет (например, человек вышел из учётной записи), контакт не сохраняем.
Future<void> showContactForm(BuildContext context, WidgetRef ref, {Contact? existing, String? number}) async {
  // Записную книжку берём сразу: после ожидания `ref` вызвавшего виджета может быть уже недействителен.
  final contacts = ref.read(contactsProvider.notifier);
  final result = await showModalBottomSheet<Contact>(
    context: context,
    isScrollControlled: true,
    builder: (context) => _ContactForm(existing: existing, number: number),
  );
  if (result == null || !context.mounted) return;
  existing == null ? contacts.add(result) : contacts.replace(existing, result);
}

/// Нижнее окно: имя и номер контакта.
class _ContactForm extends StatefulWidget {
  const _ContactForm({this.existing, this.number});

  final Contact? existing;
  final String? number;

  @override
  State<_ContactForm> createState() => _ContactFormState();
}

class _ContactFormState extends State<_ContactForm> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.existing?.name ?? '');
  late final _number = TextEditingController(text: widget.existing?.number ?? widget.number ?? '');

  @override
  void dispose() {
    _name.dispose();
    _number.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_form.currentState!.validate()) return;
    Navigator.of(context).pop(Contact(name: _name.text.trim(), number: _number.text.trim()));
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    String? required(String? v) => (v == null || v.trim().isEmpty) ? s.fieldRequired : null;
    return Padding(
      // Поднимаем содержимое над клавиатурой телефона.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      // Без клавиатуры низ листа — у самого края экрана: кнопка «Сохранить» не должна попасть под полоску
      // жестов или кнопки навигации (с открытой клавиатурой этот отступ система уже убрала сама).
      child: SafeArea(
        // Прокрутка: на маленьком экране с открытой клавиатурой, подсказками об ошибках под полями или крупным
        // шрифтом окно выше оставшегося места — без неё «Сохранить» обрезалась бы снизу.
        child: SingleChildScrollView(
          key: const Key('contact.scroll'),
          padding: const EdgeInsets.all(20),
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SheetTitle(widget.existing == null ? s.newContact : s.editContact),
                const SizedBox(height: 14),
                TextFormField(
                  key: const Key('contact.name'),
                  controller: _name,
                  // Если номер уже подставлен, сразу ставим курсор в имя.
                  autofocus: true,
                  validator: required,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(labelText: s.contactName),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const Key('contact.number'),
                  controller: _number,
                  validator: required,
                  keyboardType: TextInputType.phone,
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9+*#]'))],
                  onFieldSubmitted: (_) => _submit(),
                  decoration: InputDecoration(labelText: s.number),
                ),
                const SizedBox(height: 16),
                FilledButton(key: const Key('contact.save'), onPressed: _submit, child: Text(s.save)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

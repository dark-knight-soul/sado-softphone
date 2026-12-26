import '../../../core/l10n/strings.dart';
import '../../../sip/models/call_info.dart';
import '../../contacts/state/contact_names.dart';

/// Как назвать собеседника там, где место одно на всё: в уведомлении, на карточке второго звонка, над видео.
/// К имени, которое прислал сам звонящий, добавляем номер: назваться «Банком» может кто угодно. Номер стоит первым:
/// строка обрезается справа, и длинное имя (или поддельный номер внутри имени) его не вытеснит.
/// Имя из контактов или справочника показываем без номера — его человек знает.
String callerTitle(ContactNames names, S s, CallInfo call) {
  final known = names.nameOf(call.number, dialed: !call.incoming);
  if (known != null) return known;
  // Комнату конференции назвало само приложение. Её номер на виду ни к чему: по нему в неё может войти любой.
  if (!call.incoming && call.name == s.conference) return s.conference;
  final number = s.caller(null, call.number);
  return call.name == null ? number : '$number · ${call.name}';
}

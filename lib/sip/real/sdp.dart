/// Принято ли видео в описании звонка (SDP), которое прислала другая сторона.
///
/// Мы предлагаем звук и видео; сторона, которая видео не умеет или которой оно запрещено, отвечает на
/// видеочасть «нет»: порт 0 или направление `inactive`. Тогда звонок — обычный разговор со звуком.
/// Ответ `recvonly` (нас видят, но сами не показываются) считаем видео: камера нужна.
///
/// [midCall] — описание пришло посреди разговора (АТС заново договаривается о звуке и видео). Здесь `inactive`
/// значит другое: собеседник поставил звонок на удержание, и видео вернётся, когда удержание снимут. Отказ
/// от видео посреди разговора — только порт 0 (RFC 3264, раздел 8.2: так закрывают часть описания).
/// Иначе на время чужого удержания мы останавливали бы камеру насовсем, и видеозвонок становился обычным.
bool sdpAcceptsVideo(String sdp, {bool midCall = false}) {
  final lines = sdp.split(RegExp(r'\r?\n'));
  var inVideo = false;
  var accepted = false;
  for (final line in lines) {
    if (line.startsWith('m=')) {
      // Прошлая видеочасть закончилась и не была отклонена.
      if (inVideo && accepted) return true;
      final parts = line.substring(2).split(' ');
      inVideo = parts.first == 'video';
      accepted = inVideo && parts.length > 1 && parts[1] != '0';
    } else if (inVideo && !midCall && line.trim() == 'a=inactive') {
      accepted = false;
    }
  }
  return inVideo && accepted;
}

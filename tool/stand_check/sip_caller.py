"""«Звонящий с видео» для проверки на стенде: обычный SIP по UDP, только стандартная библиотека Python.

Звонит на проверяемый номер от имени другого номера и предлагает «звук + видео VP8», а потом рассказывает,
что ему ответили. Сам звук и картинку не шлёт: проверяется договорённость (согласился ли наш номер на видео).
На АТС не регистрируется — входящие звонки настоящего владельца номера он не перехватывает.
"""

import hashlib
import random
import re
import socket
import threading
import time

CRLF = chr(13) + chr(10)


def _md5(text):
    return hashlib.md5(text.encode()).hexdigest()


def _rnd(n=8):
    return '%0*x' % (n, random.getrandbits(n * 4))


def _head(message):
    return message.split(CRLF + CRLF, 1)[0].split(CRLF)


def _header(message, name):
    for line in _head(message)[1:]:
        key, _, value = line.partition(':')
        if key.strip().lower() == name.lower():
            return value.strip()
    return ''


def _status(message):
    return _head(message)[0]


def describe_answer(body):
    """Что в ответе про звук и видео — двумя строками, которые читает проверочная страница."""
    audio = video = None
    for section in re.split(r'(?m)^(?=m=)', body):
        if section.startswith('m=audio') and audio is None:
            audio = section
        if section.startswith('m=video') and video is None:
            video = section

    def port(section):
        parts = section.split()
        return parts[1] if len(parts) > 1 else '0'

    def direction(section):
        for name in ('inactive', 'sendonly', 'recvonly', 'sendrecv'):
            if re.search(r'(?m)^a=%s\s*$' % name, section):
                return name
        return 'sendrecv'

    lines = ['звук в ответе: ' + ('да' if audio and port(audio) != '0' else 'нет')]
    if video is None:
        lines.append('видео в ответе: нет (строки m=video нет)')
    elif port(video) == '0':
        lines.append('видео в ответе: нет (m=video 0)')
    elif direction(video) == 'inactive':
        lines.append('видео в ответе: нет (inactive)')
    else:
        vp8 = bool(re.search(r'(?mi)^a=rtpmap:\d+ VP8/90000', video))
        lines.append('видео в ответе: да (направление %s, %s)' % (direction(video), 'VP8' if vp8 else 'не VP8'))
    return chr(10).join(lines)


class VideoCaller:
    """Один звонок с предложением видео. Работает в своём потоке; [status] можно спрашивать в любой момент."""

    def __init__(self, server, user, password, target):
        host, _, port = server.rpartition(':')
        self._host, self._port = host, int(port)
        self._user, self._password, self._target = user, password, target
        self._lock = threading.Lock()
        self._state, self._detail, self._answer = 'готовится', '', ''
        # Повторные предложения от АТС внутри звонка: «видео есть» или «видео убрано».
        self._later = []
        self._stop = threading.Event()
        self._thread = threading.Thread(target=self._run, daemon=True)

    def start(self):
        self._thread.start()

    def stop(self, wait=8):
        """Положить трубку (или отменить вызов, если ещё не ответили) и дождаться конца."""
        self._stop.set()
        self._thread.join(wait)

    def status(self):
        with self._lock:
            lines = ['состояние: ' + self._state, 'подробно: ' + self._detail]
            if self._answer:
                lines.append(self._answer)
            if self._later:
                lines.append('позже АТС предложила заново: ' + ', '.join(self._later))
        return chr(10).join(lines)

    def _set(self, state, detail):
        with self._lock:
            self._state, self._detail = state, detail

    def _run(self):
        sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        try:
            sock.connect((self._host, self._port))
            sock.settimeout(0.3)
            self._talk(sock)
        except Exception as error:  # pylint: disable=broad-except
            self._set('ошибка', '%s: %s' % (type(error).__name__, error))
        finally:
            sock.close()

    def _talk(self, sock):
        host, user = self._host, self._user
        lip, lport = sock.getsockname()
        call_id, tag = _rnd(16), _rnd()
        uri = 'sip:%s@%s' % (self._target, host)
        me = '<sip:%s@%s>;tag=%s' % (user, host, tag)
        contact_line = 'Contact: <sip:%s@%s:%d>' % (user, lip, lport)
        sdp = CRLF.join([
            'v=0',
            'o=- %d 1 IN IP4 %s' % (random.randint(1, 10 ** 9), lip),
            's=sado-stand-video',
            'c=IN IP4 %s' % lip,
            't=0 0',
            'm=audio 40000 RTP/AVP 0 101',
            'a=rtpmap:0 PCMU/8000',
            'a=rtpmap:101 telephone-event/8000',
            'a=sendrecv',
            'm=video 40002 RTP/AVP 96',
            'a=rtpmap:96 VP8/90000',
            'a=sendrecv',
        ]) + CRLF

        def send(lines, body=''):
            sock.send((CRLF.join(lines + ['Content-Length: %d' % len(body), '', '']) + body).encode())

        def recv():
            try:
                return sock.recv(65535).decode('utf-8', 'replace')
            except (socket.timeout, ConnectionError):
                return ''

        def via(branch):
            return 'Via: SIP/2.0/UDP %s:%d;rport;branch=z9hG4bK%s' % (lip, lport, branch)

        def request(method, ruri, cseq, branch, to, extra=()):
            return ['%s %s SIP/2.0' % (method, ruri), via(branch), 'From: ' + me, 'To: ' + to,
                    'Call-ID: ' + call_id, 'CSeq: %d %s' % (cseq, method), 'Max-Forwards: 70',
                    'User-Agent: sado-stand-video', *extra]

        def invite(cseq, branch, auth=()):
            send(request('INVITE', uri, cseq, branch, '<%s>' % uri,
                         [contact_line, 'Content-Type: application/sdp', *auth]), sdp)

        def authorization(response):
            proxy = _status(response).split()[1] == '407'
            challenge = _header(response, 'Proxy-Authenticate' if proxy else 'WWW-Authenticate')
            realm = re.search(r'realm="([^"]*)"', challenge).group(1)
            nonce = re.search(r'nonce="([^"]*)"', challenge).group(1)
            opaque = re.search(r'opaque="([^"]*)"', challenge)
            ha1 = _md5('%s:%s:%s' % (user, realm, self._password))
            ha2 = _md5('INVITE:' + uri)
            line = '%s: Digest username="%s", realm="%s", nonce="%s", uri="%s", algorithm=MD5' % (
                'Proxy-Authorization' if proxy else 'Authorization', user, realm, nonce, uri)
            if re.search(r'qop="?[^",]*auth', challenge):
                cnonce, nc = _rnd(), '00000001'
                line += ', qop=auth, nc=%s, cnonce="%s", response="%s"' % (
                    nc, cnonce, _md5('%s:%s:%s:%s:auth:%s' % (ha1, nonce, nc, cnonce, ha2)))
            else:
                line += ', response="%s"' % _md5('%s:%s:%s' % (ha1, nonce, ha2))
            if opaque:
                line += ', opaque="%s"' % opaque.group(1)
            return [line]

        # --- Вызов: до окончательного ответа ---
        cseq, branch = 1, _rnd()
        invite(cseq, branch)
        self._set('звонит', 'вызов отправлен')
        deadline = time.time() + 45
        cancelled = authed = False
        cancel_until = 0.0
        why = ''
        while True:
            if not cancelled and (self._stop.is_set() or time.time() > deadline):
                why = 'вызов отменён' if self._stop.is_set() else 'никто не ответил за 45 с'
                send(request('CANCEL', uri, cseq, branch, '<%s>' % uri))
                cancelled, cancel_until = True, time.time() + 5
            if cancelled and time.time() > cancel_until:
                self._set('завершён', why + ' (подтверждения от АТС нет)')
                return
            message = recv()
            if not message.startswith('SIP/2.0 ') or _header(message, 'CSeq') != '%d INVITE' % cseq:
                continue
            code = int(_status(message).split()[1])
            if code < 200:
                continue
            if code >= 300:
                send(request('ACK', uri, cseq, branch, _header(message, 'To')))
                if code in (401, 407) and not authed and not cancelled:
                    authed, cseq, branch = True, cseq + 1, _rnd()
                    invite(cseq, branch, authorization(message))
                    continue
                self._set('завершён' if cancelled else 'отказ', why or _status(message))
                return
            break

        # --- Ответили: подтверждаем и держим разговор, пока не положат трубку ---
        # Перед Asterisk может стоять посредник (Kamailio): он пишет себя в Record-Route, и запросы внутри
        # звонка идут через него (Route — в обратном порядке).
        found = re.search(r'<([^>]+)>', _header(message, 'Contact'))
        peer = found.group(1) if found else uri
        routes = [value.strip() for line in _head(message)[1:]
                  if line.partition(':')[0].strip().lower() == 'record-route'
                  for value in line.partition(':')[2].split(',')]
        route = ['Route: ' + value for value in reversed(routes)]
        to = _header(message, 'To')

        def ack():
            send(request('ACK', peer, cseq, _rnd(), to, route))

        ack()
        body = message.split(CRLF + CRLF, 1)[1] if CRLF + CRLF in message else ''
        with self._lock:
            self._answer = describe_answer(body)
        self._set('разговор', _status(message))

        deadline = time.time() + 90
        bye_at = 0.0
        while True:
            if not bye_at and (cancelled or self._stop.is_set() or time.time() > deadline):
                send(request('BYE', peer, cseq + 1, _rnd(), to, route))
                bye_at = time.time()
            if bye_at and time.time() - bye_at > 3:
                self._set('завершён', 'трубку положили мы (подтверждения от АТС нет)')
                return
            message = recv()
            if not message:
                continue
            if message.startswith('SIP/2.0 '):
                kind = _header(message, 'CSeq')
                if kind.endswith('INVITE') and _status(message).split()[1] == '200':
                    ack()  # ответ пришёл повторно — подтверждаем ещё раз
                elif kind.endswith('BYE'):
                    self._set('завершён', 'трубку положили мы')
                    return
                continue
            method = message.split(' ', 1)[0]
            if method == 'ACK':
                continue
            # Любой запрос внутри звонка принимаем; на повторное предложение отвечаем тем же описанием.
            keep = [line for line in _head(message)[1:]
                    if line.partition(':')[0].strip().lower() in ('via', 'v', 'from', 'f', 'to', 't', 'call-id', 'i', 'cseq')]
            if method == 'INVITE':
                offer = message.split(CRLF + CRLF, 1)[1] if CRLF + CRLF in message else ''
                has_video = 'видео в ответе: да' in describe_answer(offer)
                with self._lock:
                    self._later.append('видео есть' if has_video else 'видео убрано')
                # Отвечаем тем же, что предложили: убрали видео — и мы от него отказываемся.
                reply = sdp if has_video else sdp.replace('m=video 40002', 'm=video 0')
                send(['SIP/2.0 200 OK', *keep, contact_line, 'Content-Type: application/sdp'], reply)
            else:
                send(['SIP/2.0 200 OK', *keep])
            if method == 'BYE':
                self._set('завершён', 'трубку положил собеседник')
                return

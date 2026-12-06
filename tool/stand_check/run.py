"""Проверка движка звонков SADO на настоящей АТС — без телефона.

Что делает: собирает проверочную страницу (tool/stand_check/main.dart), открывает её в Chrome
с поддельным микрофоном и ждёт итогов. Страница запускает настоящий движок приложения и просит
этот скрипт «позвонить с АТС» — скрипт выполняет команду в консоли Asterisk.

Проверяется обмен с АТС (регистрация, звонки, удержание, второй звонок, перевод с консультацией,
статусы), а не код Android. Звук проверяется только по счётчику АТС «пакеты дошли» и только по просьбе
(SADO_STAND_MEDIA): слышно ли собеседника, так не узнать.

Нужны: Flutter, Chrome, доступ к консоли Asterisk и тестовый номер. Настройки — переменными окружения:

  SADO_STAND_WS         адрес WebSocket АТС, например ws://127.0.0.1:8088/ws
  SADO_STAND_NUMBER     тестовый номер, например 1003
  SADO_STAND_PASSWORD   его пароль (или SADO_STAND_PASSWORD_FILE — файл с паролем)
  SADO_STAND_DOMAIN     домен SIP, если отличается от адреса подключения (необязательно)
  SADO_STAND_ECHO       номер, который сам отвечает (эхо-тест); по умолчанию *43
  SADO_STAND_CONTEXT    контекст плана набора, из которого звонят внутренние номера; по умолчанию internal
  SADO_STAND_ASTERISK   как вызвать консоль Asterisk; по умолчанию «asterisk -rx»
                        (например: «wsl.exe -u root asterisk -rx» или «ssh pbx asterisk -rx»)
  SADO_STAND_CHROME     путь к Chrome, если он не найден сам
  SADO_STAND_CONFERENCE префикс номера временной комнаты конференции (например *3), если АТС это умеет:
                        тогда проверяется и «Объединить» (к префиксу добавляются 6 случайных цифр)
  SADO_STAND_RECORD     код записи разговора по кнопке (например *1), если номеру она разрешена:
                        тогда проверяется, что АТС начинает и останавливает запись (нужен звук, см. ниже)
  SADO_STAND_MEDIA      поставьте 1, чтобы проверить, что звук от страницы доходит до АТС
  SADO_STAND_LOCAL_MEDIA поставьте 1, если АТС работает на этом же компьютере под тем же сетевым адресом
                        (например, WSL в режиме «mirrored»): иначе звук между браузером и АТС не ходит,
                        а с ним не доходят и тоновые сигналы. Звук тогда идёт через 127.0.0.1 — это
                        сработает, только если АТС принимает звук на всех адресах, а не на одном сетевом
  SADO_STAND_ONLY       проверить только сценарии, в названии которых есть одно из слов (через запятую),
                        например «звук,запись»; регистрация выполняется всегда
  SADO_STAND_VIDEO      проверить видеовызов на эхо-номер: 0 — АТС видео этому номеру не даёт (ждём, что
                        звонок станет обычным разговором), 1 — даёт (ждём видео). Не задано — не проверяем
  SADO_STAND_VIDEO_FROM номер, от имени которого позвонить нам с видео (ему видео на АТС должно быть
                        разрешено): тогда проверяется ответ на входящий видеозвонок. Нужны ещё
                        SADO_STAND_SIP — адрес обычного SIP по UDP, например 127.0.0.1:5060, и пароль
                        этого номера: SADO_STAND_VIDEO_FROM_PASSWORD или …_PASSWORD_FILE. Звонящий на АТС
                        не регистрируется, так что звонки настоящего владельца номера не перехватывает
  SADO_STAND_PUSH_HINT  поставьте 1, если АТС показывает коллегам «спящий» номер с адресом push как свободный
                        (тогда проверяется и это: статус номера во сне и после выключения режима)

Запуск из корня проекта:  python tool/stand_check/run.py

Пароль попадает в собранную страницу (папка build/stand_check) — после прогона скрипт её удаляет.

Про библиотеку sip_ua: её версия 1.1.0 не собирается для браузера (одна строка в веб-транспорте).
На время сборки страницы скрипт подставляет исправленную копию через pubspec_overrides.yaml
и затем убирает подстановку. Зависимости самого приложения при этом не меняются.
Скрипт слушает только 127.0.0.1 и выполняет только перечисленные ниже команды.
"""

import http.server
import json
import os
import shlex
import shutil
import subprocess
import sys
import tempfile
import threading
import time

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
# Соседний файл со «звонящим»: при запуске с ключом -I папка скрипта сама в поиск не попадает.
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from sip_caller import VideoCaller  # noqa: E402  pylint: disable=wrong-import-position
BUILD = os.path.join(ROOT, 'build', 'stand_check')
SIP_UA_COPY = os.path.join(ROOT, 'build', 'stand_check_sip_ua')
OVERRIDES = os.path.join(ROOT, 'pubspec_overrides.yaml')
LIMIT_SECONDS = 420


def env(name, default=None):
    value = os.environ.get(name, default)
    if value is None or value == '':
        sys.exit('Не задана переменная окружения %s (см. описание в начале файла).' % name)
    return value


def password():
    path = os.environ.get('SADO_STAND_PASSWORD_FILE')
    if path:
        with open(path, encoding='utf-8') as f:
            return f.read().strip()
    return env('SADO_STAND_PASSWORD')


NUMBER = env('SADO_STAND_NUMBER')
CONTEXT = os.environ.get('SADO_STAND_CONTEXT', 'internal')
ASTERISK = shlex.split(os.environ.get('SADO_STAND_ASTERISK', 'asterisk -rx'), posix=os.name != 'nt')


def asterisk(command):
    """Выполняет одну команду консоли Asterisk и возвращает её вывод."""
    try:
        out = subprocess.run(ASTERISK + [command], capture_output=True, timeout=30).stdout
    except (OSError, subprocess.TimeoutExpired) as error:
        return 'ОШИБКА: %s' % error
    return out.replace(b'\x00', b'').decode('utf-8', 'replace')


def channels(ours):
    """Имена каналов нашего теста: [ours] — каналы самого номера, иначе — стороны «собеседников»."""
    names = []
    for line in asterisk('core show channels concise').splitlines():
        name = line.split('!')[0]
        if ours and name.startswith('PJSIP/%s-' % NUMBER):
            names.append(name)
        # «Собеседник» — вторая половина Local-канала (;2) или канал исходящего вызова к нам без моста.
        if not ours and name.startswith('Local/%s@' % NUMBER):
            names.append(name)
    return names


def contact():
    """Адреса регистрации нашего номера — строки «contact : …» из описания его записи на АТС."""
    lines = []
    for line in asterisk('pjsip show aor %s' % NUMBER).splitlines():
        name, _, value = line.partition(':')
        if name.strip() == 'contact' and value.strip():
            lines.append(value.strip())
    return '\n'.join(lines)


def hint():
    """Строка о нашем номере из списка подсказок состояния («State:Idle», «State:Unavailable» и т. п.)."""
    for line in asterisk('core show hints').splitlines():
        if line.startswith('%s@' % NUMBER):
            return ' '.join(line.split())
    return ''


def media():
    """Строки статистики звука по каналам нашего номера (в них счётчики принятых и отправленных пакетов)."""
    lines = [l for l in asterisk('pjsip show channelstats').splitlines() if ('%s-' % NUMBER) in l]
    return chr(10).join(' '.join(l.split()) for l in lines)


def recording():
    """Записи, которые АТС сейчас ведёт на каналах нашего номера (вывод «mixmonitor list»)."""
    found = []
    for name in channels(True):
        for line in asterisk('mixmonitor list %s' % name).splitlines():
            # Строки с записью содержат путь к файлу; заголовок и пустой ответ пропускаем.
            if '/' in line or '.wav' in line.lower():
                found.append(' '.join(line.split()))
    return chr(10).join(found)


VIDEO_FROM = os.environ.get('SADO_STAND_VIDEO_FROM', '')
video_caller = None


def video_password():
    path = os.environ.get('SADO_STAND_VIDEO_FROM_PASSWORD_FILE')
    if path:
        with open(path, encoding='utf-8') as f:
            return f.read().strip()
    return env('SADO_STAND_VIDEO_FROM_PASSWORD')


def video_stop():
    global video_caller
    if video_caller is not None:
        video_caller.stop()
        video_caller = None


def ring_video():
    """Позвонить на наш номер с предложением видео — от имени номера SADO_STAND_VIDEO_FROM."""
    global video_caller
    video_stop()
    video_caller = VideoCaller(env('SADO_STAND_SIP'), VIDEO_FROM, video_password(), NUMBER)
    video_caller.start()
    return 'ok'


def hangup_mine():
    video_stop()
    for name in channels(True) + channels(False):
        asterisk('channel request hangup %s' % name)
    return 'ok'


# Команды, которые может попросить страница. Ничего другого скрипт не выполняет.
COMMANDS = {
    # Позвонить на наш номер; ответившего соединить с эхо-тестом. «Собеседник» — канал Local на АТС.
    'ring': lambda: asterisk('channel originate Local/%s@%s application Echo' % (NUMBER, CONTEXT)),
    'ring-bridged': lambda: asterisk('channel originate Local/%s@%s application Echo' % (NUMBER, CONTEXT)),
    'channels': lambda: '\n'.join(channels(False)),
    'channels-ours': lambda: '\n'.join(channels(True)),
    'hangup-mine': hangup_mine,
    # Адрес, под которым наш номер сейчас зарегистрирован на АТС (пусто — регистрации нет).
    'contact': lambda: contact(),
    # Как АТС сейчас показывает наш номер подписчикам на статус (строка из списка подсказок).
    'hint': lambda: hint(),
    # Список комнат конференций на АТС с числом участников.
    'conferences': lambda: asterisk('confbridge list'),
    # Сколько звуковых пакетов АТС получила от нашего номера (строки статистики его каналов).
    'media': lambda: media(),
    # Идёт ли запись на каналах нашего номера (пусто — не идёт).
    'recording': lambda: recording(),
    # Позвонить нам с видео и спросить «звонящего», что ему ответили.
    'ring-video': ring_video,
    'video-caller': lambda: video_caller.status() if video_caller is not None else '',
}

results = []
done = threading.Event()


class Handler(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=BUILD, **kwargs)

    def log_message(self, *args):
        pass

    def do_POST(self):
        body = self.rfile.read(int(self.headers.get('Content-Length') or 0)).decode('utf-8', 'replace')
        reply = ''
        if self.path.startswith('/cmd/'):
            command = COMMANDS.get(self.path[len('/cmd/'):])
            if command is None:
                self.send_error(404)
                return
            reply = command()
        elif self.path == '/report':
            try:
                item = json.loads(body)
                kind, text = str(item.get('kind')), str(item.get('text'))
            except ValueError:
                kind, text = 'FAIL', 'непонятное сообщение страницы'
            results.append((kind, text))
            print('%s  %s' % ({'PASS': '[ok]  ', 'FAIL': '[СБОЙ]', 'DONE': '[итог]'}.get(kind, kind), text), flush=True)
            if kind == 'DONE':
                done.set()
        else:
            self.send_error(404)
            return
        data = reply.encode('utf-8')
        self.send_response(200)
        self.send_header('Content-Type', 'text/plain; charset=utf-8')
        self.send_header('Content-Length', str(len(data)))
        self.end_headers()
        self.wfile.write(data)


def find_chrome():
    explicit = os.environ.get('SADO_STAND_CHROME')
    if explicit:
        return explicit
    candidates = [
        r'C:\Program Files\Google\Chrome\Application\chrome.exe',
        r'C:\Program Files (x86)\Google\Chrome\Application\chrome.exe',
        '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
    ]
    for path in candidates:
        if os.path.exists(path):
            return path
    for name in ('google-chrome', 'chromium', 'chromium-browser', 'chrome'):
        found = shutil.which(name)
        if found:
            return found
    sys.exit('Chrome не найден — укажите путь в SADO_STAND_CHROME.')


def flutter():
    return shutil.which('flutter') or sys.exit('Flutter не найден в PATH.')


def pub_get():
    run = subprocess.run([flutter(), 'pub', 'get'], cwd=ROOT, capture_output=True, text=True,
                         encoding='utf-8', errors='replace')
    if run.returncode != 0:
        sys.exit('flutter pub get не удался:\n' + (run.stdout + run.stderr)[-2000:])


def patch_sip_ua():
    """Подставляет копию sip_ua с исправленным веб-транспортом (только на время сборки страницы)."""
    if os.path.exists(OVERRIDES):
        sys.exit('В проекте уже есть pubspec_overrides.yaml — не трогаю его. Уберите файл и запустите снова.')
    with open(os.path.join(ROOT, '.dart_tool', 'package_config.json'), encoding='utf-8') as f:
        packages = json.load(f)['packages']
    uri = next(p['rootUri'] for p in packages if p['name'] == 'sip_ua')
    if not uri.startswith('file:///'):
        sys.exit('Не нашёл установленную sip_ua: ' + uri)
    source = uri[len('file:///'):] if os.name == 'nt' else uri[len('file://'):]
    shutil.rmtree(SIP_UA_COPY, ignore_errors=True)
    shutil.copytree(source, SIP_UA_COPY)
    path = os.path.join(SIP_UA_COPY, 'lib', 'src', 'transports', 'websocket_web_impl.dart')
    with open(path, encoding='utf-8') as f:
        code = f.read()
    broken = "WebSocket(_url, 'sip')"
    if broken in code:
        with open(path, 'w', encoding='utf-8', newline='\n') as f:
            f.write(code.replace(broken, "WebSocket(_url, 'sip'.toJS)"))
    with open(OVERRIDES, 'w', encoding='utf-8', newline='\n') as f:
        f.write('# Временный файл проверки на стенде (tool/stand_check/run.py). Можно удалить.\n'
                'dependency_overrides:\n  sip_ua:\n    path: build/stand_check_sip_ua\n')
    pub_get()


def unpatch_sip_ua():
    if os.path.exists(OVERRIDES):
        os.remove(OVERRIDES)
        pub_get()
    shutil.rmtree(SIP_UA_COPY, ignore_errors=True)


def build():
    defines = {
        'SADO_STAND_WS': env('SADO_STAND_WS'),
        'SADO_STAND_NUMBER': NUMBER,
        'SADO_STAND_PASSWORD': password(),
        'SADO_STAND_DOMAIN': os.environ.get('SADO_STAND_DOMAIN', ''),
        'SADO_STAND_ECHO': os.environ.get('SADO_STAND_ECHO', '*43'),
        'SADO_STAND_PUSH_HINT': os.environ.get('SADO_STAND_PUSH_HINT', ''),
        'SADO_STAND_CONFERENCE': os.environ.get('SADO_STAND_CONFERENCE', ''),
        'SADO_STAND_RECORD': os.environ.get('SADO_STAND_RECORD', ''),
        'SADO_STAND_VIDEO': os.environ.get('SADO_STAND_VIDEO', ''),
        'SADO_STAND_VIDEO_FROM': VIDEO_FROM,
        'SADO_STAND_MEDIA': os.environ.get('SADO_STAND_MEDIA', ''),
        'SADO_STAND_ONLY': os.environ.get('SADO_STAND_ONLY', ''),
    }
    # Пароль передаём сборке файлом, а не в командной строке; файл сразу удаляем.
    handle, path = tempfile.mkstemp(suffix='.json')
    try:
        with os.fdopen(handle, 'w', encoding='utf-8') as f:
            json.dump(defines, f)
        print('Собираю проверочную страницу…', flush=True)
        patch_sip_ua()
        run = subprocess.run(
            [flutter(), 'build', 'web', '--profile', '-t', 'tool/stand_check/main.dart', '-o', BUILD,
             '--dart-define-from-file=' + path, '--no-wasm-dry-run'],
            cwd=ROOT, capture_output=True, text=True, encoding='utf-8', errors='replace',
        )
        if run.returncode != 0:
            sys.exit('Сборка не удалась:\n' + (run.stdout + run.stderr)[-3000:])
    finally:
        os.remove(path)
        unpatch_sip_ua()


# Сценарий для страницы: что происходит со звуком и, по желанию, звук через 127.0.0.1.
#
# Звук через 127.0.0.1 нужен, когда АТС стоит на этом же компьютере и у неё тот же сетевой адрес, что у
# браузера: пакеты на этот адрес остаются на своей стороне и до соседа не доходят, друг друга они видят
# только по 127.0.0.1. Тогда к каждому адресу для звука, который предложила АТС, страница добавляет такой же
# с 127.0.0.1 (а Chrome разрешаем пользоваться этим адресом — ключ в main()).
LOCAL_MEDIA = os.environ.get('SADO_STAND_LOCAL_MEDIA') == '1'
MEDIA_SCRIPT = r'''<script>
(function () {
  var P = window.RTCPeerConnection;
  if (!P) return;
  var local = __LOCAL__;
  var connections = [];
  var original = P.prototype.setRemoteDescription;
  P.prototype.setRemoteDescription = function (description) {
    if (connections.indexOf(this) < 0) connections.push(this);
    try {
      if (local && description && description.sdp) {
        var lines = [];
        var added = 0;
        description.sdp.split(/\r?\n/).forEach(function (line) {
          lines.push(line);
          var m = /^a=candidate:(\S+) (\d+) (udp) (\d+) (\d+\.\d+\.\d+\.\d+) (\d+) typ host(.*)$/i.exec(line);
          if (m && m[5] !== '127.0.0.1') {
            lines.push('a=candidate:9' + m[1] + ' ' + m[2] + ' ' + m[3] + ' ' + m[4] + ' 127.0.0.1 ' + m[6] + ' typ host' + m[7]);
            added++;
          }
        });
        this.sadoAdded = (this.sadoAdded || 0) + added;
        description = {type: description.type, sdp: lines.join('\r\n')};
      }
    } catch (error) {
      this.sadoError = String(error);
    }
    return original.call(this, description);
  };
  // Состояние звуковых соединений одной строкой — для сообщения о сбое.
  window.sadoMediaDiag = async function () {
    var out = [];
    for (var i = 0; i < connections.length; i++) {
      var pc = connections[i];
      if (pc.signalingState === 'closed') continue;
      var line = 'ice=' + pc.iceConnectionState + ' соединение=' + pc.connectionState +
          ' добавлено адресов 127.0.0.1: ' + (pc.sadoAdded || 0) + (pc.sadoError ? ' ошибка: ' + pc.sadoError : '') +
          ' видео в нашем предложении: ' + (/m=video [1-9]/.test((pc.localDescription || {}).sdp || '') ? 'да' : 'нет');
      try {
        var stats = await pc.getStats();
        var byId = {};
        stats.forEach(function (s) { byId[s.id] = s; });
        stats.forEach(function (s) {
          if (s.type === 'local-candidate') line += ' | свой ' + s.candidateType + ' ' + s.address + ':' + s.port;
          if (s.type === 'candidate-pair') {
            var l = byId[s.localCandidateId] || {};
            var r = byId[s.remoteCandidateId] || {};
            line += ' | пара ' + l.address + ':' + l.port + '>' + r.address + ':' + r.port + ' ' + s.state +
                (s.nominated ? ' выбрана' : '');
          }
        });
      } catch (error) {
        line += ' | статистика недоступна: ' + error;
      }
      out.push(line);
    }
    return out.join(' ;; ');
  };
})();
</script>'''


def add_media_script():
    """Вставляет сценарий о звуке в собранную страницу."""
    path = os.path.join(BUILD, 'index.html')
    with open(path, encoding='utf-8') as f:
        html = f.read()
    if '<head>' not in html:
        sys.exit('В собранной странице нет <head> — не могу вставить сценарий о звуке.')
    script = MEDIA_SCRIPT.replace('__LOCAL__', 'true' if LOCAL_MEDIA else 'false')
    with open(path, 'w', encoding='utf-8', newline=chr(10)) as f:
        f.write(html.replace('<head>', '<head>' + script, 1))


def main():
    if VIDEO_FROM:
        # Чтобы не узнать о нехватке настроек посреди прогона.
        env('SADO_STAND_SIP')
        video_password()
    build()
    add_media_script()
    server = http.server.ThreadingHTTPServer(('127.0.0.1', 0), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    profile = tempfile.mkdtemp(prefix='sado-stand-chrome-')
    browser = subprocess.Popen([
        find_chrome(), '--headless=new', '--no-first-run', '--disable-gpu',
        '--use-fake-ui-for-media-stream', '--use-fake-device-for-media-stream',
        '--autoplay-policy=no-user-gesture-required', '--user-data-dir=' + profile,
        *(['--allow-loopback-in-peer-connection'] if LOCAL_MEDIA else []),
        'http://127.0.0.1:%d/' % server.server_address[1],
    ], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    print('Страница открыта, идут проверки…', flush=True)
    try:
        finished = done.wait(LIMIT_SECONDS)
    finally:
        browser.terminate()
        try:
            browser.wait(10)
        except subprocess.TimeoutExpired:
            browser.kill()
        server.shutdown()
        hangup_mine()
        time.sleep(1)
        shutil.rmtree(profile, ignore_errors=True)
        # В собранной странице лежит пароль тестового номера — не оставляем её на диске.
        shutil.rmtree(BUILD, ignore_errors=True)
    if not finished:
        print('[СБОЙ] страница не сообщила об итогах за %d с' % LIMIT_SECONDS)
        return 1
    return 1 if any(kind == 'FAIL' for kind, _ in results) else 0


if __name__ == '__main__':
    # Вывод по-русски должен читаться и в консоли Windows, и в файле.
    sys.stdout.reconfigure(encoding='utf-8')
    sys.stderr.reconfigure(encoding='utf-8')
    sys.exit(main())

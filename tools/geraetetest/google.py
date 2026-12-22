"""Meldet Inkaro auf einem Android-Gerät bei Google an, bis auf das Passwort.

Die App öffnet den echten Browser mit der echten Google-Seite und liegt dabei
im Hintergrund. Die Antwort von Google wird mit einem erfundenen Code
nachgestellt. Lehnt Google genau diesen Code ab, hat der ganze Weg
funktioniert: warten, zurückkommen, Google erreichen.
"""
import json
import time
import urllib.request
from urllib.parse import parse_qs, unquote, urlsplit

import websocket

from geraet import *

CHROME = 'com.android.chrome'


def front():
    out = sh("dumpsys activity activities | grep -E 'ResumedActivity'")
    return 'inkaro' if APP in out else 'browser' if CHROME in out else out.strip()[:200]


def tabs():
    adb('forward', 'tcp:9222', 'localabstract:chrome_devtools_remote')
    try:
        with urllib.request.urlopen('http://127.0.0.1:9222/json', timeout=10) as answer:
            return [t for t in json.load(answer) if t.get('type') == 'page']
    except Exception as error:
        print('Browser noch nicht bereit:', error)
        return []


def browser(tab, method, **params):
    socket = websocket.create_connection(tab['webSocketDebuggerUrl'], timeout=20, suppress_origin=True)
    socket.send(json.dumps({'id': 1, 'method': method, 'params': params}))
    while True:
        answer = json.loads(socket.recv())
        if answer.get('id') == 1:
            socket.close()
            return answer.get('result', {})


def script(tab, text):
    done = browser(tab, 'Runtime.evaluate', expression=text, userGesture=True)
    return done.get('result', {}).get('value')


def parameters(url):
    """redirect_uri und state, auch wenn Google sie weiterreicht."""
    for _ in range(4):
        query = parse_qs(urlsplit(url).query)
        if 'redirect_uri' in query and 'state' in query:
            return query['redirect_uri'][0], query['state'][0]
        url = unquote(url)
    return None


def google_page():
    for _ in range(30):
        for tab in tabs():
            found = parameters(tab['url'])
            if found:
                return tab, *found
        time.sleep(2)
    print([t['url'][:300] for t in tabs()])
    return None


def open_dialog():
    return tap('Nur auf diesem Gerät') and tap('Mit Google anmelden', wait=6)


prepare()
sh(f"echo 'chrome --disable-fre --no-default-browser-check --no-first-run --remote-allow-origins=*' "
   f"> /data/local/tmp/chrome-command-line; am set-debug-app --persistent {CHROME}")
out = adb('install', '-r', 'x64.apk', timeout=300)
check('Installation', 'Success' in out, out.strip()[-200:])
start(12)
skip_introduction()

if check('Anmeldung gefunden', open_dialog()):
    page = google_page()
    shot('google-seite')
    if check('Google-Seite ist offen', page is not None):
        tab, redirect, state = page
        check('Inkaro liegt im Hintergrund', front() == 'browser', front())
        # So lange dauert ein Passwort mit zweitem Faktor.
        time.sleep(90)
        services = sh(f'dumpsys activity services {APP}')
        check('Inkaro wird während der Anmeldung wach gehalten', 'isForeground=true' in services)
        try:
            browser(tab, 'Page.navigate', url=f'{redirect}/?state={state}&code=erfunden')
        except websocket.WebSocketTimeoutException:
            # Android hält die App an: Sie antwortet erst, wenn sie vorn ist.
            check('Inkaro antwortet dem Browser', False, sh(f'dumpsys activity processes {APP} | grep -i froz'))
            start(4)
            sh(f'am start {CHROME}')
        time.sleep(4)
        text = script(tab, 'document.body.innerText') or ''
        shot('google-zurueck')
        check('Der Browser schickt zurück zu Inkaro', 'zurück zu Inkaro' in text, text[:200])
        # Hier ist die alte Fassung gescheitert.
        time.sleep(15)
        script(tab, "document.querySelector('a').click()")
        time.sleep(5)
        check('Der Knopf führt zurück in die App', front() == 'inkaro', front())
        if front() != 'inkaro':
            start(4)
        for _ in range(12):
            seen = ' '.join(label for label, _, _ in nodes())
            if 'invalid_' in seen or 'erreichbar' in seen:
                break
            time.sleep(3)
        shot('google-ergebnis')
        check('Google wurde erreicht und lehnt den erfundenen Code ab', 'invalid_' in seen, seen[-300:])

    # Ohne Anmeldung zurückgekommen: Es darf nichts hängen bleiben.
    if tap('Mit Google anmelden', wait=6):
        start(4)
        check('Abbrechen geht', tap('Abbrechen', exact=True))
        check('danach geht es von vorn', any(l.startswith('Mit Google anmelden') for l, _, _ in nodes()))
        shot('google-abgebrochen')
errors('bei der Anmeldung')
adb('uninstall', APP)
finish()

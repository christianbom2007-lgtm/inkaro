"""Bedient Inkaro auf einem Android-Gerät über adb."""
import hashlib
import io
import re
import subprocess
import time
import xml.etree.ElementTree as ET

from PIL import Image

from bericht import check, finish, picture

APP = 'de.inkaro.app'
DATA = f'/sdcard/Android/data/{APP}/files/Inkaro'


def adb(*args, binary=False, timeout=60):
    for attempt in range(3):
        try:
            done = subprocess.run(['adb', *args], capture_output=True, timeout=timeout)
            if b'device offline' not in done.stderr:
                return done.stdout if binary else (done.stdout + done.stderr).decode(errors='replace')
        except subprocess.TimeoutExpired:
            pass
        print('Emulator antwortet nicht:', ' '.join(args)[:80], flush=True)
        subprocess.run(['adb', 'reconnect', 'offline'], capture_output=True, timeout=30)
        time.sleep(10)
    return b'' if binary else ''


def sh(command, **kw):
    return adb('shell', command, **kw)


def capture():
    for attempt in range(6):
        data = adb('exec-out', 'screencap', '-p', binary=True)
        # Vor dem Bild kann eine Warnung stehen.
        begin = data.find(b'\x89PNG')
        if begin >= 0:
            return Image.open(io.BytesIO(data[begin:]))
        print('kein Bild:', len(data), data[:300], flush=True)
        time.sleep(8)
    raise RuntimeError('Bildschirm nicht lesbar')


def shot(name):
    try:
        picture(name, capture())
    except Exception as error:
        print('kein Bild', name, error)


def pid():
    return sh(f'pidof {APP}').strip()


def nodes():
    for _ in range(3):
        sh('uiautomator dump /sdcard/ui.xml')
        text = adb('exec-out', 'cat', '/sdcard/ui.xml')
        try:
            tree = ET.fromstring(text[text.index('<?xml'):])
        except Exception:
            time.sleep(1)
            continue
        found = []
        for node in tree.iter('node'):
            label = (node.get('content-desc') or node.get('text') or '').strip()
            box = [int(v) for v in re.findall(r'\d+', node.get('bounds', ''))]
            if label and len(box) == 4:
                found.append((label, ((box[0] + box[2]) // 2, (box[1] + box[3]) // 2), box))
        if found:
            return found
        time.sleep(1)
    return []


def labels():
    print('SICHTBAR', [label.replace('\n', ' / ')[:50] for label, _, _ in nodes()])


def tap(label, exact=False, wait=2.0, tries=4, quiet=False):
    for _ in range(tries):
        hits = [n for n in nodes() if (n[0] == label if exact else n[0].startswith(label))]
        if hits:
            x, y = min(hits, key=lambda n: (n[2][2] - n[2][0]) * (n[2][3] - n[2][1]))[1]
            sh(f'input tap {x} {y}')
            time.sleep(wait)
            return True
        time.sleep(1.5)
    if not quiet:
        check(f'Knopf „{label}“ gefunden', False)
        labels()
        shot('fehlt-' + label)
    return False


def start(wait=8):
    sh(f'monkey -p {APP} -c android.intent.category.LAUNCHER 1')
    time.sleep(wait)


def errors(since=''):
    log = adb('logcat', '-d', '-v', 'brief')
    adb('logcat', '-c')
    bad = [
        line for line in log.splitlines()
        if 'FATAL EXCEPTION' in line or f'ANR in {APP}' in line
        or re.search(r'Fatal signal|E/flutter|AndroidRuntime.*(inkaro|flutter)', line)
        or 'Force finishing activity' in line and APP in line
    ]
    check(f'keine Abstürze {since}'.strip(), not bad)
    for line in bad[:25]:
        print('   ', line[:300])


def notes():
    out = sh(f"find '{DATA}/Documents' -name '*.bfly' -exec md5sum {{}} +")
    return dict(reversed(line.split(None, 1)) for line in out.splitlines() if re.match(r'^[0-9a-f]{32} ', line))


def memory():
    text = sh(f'dumpsys meminfo {APP}')
    found = re.search(r'TOTAL PSS:\s+(\d+)', text)
    return int(found[1]) // 1024 if found else 0


def cpu_ticks():
    fields = sh(f'cat /proc/{pid()}/stat').split()
    return int(fields[13]) + int(fields[14]) if len(fields) > 14 else 0


def write_strokes(count, top=.3):
    """Schreibt mit dem Stift, nicht mit dem Finger."""
    commands = []
    for i in range(count):
        x = int(W * (.15 + .5 * (i % 10) / 10))
        y = int(H * (top + .05 * (i // 10)))
        commands.append(f'input stylus motionevent DOWN {x} {y}')
        for k in range(1, 5):
            commands.append(f'input stylus motionevent MOVE {x + 12 * k} {y + (25 if k % 2 else -10)}')
        commands.append(f'input stylus motionevent UP {x + 55} {y}')
    sh('; '.join(commands), timeout=300)


def is_notebook(content):
    return content[:2] == b'PK'


adb('root')
time.sleep(3)
adb('wait-for-device')
sh('settings put system accelerometer_rotation 0; settings put secure immersive_mode_confirmations confirmed')
sh('settings put global hide_error_dialogs 0; svc power stayon true; wm dismiss-keyguard')
print('Android', sh('getprop ro.build.version.release').strip(), sh('wm size').strip(), sh('wm density').strip())

# 1. Die App für diesen Prozessor.
out = adb('install', 'x64.apk', timeout=300)
check('Installation', 'Success' in out, out.strip()[-200:])
adb('logcat', '-c')
start(12)
W, H = capture().size
print('Bildschirm', W, H)
check('App startet', bool(pid()))
nodes()
time.sleep(2)
shot('willkommen')
for step in range(9):
    if tap('Los geht', tries=1, quiet=True):
        break
    if not tap('Weiter', tries=2, exact=True):
        break
shot('startseite')
labels()
errors('beim Einrichten')

tap('Notizbuch', exact=True)
shot('neues-notizbuch')
labels()
# Die Tastatur bleibt offen: „Anlegen“ muss auch daneben erreichbar sein.
if not tap('Anlegen', exact=True, tries=2):
    tap('Notizbuch', exact=True)
    tap('Anlegen', exact=True)
time.sleep(4)
tap('Eine Seite weiter', exact=True)
shot('leere-seite')
labels()

write_strokes(30)
time.sleep(1)
shot('geschrieben')
time.sleep(7)
saved = notes()
print('gespeichert:', saved)
check('Notizbuch ist gespeichert', len(saved) >= 1)

# Zuverlässig auch, wenn Android die App sofort beendet.
write_strokes(10, top=.6)
time.sleep(5)
before = notes()
check('neue Striche sind gespeichert', before != saved)
sh('input keyevent KEYCODE_HOME')
time.sleep(4)
background = cpu_ticks()
time.sleep(20)
used = cpu_ticks() - background
check('im Hintergrund kaum Strom', used < 40, f'{used * 10} ms Rechenzeit in 20 s')
sh(f'am kill {APP}')
time.sleep(1)
sh(f'am force-stop {APP}')
start(10)
shot('nach-neustart')
after = notes()
check('nach dem Beenden ist alles noch da', set(before) <= set(after))
errors('beim Schreiben und Neustart')

# Update über die vorhandene App.
out = adb('install', '-r', 'x64.apk', timeout=300)
check('Update behält die Notizen', 'Success' in out and set(after) <= set(notes()), out.strip()[-100:])
start(10)

# Drehen, Größe wechseln, dunkel.
for turn in (1, 0, 3, 0):
    sh(f'settings put system user_rotation {turn}')
    time.sleep(3)
    if turn == 1:
        shot('gedreht')
sh('wm size 1200x1920; wm density 320')
time.sleep(4)
shot('schmal')
sh('wm size reset; wm density reset')
time.sleep(3)
check('App lebt nach Drehen und Größenwechsel', bool(pid()))
errors('beim Drehen')
print('Speicher', memory(), 'MB')

# Tausende zufällige Berührungen.
for seed in (1, 2, 3):
    if not pid():
        start(10)
    out = sh(f'monkey -p {APP} -s {seed} --throttle 40 --pct-syskeys 0 --pct-appswitch 0 --pct-anyevent 0 '
             '--ignore-security-exceptions 2500', timeout=400)
    check(f'2500 zufällige Eingaben, Runde {seed}', 'CRASH' not in out and 'NOT RESPONDING' not in out,
          out.strip()[-300:] if 'CRASH' in out or 'NOT RESPONDING' in out else '')
    sh('cmd statusbar collapse')
    time.sleep(5)
    shot(f'zufall-{seed}')
    print('Speicher', memory(), 'MB')
    errors(f'bei Zufallseingaben {seed}')
check('Notizen überstehen Zufallseingaben', bool(notes()))
for path in notes():
    content = adb('exec-out', f"cat '{path}'", binary=True)
    check(f'Datei lesbar: {path.split("/")[-1]}', is_notebook(content), f'{len(content)} Bytes')

print(sh(f"cat /sdcard/Android/data/{APP}/files/logs.json /data/data/{APP}/files/logs.json 2>/dev/null")[-3000:])
adb('uninstall', APP)

# 3. Genau die Datei von der Download-Seite, über die Übersetzung für ARM.
out = adb('install', '-r', '--abi', 'arm64-v8a', 'echt.apk', timeout=300)
if check('Datei der Download-Seite lässt sich installieren', 'Success' in out, out.strip()[-200:]):
    adb('logcat', '-c')
    start(25)
    alive = bool(pid())
    print('Datei der Download-Seite läuft (übersetzt):', alive)
    shot('echt')
    if not alive:
        print(adb('logcat', '-d', '-v', 'brief', '-t', '60')[-5000:])
    adb('uninstall', APP)

finish()

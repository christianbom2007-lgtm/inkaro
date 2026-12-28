"""Hände und Augen für die Gerätetests auf Android, über adb."""
import hashlib
import io
import re
import subprocess
import sys
import time
import xml.etree.ElementTree as ET

from PIL import Image

from bericht import check, finish, picture

APP = 'de.inkaro.app'
DATA = f'/sdcard/Android/data/{APP}/files/Inkaro'


def running():
    return subprocess.run(['pgrep', '-f', 'qemu-system.*tablet'], capture_output=True).returncode == 0


def adb(*args, binary=False, timeout=60):
    for attempt in range(3):
        try:
            done = subprocess.run(['adb', *args], capture_output=True, timeout=timeout)
            if not re.search(b'device offline|no devices', done.stderr):
                return done.stdout if binary else (done.stdout + done.stderr).decode(errors='replace')
        except subprocess.TimeoutExpired:
            pass
        print('Emulator antwortet nicht:', ' '.join(args)[:80], flush=True)
        if not running():
            break
        subprocess.run(['adb', 'reconnect', 'offline'], capture_output=True, timeout=30)
        time.sleep(10)
    # tablet.sh startet das Tablet neu und den Test von vorn.
    print('Der Emulator ist', 'stumm' if running() else 'abgestürzt', flush=True)
    sys.exit(75)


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
    sys.exit(75)


def shot(name):
    try:
        picture(name, capture())
    except OSError as error:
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
            if not label and node.get('class') == 'android.widget.EditText':
                # Den Hinweis eines leeren Feldes nennt Android hier nicht.
                label = 'Textfeld'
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
        found = nodes()
        # Flutter fasst nebeneinander stehende Texte zu einem Namen zusammen.
        hits = [n for n in found if n[0] == label or not exact and n[0].startswith(label)]
        hits = hits or [n for n in found if label in n[0].split('\n')]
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
    # The keyboard of the emulator falls over by itself now and then.
    # So does the graphics process of Chrome, which only shows Google's page.
    bad = [line for line in bad if 'putmethod.latin' not in line
           and not ('CompositorGpuTh' in line and 'ileged_process' in line)]
    check(f'keine Abstürze {since}'.strip(), log and not bad)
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
    W, H = capture().size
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


def prepare():
    adb('root')
    time.sleep(3)
    adb('wait-for-device')
    sh('settings put system accelerometer_rotation 0; settings put secure immersive_mode_confirmations confirmed')
    sh('settings put global hide_error_dialogs 0; svc power stayon true; wm dismiss-keyguard')


def skip_introduction():
    for step in range(9):
        if tap('Los geht', tries=1, quiet=True):
            break
        if not tap('Weiter', tries=2, exact=True):
            break

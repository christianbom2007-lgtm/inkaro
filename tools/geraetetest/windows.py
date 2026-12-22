"""Installiert Inkaro unter Windows und bedient es."""
import glob
import hashlib
import os
import subprocess
import time
import zipfile

from PIL import ImageGrab
from pywinauto import Desktop, mouse
from pywinauto.keyboard import send_keys

from bericht import check, finish, picture

HOME = os.path.expanduser('~')


def shot(name):
    try:
        picture(name, ImageGrab.grab())
    except Exception as error:
        print('kein Bild', name, error)


def find_exe():
    for base in (os.environ['LOCALAPPDATA'] + r'\Programs', os.environ['ProgramFiles']):
        path = base + r'\Inkaro\inkaro.exe'
        if os.path.exists(path):
            return path


def window():
    for _ in range(30):
        found = [w for w in Desktop(backend='uia').windows() if 'Inkaro' in w.window_text()
                 and 'Setup' not in w.window_text()]
        if found:
            return found[0]
        time.sleep(1)


def elements():
    found = []
    try:
        for e in window().descendants():
            name = (e.window_text() or '').strip()
            if name:
                found.append((name, e.rectangle()))
    except Exception as error:
        print('Elemente:', error)
    return found


def labels():
    print('SICHTBAR', [name.replace('\n', ' / ')[:50] for name, _ in elements()][:80])


def tap(label, exact=False, wait=2.0, tries=4, quiet=False):
    for _ in range(tries):
        hits = [r for name, r in elements() if (name == label if exact else name.startswith(label))]
        hits = [r for r in hits if r.width() > 0 and r.height() > 0]
        if hits:
            r = min(hits, key=lambda r: r.width() * r.height())
            mouse.click(coords=(r.mid_point().x, r.mid_point().y))
            time.sleep(wait)
            return True
        time.sleep(1.5)
    if not quiet:
        check(f'Knopf „{label}“ gefunden', False)
        labels()
        shot('fehlt-' + label)
    return False


def running():
    return 'inkaro.exe' in subprocess.run(['tasklist'], capture_output=True, text=True, errors='replace').stdout


def notes():
    found = {}
    for path in glob.glob(HOME + r'\Documents\Inkaro\Documents\**\*.bfly', recursive=True):
        found[path] = hashlib.md5(open(path, 'rb').read()).hexdigest()
    return found


def install():
    done = subprocess.run(['Inkaro-Setup.exe', '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/CURRENTUSER',
                           '/LOG=setup.log'], timeout=300)
    return done.returncode


def draw(rect, count, top):
    for i in range(count):
        x = int(rect.left + rect.width() * (.2 + .05 * (i % 10)))
        y = int(rect.top + rect.height() * (top + .05 * (i // 10)))
        mouse.press(coords=(x, y))
        for k in range(1, 6):
            mouse.move(coords=(x + 8 * k, y + (12 if k % 2 else -6)))
            time.sleep(.01)
        mouse.release(coords=(x + 40, y))
        time.sleep(.05)


check('Installation ohne Administrator', install() == 0)
exe = find_exe()
check('Programm ist da', bool(exe), str(exe))
app = subprocess.Popen([exe])
time.sleep(12)
check('Programm läuft', app.poll() is None)
w = window()
check('Fenster ist offen', w is not None)
w.maximize()
time.sleep(3)
elements()
time.sleep(2)
shot('willkommen')
for step in range(9):
    if tap('Los geht', tries=1, quiet=True):
        break
    if not tap('Weiter', exact=True, tries=2):
        break
shot('startseite')
labels()
tap('Notizbuch', exact=True)
shot('neues-notizbuch')
labels()
tap('Anlegen', exact=True)
time.sleep(4)
shot('leere-seite')
labels()
tap('Eine Seite weiter', exact=True)
rect = window().rectangle()
# Unter Windows ist zuerst die Hand gewählt. P nimmt den Stift nicht, also klicken.
tap('Stift', tries=1, quiet=True) or tap('Pen', tries=1, quiet=True) or mouse.click(coords=(
    rect.right - int(rect.width() * .034), rect.top + int(rect.height() * .315)))
time.sleep(1)
draw(rect, 20, .35)
time.sleep(1)
shot('geschrieben')
time.sleep(7)
saved = notes()
print('gespeichert:', saved)
check('Notizbuch ist gespeichert', bool(saved))
draw(rect, 5, .6)
# Sofort schließen: Der letzte Strich darf nicht fehlen.

# Schließen wie ein Mensch, wieder öffnen.
window().close()
time.sleep(6)
changed = notes()
check('neue Striche sind trotz sofortigem Schließen gespeichert', changed != saved)
check('schließt sauber', not running())
if running():
    shot('schliesst-nicht')
    subprocess.run(['taskkill', '/F', '/IM', 'inkaro.exe'])
subprocess.Popen([exe])
time.sleep(10)
new = window()
check('Fenster kommt so groß wieder, wie es war', new is not None and new.is_maximized())
check('startet wieder', running() and set(changed) <= set(notes()))
shot('zweiter-start')

# Zweiter Start darf nichts beschädigen, Update bei laufendem Programm auch nicht.
check('Update über die vorhandene App', install() == 0)
time.sleep(3)
check('Update behält die Notizen', set(changed) <= set(notes()))
subprocess.run(['taskkill', '/F', '/IM', 'inkaro.exe'], capture_output=True)
if changed:
    path = sorted(changed)[0]
    os.startfile(path)
    time.sleep(12)
    check('Doppelklick auf eine Notiz öffnet sie', running())
    shot('doppelklick')
    labels()
    check('Datei ist heil', zipfile.ZipFile(path).testzip() is None)
subprocess.run(['taskkill', '/F', '/IM', 'inkaro.exe'], capture_output=True)
time.sleep(2)
events = subprocess.run(
    ['powershell', '-Command',
     "Get-WinEvent -FilterHashtable @{LogName='Application';Level=2} -MaxEvents 20 -ErrorAction SilentlyContinue | "
     "Where-Object Message -match inkaro | ForEach-Object { $_.Message }"],
    capture_output=True, text=True, errors='replace').stdout.strip()
check('keine Abstürze', not events, events[:1500])
for path in glob.glob(os.environ['APPDATA'] + r'\**\logs*.json', recursive=True):
    if 'nkaro' in path:
        print(path, open(path, encoding='utf-8', errors='replace').read()[-2500:])
uninstaller = glob.glob(os.path.dirname(exe) + r'\unins*.exe')
subprocess.run([uninstaller[0], '/VERYSILENT', '/SUPPRESSMSGBOXES'], timeout=120)
time.sleep(5)
check('Deinstallation behält die Notizen', not os.path.exists(exe) and set(changed) <= set(notes()))
finish()

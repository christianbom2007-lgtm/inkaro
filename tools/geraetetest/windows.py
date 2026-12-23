"""Installiert Inkaro unter Windows und bedient es."""
import ctypes
import glob
import hashlib
import os
import random
import statistics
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


def seen(label):
    # Flutter fasst Texte, die beieinander stehen, zu einem zusammen.
    return any(label in name for name, _ in elements())


def running():
    return 'inkaro.exe' in subprocess.run(['tasklist'], capture_output=True, text=True, errors='replace').stdout


def notes():
    found = {}
    for path in glob.glob(HOME + r'\Documents\Inkaro\Documents\**\*.bfly', recursive=True):
        found[path] = hashlib.md5(open(path, 'rb').read()).hexdigest()
    return found


def process():
    """Rechenzeit in Sekunden und Arbeitsspeicher in MB."""
    done = subprocess.run(
        ['powershell', '-NoProfile', '-Command',
         '[Console]::Out.Write((Get-Process inkaro | ForEach-Object '
         '{ "$([int]($_.CPU*1000)) $([int]($_.WorkingSet64/1MB))" }))'],
        capture_output=True, text=True, errors='replace').stdout.split()
    return (int(done[0]) / 1000, int(done[1])) if len(done) >= 2 else (0, 0)


def reaction(rect):
    """Zeit vom Strich bis er auf dem Bildschirm steht. Enthält das Abfotografieren."""
    # Ohne die eingebauten Pausen von pywinauto, die zählen sonst mit.
    user = ctypes.windll.user32
    times = []
    for i in range(8):
        x = int(rect.left + rect.width() * (.25 + .05 * i))
        y = int(rect.top + rect.height() * .75)
        box = (x - 4, y - 14, x + 60, y + 24)
        mouse.move(coords=(x, y))
        time.sleep(.4)
        mouse.press(coords=(x, y))
        before = ImageGrab.grab(box).tobytes()
        start = time.perf_counter()
        for k in range(1, 5):
            user.SetCursorPos(x + 10 * k, y + (9 if k % 2 else -9))
            time.sleep(.002)
        while time.perf_counter() - start < 2 and ImageGrab.grab(box).tobytes() == before:
            pass
        times.append((time.perf_counter() - start) * 1000)
        mouse.release(coords=(x + 40, y))
    grabs = []
    for _ in range(5):
        start = time.perf_counter()
        ImageGrab.grab(box)
        grabs.append((time.perf_counter() - start) * 1000)
    return statistics.median(times), statistics.median(grabs)


def monkey(rect, count):
    """Klickt, zieht, rollt und tippt wild in der App herum."""
    dice = random.Random(7)
    keys = ['a', 'b', '1', '{SPACE}', '{ESC}', '{DELETE}', '^z', '^y', '^a', '^c', '^v', '{TAB}', '{ENTER}',
            '{PGDN}', '{PGUP}']
    for _ in range(count):
        if not running():
            return False
        # Nicht auf Minimieren und Schließen, sonst prüft der Rest nichts.
        x = dice.randint(rect.left + 12, rect.right - 12)
        y = dice.randint(rect.top + 60, rect.bottom - 60)
        what = dice.random()
        try:
            if what < .5:
                mouse.click(coords=(x, y))
            elif what < .7:
                mouse.press(coords=(x, y))
                mouse.move(coords=(min(rect.right - 12, x + dice.randint(10, 200)), y + dice.randint(-40, 40)))
                mouse.release(coords=(x, y))
            elif what < .85:
                mouse.scroll(coords=(x, y), wheel_dist=dice.randint(-4, 4))
            else:
                send_keys(dice.choice(keys))
        except Exception as error:
            print('Zufall', error)
        time.sleep(.03)
    return running()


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
began = time.perf_counter()
app = subprocess.Popen([exe])
window()
print(f'MESSUNG Fenster nach {time.perf_counter() - began:.1f} s')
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
# Unter Windows ist zuerst die Hand gewählt.
for pen in ('Füller', 'Kugelschreiber', 'Stift', 'Pen'):
    if tap(pen, tries=1, quiet=True):
        break
else:
    check('Stift gefunden', False)
time.sleep(1)
draw(rect, 20, .35)
time.sleep(1)
shot('geschrieben')
time.sleep(7)
saved = notes()
print('gespeichert:', saved)
check('Notizbuch ist gespeichert', bool(saved))
ms, grab = reaction(rect)
# Diese Rechner haben keine Grafikkarte, alles Zeichnen macht der Prozessor.
check('Striche erscheinen auch ohne Grafikkarte zügig', ms < 700, f'{ms:.0f} ms, davon {grab:.0f} ms je Foto')
time.sleep(6)
cpu, memory = process()
time.sleep(20)
later, memory = process()
check('im Leerlauf kaum Rechenzeit', later - cpu < 2, f'{(later - cpu) * 1000:.0f} ms in 20 s')
check('Arbeitsspeicher bleibt klein', 0 < memory < 900, f'{memory} MB')
saved = notes()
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
# Die Startseite nur mit Tastatur und Maus, wie am Schreibtisch üblich.
name = os.path.basename(sorted(changed)[0])[:-5] if changed else ''
send_keys('{F1}')
for _ in range(6):
    # Die Texte für Vorlesehilfen kommen etwas nach dem Bild.
    time.sleep(1.5)
    if seen('Im Notizbuch'):
        break
check('F1 zeigt die Tastenkürzel', seen('Im Notizbuch'))
shot('tastenkuerzel')
send_keys('{ESC}')
time.sleep(1.5)
send_keys('^a')
time.sleep(1.5)
check('Strg+A wählt die Notizbücher aus', any('ausgewählt' in label for label, _ in elements()))
shot('auswahl')
send_keys('{ESC}')
time.sleep(1)
places = [r for label, r in elements() if name and label.startswith(name) and r.width() > 0]
if places:
    place = min(places, key=lambda r: r.width() * r.height())
    mouse.right_click(coords=(place.mid_point().x, place.mid_point().y))
    time.sleep(1.5)
check('Rechtsklick öffnet das Menü einer Notiz', seen('Umbenennen'))
shot('rechtsklick')
send_keys('{ESC}')
time.sleep(1)
before = process()[1]
# Die Zufallstasten können auch alles in den Papierkorb werfen.
kept = {path: open(path, 'rb').read() for path in notes()}
check('600 zufällige Eingaben überstanden', monkey(window().rectangle(), 600))
shot('zufall')
send_keys('{ESC}{ESC}')
time.sleep(5)
print('MESSUNG Speicher vor und nach dem Zufall', before, process()[1], 'MB')
for path in notes():
    check('Datei nach dem Zufall heil', zipfile.ZipFile(path).testzip() is None)
if not notes():
    for path, data in kept.items():
        os.makedirs(os.path.dirname(path), exist_ok=True)
        open(path, 'wb').write(data)
changed = notes() or changed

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

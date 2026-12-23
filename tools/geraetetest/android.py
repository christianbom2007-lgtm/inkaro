"""Bedient Inkaro auf einem Android-Gerät über adb."""
import time

from geraet import *

prepare()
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
skip_introduction()
shot('startseite')
labels()
# Die obere Zeile darf nicht unter die Uhr rutschen.
dpi = int(re.findall(r'\d+', sh('wm density'))[-1])
tops = [box[1] for label, _, box in nodes() if label.startswith('Notizbuch')]
check('Oben bleibt Platz für die Statusleiste', tops and min(tops) >= 24 * dpi // 160, f'{tops} bei {dpi} dpi')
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

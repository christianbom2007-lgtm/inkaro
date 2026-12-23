"""Aufgaben ohne Konto und das Widget auf dem Startbildschirm."""
from geraet import *


def tippen(text):
    """Ist der Emulator langsam, kommt der erste Buchstabe doppelt an."""
    for _ in range(3):
        sh(f'input text {text}')
        time.sleep(1.5)
        if not visible(text[0] + text):
            return
        sh('input keyevent KEYCODE_MOVE_END ' + 'KEYCODE_DEL ' * (len(text) + 1))
        time.sleep(1)


prepare()
out = adb('install', '-r', 'x64.apk', timeout=300)
check('Installation', 'Success' in out, out.strip()[-200:])
adb('logcat', '-c')
start(12)
skip_introduction()


def visible(text):
    return any(text in label for label, _, _ in nodes())


def wait_for(text, there=True, seconds=40):
    for _ in range(seconds // 3):
        if visible(text) == there:
            return True
        time.sleep(3)
    return False


check('Reiter „Aufgaben“ ist da', tap('Aufgaben'))
shot('aufgaben-leer')
labels()
tap('Textfeld')
tippen('Milch')
sh('input keyevent KEYCODE_ENTER')
check('Aufgabe ohne Konto angelegt', wait_for('Milch', seconds=12))
sh('cmd input_method hide 0; input keyevent KEYCODE_ESCAPE')
time.sleep(1)
shot('aufgaben-app')

if tap('Mehr', exact=True) and tap('Widgets für den Startbildschirm', wait=3):
    shot('widget-auswahl')
    labels()
    tap('Abhaken und neue notieren', wait=4)
    labels()
    shot('widget-frage')
    for label in ('Add to home screen', 'Add automatically', 'Add widget', 'Add'):
        if tap(label, tries=1, quiet=True):
            break
    sh('input keyevent KEYCODE_HOME')
    time.sleep(4)
    placed = 'TaskWidget' in sh("dumpsys appwidget | sed -n '/^Widgets:/,/^Hosts:/p'")
    if check('Widget liegt auf dem Startbildschirm', placed):
        found = visible('Milch')
        for _ in range(3):
            if found:
                break
            W, H = capture().size
            sh(f'input swipe {W * 4 // 5} {H // 2} {W // 5} {H // 2} 200')
            time.sleep(2)
            found = visible('Milch')
        check('Widget zeigt die Aufgabe', found)
        shot('widget')
        labels()
        # Ab hier muss alles ohne die App gehen.
        sh(f'am kill {APP}')
        time.sleep(2)
        check('App ist zu', not pid(), pid())
        if tap('Neue Aufgabe', wait=3):
            tippen('Brot')
            time.sleep(1)
            shot('widget-neu')
            labels()
            tap('Morgen', exact=True, wait=1)
            tap('Hinzufügen', exact=True, wait=1)
            check('Das Mini-Fenster bleibt für die nächste offen', visible('hinzugefügt'))
            tippen('Eier')
            tap('Hinzufügen', exact=True, wait=1)
            shot('widget-zwei')
            tap('Fertig', exact=True)
            check('Neue Aufgaben stehen im Widget', wait_for('Brot') and visible('Eier'))
            check('mit ihrem Tag', visible('morgen'))
            shot('widget-gefuellt')
        if tap('Eier', exact=True, wait=3):
            shot('widget-bearbeiten')
            tap('Löschen', exact=True, wait=1)
            check('Gelöschtes verschwindet', wait_for('Eier', there=False))
        if tap('„Milch“ abhaken', wait=1):
            check('Abgehaktes verschwindet', wait_for('Milch', there=False))
        sh(f'am start -n {APP}/dev.linwood.butterfly.TaskLookActivity')
        time.sleep(3)
        check('Aussehen lässt sich einstellen', visible('Durchsichtig'))
        shot('widget-aussehen')
        tap('Fertig', exact=True)
        time.sleep(8)
        shot('widget-danach')
        errors('im Widget')
        start(10)
        tap('Aufgaben')
        check('Die App kennt beides', visible('Brot') and not visible('Eier') and visible('Heute erledigt: 1'))
        shot('aufgaben-danach')
errors('bei den Aufgaben')

# Ein Termin landet im Kalender und auf dem Startbildschirm.
sh(f'am force-stop {APP}')
start(10)
check('Reiter „Kalender“ ist da', tap('Kalender', wait=4))
shot('kalender')
if check('Neuer Termin', tap('Termin', exact=True, wait=3)):
    tippen('Probe')
    sh('cmd input_method hide 0')
    time.sleep(1)
    shot('termin-neu')
    tap('Speichern', exact=True, wait=3)
    check('Der Termin steht im Kalender', wait_for('Probe', seconds=12))
    shot('kalender-termin')
    if tap('Mehr zum Kalender') and tap('Widgets für den Startbildschirm', wait=3):
        tap('Die nächsten Termine als Liste', wait=4)
        for label in ('Add to home screen', 'Add automatically', 'Add widget', 'Add'):
            if tap(label, tries=1, quiet=True):
                break
        sh('input keyevent KEYCODE_HOME')
        time.sleep(4)
        placed = 'DayWidget' in sh("dumpsys appwidget | sed -n '/^Widgets:/,/^Hosts:/p'")
        if check('Kalender-Widget liegt auf dem Startbildschirm', placed):
            found = visible('Probe')
            for _ in range(3):
                if found:
                    break
                W, H = capture().size
                sh(f'input swipe {W * 4 // 5} {H // 2} {W // 5} {H // 2} 200')
                time.sleep(2)
                found = visible('Probe')
            check('Es zeigt den Termin', found)
            shot('kalender-widget')
            labels()
errors('beim Kalender')

# Die kleinen Widgets, jedes auf einem frischen Weg durch die App.
for name, label, sign in (
        ('MonthWidget', 'Ein Punkt an jedem Tag mit Terminen', str(time.localtime().tm_year)),
        ('CountdownWidget', 'Wie viele Tage noch bleiben', 'Keine Klausur oder Frist'),
        ('StartWidget', 'Notizbuch, Tagesseite und Suche', 'Notizbuch'),
        ('RecentWidget', 'Mit einem Tipp weiterschreiben', 'Zuletzt geöffnet')):
    sh(f'am force-stop {APP}')
    start(8)
    if not (tap('Kalender', wait=3) and tap('Mehr zum Kalender')
            and tap('Widgets für den Startbildschirm', wait=3) and tap(label, wait=4)):
        check(f'{name} steht zur Auswahl', False)
        continue
    for button in ('Add to home screen', 'Add automatically', 'Add widget', 'Add'):
        if tap(button, tries=1, quiet=True):
            break
    sh('input keyevent KEYCODE_HOME')
    time.sleep(4)
    placed = name in sh("dumpsys appwidget | sed -n '/^Widgets:/,/^Hosts:/p'")
    if not check(f'{name} liegt auf dem Startbildschirm', placed):
        continue
    found = visible(sign)
    for _ in range(3):
        if found:
            break
        W, H = capture().size
        sh(f'input swipe {W * 4 // 5} {H // 2} {W // 5} {H // 2} 200')
        time.sleep(2)
        found = visible(sign)
    check(f'{name} zeigt seinen Inhalt', found and not visible('Problem loading widget'))
    shot(name.lower())
for place, sign in (('kalender', 'Mehr zum Kalender'), ('tag', 'Tagesnotiz'), ('neu', 'Abbrechen')):
    # Auch bei offener App muss der Weg stimmen.
    sh(f"am start -n {APP}/dev.linwood.butterfly.MainActivity -d 'inkaro://start/{place}'")
    time.sleep(8)
    shot(f'ort-{place}')
    check(f'Aus dem Widget nach „{place}“', visible(sign))
errors('bei den kleinen Widgets')

# Tagesseite, Landkarte und der QR-Code vom Papier.
sh(f'am force-stop {APP}')
start(10)
check('Tagesseite', tap('Tagesseite', wait=6))
check('Sie zeigt Wetter und Kalender', visible('Ort wählen') and visible('Mit Google verbinden'))
shot('dashboard')
check('Tagesnotiz', tap('Tagesnotiz', wait=8))
check('Das Blatt liegt im Heft „Tagesseiten“', any('Tagesseiten' in e for e in notes()), str(notes()))
shot('tagesseite')
errors('auf der Tagesseite')
sh(f'am force-stop {APP}')
start(10)
check('Landkarte', tap('Landkarte', wait=5))
check('Das Heft ist ein Stern', visible('Tagesseiten'))
shot('landkarte')
sh(f'am force-stop {APP}')
page = time.strftime('%d.%m.%Y', time.localtime())
for name, there in (('Tagesseiten', True), ('Fehlt', False)):
    # So ruft die Kamera-App den Link auf, einmal kalt und einmal bei offener App.
    sh(f"am start -a android.intent.action.VIEW -d 'inkaro://blatt?h={name}.bfly&s={page}' {APP}")
    time.sleep(12)
    shot(f'qr-{name.lower()}')
    check(f'QR-Link: {name}', visible('nicht auf diesem Gerät') != there and bool(pid()))
errors('beim QR-Link')
adb('uninstall', APP)
finish()

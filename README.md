<p align="center">
  <img src="docs/bilder/logo.png" width="104" alt="">
</p>

<h1 align="center">Inkaro</h1>

<p align="center">
  Notizbücher für den Stift, auf Android-Tablets und Windows.<br>
  Frei, ohne Konto und mit offenem Quelltext.
</p>

<p align="center">
  <a href="https://github.com/christianbom2007-lgtm/inkaro/releases/tag/aktuell"><b>Herunterladen</b></a>
  &nbsp;·&nbsp; <a href="#erste-schritte">Erste Schritte</a>
  &nbsp;·&nbsp; <a href="#was-die-app-kann">Was die App kann</a>
  &nbsp;·&nbsp; <a href="DATENSCHUTZ.md">Datenschutz</a>
</p>

[![Ausschnitte aus dem Film: Startseite, Schreiben, Marker, Mindmap, Windows, Kalender](docs/bilder/film.webp)](docs/film/inkaro-deutsch.mp4)

<p align="center">Der ganze Film dauert 82 Sekunden: <a href="docs/film/inkaro-deutsch.mp4">deutsch</a> oder <a href="docs/film/inkaro-englisch.mp4">englisch</a></p>

Inkaro ist für Vorlesung und Schule gemacht: das Skript öffnen, daneben mitschreiben, Wichtiges markieren und später am Computer alles wiederfinden. Geschrieben wird auf dem Tablet mit dem Stift, gelesen und getippt auch unter Windows. Am Computer reichen Maus und Tastatur: Rechtsklick, mehrere Notizbücher auswählen, Dateien ins Fenster ziehen, und F1 zeigt alle Tastenkürzel. Wer Obsidian benutzt, hat seine Notizbücher dort automatisch als PDF und Notiz.

![Ein Skript mit karierter Notizspalte](docs/bilder/skript.png)

Die App ist noch jung. Sie ist für den eigenen Gebrauch entstanden und wird Stück für Stück ausgebaut. Was schon geht und was noch fehlt, steht offen in [ANFORDERUNGEN.md](ANFORDERUNGEN.md). Bitte noch nichts Wichtiges nur hier ablegen.

## Installieren

Die aktuellen Dateien liegen auf der [Download-Seite](https://github.com/christianbom2007-lgtm/inkaro/releases/tag/aktuell).

**Windows:** `Inkaro-Setup.exe` herunterladen und starten. Windows warnt beim ersten Mal, weil das Programm nicht mit einem gekauften Zertifikat unterschrieben ist. Unter „Weitere Informationen“ lässt es sich trotzdem ausführen.

**Android:** `Inkaro.apk` auf dem Tablet öffnen und die Installation aus dieser Quelle erlauben. Die App läuft auf Geräten mit 64-Bit-ARM-Prozessor, das sind praktisch alle Tablets der letzten Jahre. Neue Fassungen lassen sich einfach darüber installieren, die Notizen bleiben dabei erhalten. Meldet Android einen Konflikt, stammt die alte App noch aus der Zeit vor dem festen Schlüssel: dann erst die Notizen abgleichen oder exportieren, die alte App entfernen und die neue installieren.

## Erste Schritte

Beim ersten Start fragt eine kurze Einführung nach Aussehen, Schreibhand, Papier und Titelblatt. Danach zeigt ein Tutorial in zehn kleinen Vorführungen, wie alles geht. Beides steckt später hinter dem Fragezeichen auf der Startseite.

![Ein Kapitel aus dem Tutorial](docs/bilder/tutorial.png)

Das Wichtigste in Kürze:

- Oben rechts auf „Notizbuch“ tippen, Titelblatt und Papier wählen, losschreiben.
- Sobald ein Stift benutzt wird, schreibt nur noch er. Der Finger scrollt, die aufliegende Hand zählt nicht.
- Verschreiber kritzelt man einfach durch. Hält man den Stift am Ende eines Strichs kurz still, wird daraus eine gerade Linie oder eine saubere Form.
- Zweimal auf den Radierer tippen wechselt zwischen ganzem Strich und einzelner Stelle.
- „Nur Marker“ neben dem Radierer nimmt Markierungen weg und lässt die Schrift stehen. Ab Werk ist es aus.
- Unten links auf der Startseite verbindet man den Abgleich und den Obsidian-Vault. Ohne Anmeldung bleiben alle Notizen auf dem Gerät.

## Was die App kann

### In der Vorlesung

![Import eines Skripts mit Auswahl der Seiten und der Notizspalte](docs/bilder/import.png)

- PDFs beschreiben, Ausschnitte und Text daraus kopieren, auf Wunsch dunkel lesen
- Jede PDF-Seite wird ein eigenes Blatt, auf Wunsch mit karierter, linierter oder leerer Notizspalte daneben; die Spalte lässt sich später ändern
- Word, PowerPoint, Excel, OpenDocument, RTF und CSV werden beim Import auf dem Gerät in PDF umgewandelt
- Hefte aus Goodnotes, Notability und Samsung Notes öffnen und mit denselben Strichen weiterschreiben; was nicht mitkommt, sagt die App
- Quelltext mit Zeilennummern und Farben, Jupyter-Notizbücher mit ihren gespeicherten Ergebnissen
- Marker, der unter der Schrift liegt, auch auf dunklen PDFs
- Suche mit Strg+F: findet Wörter auch im Text der eingefügten PDFs, in Mindmaps, ER-Modellen und Quelltext und springt an die Stelle
- Suche auf der Startseite: findet Wörter auf den Seiten aller Notizbücher, auch in PDFs, und öffnet das Heft auf der richtigen Seite
- Eine zweite Seite im kleinen Fenster daneben, etwa die Formelsammlung
- Laserpointer, dessen Spur nach einem Moment verglüht

### Schreiben und Zeichnen

Wer den Stift am Ende eines Strichs kurz still hält, bekommt eine gerade Linie oder eine saubere Form:

![Aus freihändigen Strichen werden Linie, Kreis und Dreieck](docs/bilder/clip-formen.webp)

- A3-Papier mit Rand als Standard, dazu viele andere Papiere und Whiteboards ohne Rand
- Eigene Seiten als Vorlage speichern und wiederverwenden
- Alle Blätter eines Notizbuchs laufen durchgehend von oben nach unten
- Mehrere Hefte offen: Tabs über dem Blatt wechseln mit einem Tipp oder Strg+Tab, jedes Heft merkt sich seine Stelle
- Gestrichelte und gepunktete Linien, gefüllte Formen, Lineal und Geodreieck
- Getippter Text genau auf den Linien des Papiers
- Zum Zeichnen eine eigene Gruppe, die sonst nicht im Weg steht: Bleistift, Kreide, Pinsel und andere Spitzen, eine Pinselwerkstatt, ruhige Hand, Symmetrie und Mandala, Hilfen für die Perspektive, Flächen füllen und verwischen
- Ebenen mit Deckkraft, Sperre, Mischmodus und Umrissmaske, dazu eine blasse Ebene zum Abpausen
- Ein Bild zum Abpausen unterlegen oder als Vorlage daneben zeigen, das Blatt im Spiegel prüfen, passende Farben finden, auch aus einem Foto, und die Entstehung als Zeitraffer ansehen oder als GIF speichern

### Lernen und Rechnen

![Geodreieck und wissenschaftlicher Taschenrechner](docs/bilder/clip-geodreieck.webp)

- Taschenrechner über dem Blatt: Brüche, Wurzeln und Hochzahlen stehen da wie im Schulbuch, das Ergebnis zuerst genau und auf Wunsch als Dezimalzahl
- Karteikarten aus Klebeband und aus allem, was sich auswählen lässt, mit Wiederholung nach Abstand und den fälligen Karten auf der Tagesseite. Die Abstände richten sich nach jeder Karte und danach, wie schnell man ein Heft vergisst (FSRS)
- Karteikarten als Stapel für Anki und AnkiDroid ausgeben, mit Bildern und Lernstand
- KI-Hilfe ohne Anbindung: Inkaro schreibt den Prompt mit dem Text der Seiten, du fügst ihn in eine KI deiner Wahl ein und ihre Antwort zurück. Nach einer Vorschau werden daraus Markierungen im Skript, Lernzettel und Karteikarten
- Funktionen eintippen und als Schaubild auf das Blatt legen, mit Nullstellen und Extrempunkten
- Kleine Programme in Python oder JavaScript schreiben, ausführen und mit ihrer Ausgabe auf das Blatt legen. Sie laufen in einem eigenen, abgeschotteten Interpreter ohne Zugriff auf Dateien und Internet, und nur auf Knopfdruck
- Begriffe einmal erklären und von jeder Stelle aus nachschlagen
- Vortragsansicht: Der zweite Bildschirm zeigt die Seite, das eigene Gerät Notizen, Uhr und nächste Seite

Klebeband verdeckt die Antwort, bis man darauf tippt:

![Klebeband deckt Antworten ab](docs/bilder/clip-klebeband.webp)

Mindmaps, ER-Modelle und Tabellen lassen sich mit der Schrift zusammen verschieben:

![Eine Mindmap wächst](docs/bilder/clip-mindmap.webp)

### Scannen

![Ein Foto vor und nach dem Scannen](docs/bilder/scannen.png)

- Die Kamera findet den Blattrand, löst bei ruhigem Bild aus, zieht das Blatt gerade und gleicht Schatten aus
- Bilder zuschneiden und entzerren
- QR-Code auf dem Ausdruck, der beim Scannen zur Seite zurückführt

### Den Tag im Blick

![Die Tagesseite mit Wetter, Terminen und Aufgaben](docs/bilder/tagesseite.png)

- Tagesseite mit Aufgaben, Terminen und dem Wetter Stunde für Stunde
- Kalender mit Tag, Woche, Monat und Liste: Stundenplan, Klausuren mit Countdown, Termine durch Ziehen verschieben, Aufgaben in freie Zeit legen
- Zu jedem Termin eine Notiz, dazu Wochen- und Monatsblätter zum Beschreiben
- Andere Kalender als Link oder `.ics`-Datei, Google Kalender zum Mitlesen; eigene Termine auf Wunsch auch dort sichtbar
- Das Wetter ist der Durchschnitt aus vier Wetterdiensten. Sind sie sich uneins, steht es dabei
- Eigene Aufgabenliste, auch mit Google Tasks und Aufgaben aus Obsidian
- Sechs Widgets für den Android-Startbildschirm: Aufgaben, Kalender, Monat, Tage bis zur nächsten Klausur, Schnellstart und zuletzt geöffnete Notizbücher
- Gewohnheiten zum Abhaken und ein Tagebuch, beides auf Wunsch auf der Tagesseite
- Landkarte aller Notizen: jeder Ordner eine Galaxie, mit Vorschau, Zeitreise und Vorschlägen. Verbindungen lassen sich von Stern zu Stern ziehen
- Links auf einzelne Seiten, auf Wunsch mit Bild. Gedrückt halten zeigt die Seite oder stellt sie daneben, ein Knopf führt zurück
- Schlagwörter für Notizbücher, im Menü vergeben oder als `#klausur` auf die Seite getippt

### Am Handy

- Eigene Startseite mit Leiste unten: Heute, Notizen, Lernen und mit einem Tipp etwas Neues
- Schnellnotiz tippen, sie landet auf einem Blatt im Notizbuch „Schnellnotizen“ oder in einem anderen
- Foto direkt in ein Notizbuch, begradigt wie beim Scannen
- Fällige Karteikarten aus allen Notizbüchern im Vollbild, mit dem Daumen gewischt
- Skripte und Getipptes als fließender Text in lesbarer Größe

### Sicher und überall

![Tablet und Computer zeigen dieselbe Seite](docs/bilder/clip-abgleich.webp)

- Laufender Abgleich mit Google Drive, Nextcloud, WebDAV oder einem Ordner. Haben zwei Geräte dasselbe Notizbuch geändert, werden die Seiten zusammengeführt. Geht das nicht eindeutig, bleiben beide Fassungen erhalten
- Zu Google Drive gehen bei großen Notizbüchern nur die Änderungen statt der ganzen Datei
- Ältere Fassungen ansehen, zurückholen und Seite für Seite mit dem jetzigen Stand vergleichen, Papierkorb für Gelöschtes
- Kapitel im Notizbuch mit Inhaltsverzeichnis an der Seite. Nach jedem Sprung führt ein Knopf zurück. Auf Wunsch schlägt Claude die Kapitel vor
- Notizbücher zusätzlich als lesbare PDFs in Google Drive und im Obsidian-Vault, am Computer und auf dem Tablet. In Obsidian dazu die Landkarte als Canvas, die Karteikarten für das Plugin „Spaced Repetition“ und eine Liste aller Begriffe
- Ein Notizbuch als Link teilen, zum Ansehen im Browser auch ohne Inkaro. Dahinter liegt ein PDF im eigenen Google Drive, das Teilen lässt sich jederzeit beenden
- Seiten oder ganze Notizbücher als PDF oder Bild ausgeben, mit wählbarer Dateigröße
- Abgabe als PDF: gewählte Seiten mit Name, Matrikelnummer, Fach und Seitenzahl im Kopf, Dateiname nach eigenem Muster, dunkle Blätter auf Wunsch weiß

### So, wie es dir gefällt

![Die Startseite](docs/bilder/startseite.png)

![Eine Auswahl der Titelblätter](docs/bilder/titelblaetter.png)

- 82 Titelblätter für Schulfächer und Studiengänge, jedes in fünf Stilen: flächig, Tafel, Blaupause, Scherenschnitt und Siebdruck
- Auf der Startseite liegt jedes Notizbuch mit seiner ersten Seite, einer anderen Seite, einem eigenen Bild oder einem gestalteten Titelblatt
- Zwei Stufen: „Einfach“ zeigt Stift, Marker, Radierer, Lasso und Text, „Alles“ jeden Knopf und jede Einstellung. Die Suche findet in beiden alles
- Sechzig Farbwelten aus je drei Farben, hell und dunkel, nach Stimmung geordnet, mit Favoriten, Zufall und Wechsel nach Jahreszeit. Jeder Ordner kann seine eigene tragen, dazu kommt eine frei wählbare Hauptfarbe
- Sechs Ansichten für die Startseite: flache Titelblätter in drei Größen, Regal, Kacheln, Liste, Zeitstrahl nach Tagen und Monaten, Seitenvorschau mit allen Blättern eines Notizbuchs in einer Reihe
- Seitenleiste und Tagesseite lassen sich ordnen, was man nicht braucht, blendet man aus. Ordner bekommen eine Farbe und ein Symbol
- Eigene Farben für Titelblätter mischen, mit Vorschau
- Baukasten für die Leisten: am Griff an jeden Rand oder frei auf das Blatt ziehen, in einem kleinen Bild des Bildschirms anordnen, festsetzen, verschmelzen, beim Schreiben ausweichen lassen, Rundung, Farben und Knöpfe selbst bestimmen. Acht Vorlagen als Anfang
- Jede Farbe der Oberfläche einzeln wählen oder an eine andere koppeln, eigene Farbwelten auch aus einem Foto, vier Symbolstile, Tempo der Bewegungen. Text bleibt dabei immer lesbar, und das Logo trägt die gewählte Farbe
- Eigene Designs unter einem Namen speichern, in der Notiz wechseln und als Datei, Link oder QR-Code weitergeben, dazu eine Galerie mit fertigen. Ein fremdes Design wird geprüft und erst gezeigt, bevor sich etwas ändert
- Was man nie braucht, lässt sich ausschalten, etwa Taschenrechner, Karteikarten oder Zeichenwerkzeuge. Die Menüs werden kürzer, in den Notizbüchern bleibt alles erhalten
- Favoritenleiste mit gemerkten Stiften und eigenen Aktionen: Ein Knopf kann mehrere Schritte hintereinander ausführen, zum Beispiel neue Seite, Datum und Uhrzeit
- Werkzeuge auf Wunsch in den Reitern Schreiben, Einfügen und Ansicht
- Hinter dem Papier und auf der Startseite ein Verlauf, ein Muster oder ein eigenes Bild, dazu ein eigenes Logo in der App
- Hell und Dunkel von Hand, nach dem System oder nach Uhrzeit
- Alle Effekte und Animationen einzeln oder mit einem Schalter gemeinsam abschaltbar

## Worauf es aufbaut

Inkaro ist eine Abspaltung von [Butterfly](https://github.com/LinwoodDev/Butterfly), einer freien Notiz-App von Linwood und vielen Mitwirkenden. Ausgangspunkt war der Commit [c69e2da](https://github.com/LinwoodDev/Butterfly/commit/c69e2dac621347cf46f3286347fd35385b57c0f4) aus der Entwicklungsversion. Zeichenfläche, Dateiformat, Werkzeuge und Übersetzungen stammen zum größten Teil von dort. Ohne diese Arbeit gäbe es Inkaro nicht. Inkaro gehört nicht zu Linwood, Fehler in Inkaro also bitte hier melden und nicht dort.

Geschrieben ist die App in Dart mit [Flutter](https://flutter.dev). Der Quelltext teilt sich so auf:

- `app` ist die eigentliche App mit Oberfläche und Zeichenfläche.
- `api` beschreibt das Dateiformat der Notizbücher.
- `packages/notiz_sync` gleicht Dateien mit Google Drive, Servern und Ordnern ab und ist von der App unabhängig.
- `tools` enthält Hilfsprogramme, auch das für die Zahlen weiter unten.

## Eine eigene Fassung daraus machen

Inkaro darf und soll abgewandelt werden, etwa für ein Fach, eine Schule oder ganz andere Zwecke. Name, Farben, Logo und die gewünschten Bereiche stehen in [`fassung.json`](fassung.json), ein Skript überträgt sie auf Windows und Android:

```bash
python3 tools/eigene_fassung.py
```

Die [Anleitung für Entwickler](docs/ENTWICKELN.md) erklärt die Felder und zeigt, wo neue Titelblätter, Dateiformate, Speicherorte und Effekte hinkommen. Eigene Designs legt man als Datei nach `app/designs`, dann stehen sie in der Galerie der App.

Die Lizenz verlangt, dass eine weitergegebene Fassung ihren Quelltext ebenfalls offenlegt.

## Wie der Code entstanden ist

Die Änderungen gegenüber Butterfly sind per Vibe-Coding entstanden: Die Wünsche und Entscheidungen kommen von einem Menschen, programmiert hat sie Claude Code, ein KI-Werkzeug von Anthropic. Zu den neuen Teilen gehören automatische Tests, die bei jeder Änderung laufen. Eine Prüfung durch erfahrene Entwickler ersetzt das nicht. Wer Fehler findet, darf gern ein Issue öffnen. In der App stellt „Fehler melden“ in den Einstellungen unter „Allgemein“ dafür einen Bericht ohne Notizinhalte zusammen.

## Zahlen

Diese Tabelle erneuert sich nach jeder Änderung von selbst.

<!-- statistik:anfang -->
Stand: 31.12.2026, gezählt ohne Leerzeilen und ohne erzeugten Code.

| | |
|---|---:|
| Zeilen Quelltext | 233.287 |
| Dateien | 921 |
| Automatische Tests | 1.357 |
| Seit der Abspaltung hinzugefügt | 129.861 Zeilen |
| Seit der Abspaltung entfernt | 5.796 Zeilen |
| Anteil, der seitdem neu ist | 56 % |
| Neue Dateien | 426 |

| Bereich | Zeilen | Anteil |
|---|---:|---:|
| Oberfläche und Zeichnen | 168.979 | 72 % |
| Tests | 49.446 | 21 % |
| Anbindung an Windows und Android, Werkzeuge | 6.203 | 3 % |
| Dateiformat | 5.913 | 3 % |
| Abgleich | 2.746 | 1 % |

Sprachen: Dart 97,9 %; Java 0,9 %; Python 0,7 %; C++ 0,5 %; Inno Setup 0,0 %.
<!-- statistik:ende -->

## Selbst bauen

Nötig sind [Flutter](https://docs.flutter.dev/get-started/install) in der Version aus `app/pubspec.yaml` und Rust.

```bash
cd app
flutter pub get
flutter run
```

Für die Anmeldung bei Google braucht ein eigener Bau eine eigene Client-ID vom Typ „Desktop-App“. Sie wird mit `--dart-define=GOOGLE_CLIENT_ID=…` und `--dart-define=GOOGLE_CLIENT_SECRET=…` übergeben. Alles andere läuft ohne.

### Fester Schlüssel für Android

Android nimmt ein Update nur an, wenn es mit demselben Schlüssel unterschrieben ist wie die installierte App. Wer die App über GitHub Actions baut, legt ihn einmal unter Windows an. In der PowerShell:

```powershell
irm https://raw.githubusercontent.com/christianbom2007-lgtm/inkaro/main/tools/schluessel.ps1 | iex
```

Das Skript erzeugt den Schlüssel auf dem eigenen Computer und führt durch das Eintragen der beiden Secrets `KEY_JKS` und `KEY_PASSWORD`. In einer Abspaltung muss vorher die Adresse des Repositorys im Skript angepasst werden.

## Datenschutz

Inkaro hat keinen eigenen Server, keine Werbung und keine Statistik. Ins Internet geht die App nur für das, was man selbst einschaltet, etwa den Abgleich mit dem eigenen Google Drive. Alle Einzelheiten stehen unter [DATENSCHUTZ.md](DATENSCHUTZ.md).

## Lizenz und Rechtliches

Der Quelltext steht wie der von Butterfly unter der [GNU AGPL 3.0](LICENSE). Man darf ihn benutzen, ändern und weitergeben, solange Änderungen unter derselben Lizenz offenliegen. Das Dateiformat im Ordner `api` steht unter [Apache 2.0](api/LICENSE), die Bilder und Logos von Butterfly unter [CC BY-SA 4.0](BRANDING_LICENSE).

Inkaro kommt ohne Gewähr. Hinweise zu Herkunft, Marken und Haftung stehen in [RECHTLICHES.md](RECHTLICHES.md), Sicherheitslücken meldet man nach [SECURITY.md](SECURITY.md).

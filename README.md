<img src="docs/bilder/logo.png" width="96" alt="">

# Inkaro

Inkaro ist eine App zum Schreiben mit dem Stift, für Android-Tablets und Windows. Man legt Notizbücher auf kariertem A3-Papier an, schreibt mit, scannt Blätter ein, markiert in PDFs und hat alles auf beiden Geräten. Wer Obsidian benutzt, findet seine Notizbücher dort automatisch als PDF und Notiz wieder.

![Eine Seite in Inkaro](docs/bilder/schreiben.png)

Die App ist noch jung. Sie ist für den eigenen Gebrauch entstanden und wird gerade Stück für Stück ausgebaut. Was schon geht und was noch fehlt, steht offen in [ANFORDERUNGEN.md](ANFORDERUNGEN.md). Bitte noch nichts Wichtiges nur hier ablegen.

## Installieren

Die aktuellen Dateien liegen auf der [Download-Seite](https://github.com/christianbom2007-lgtm/inkaro/releases/tag/aktuell).

**Windows:** `Inkaro-Setup.exe` herunterladen und starten. Windows warnt beim ersten Mal, weil das Programm nicht mit einem gekauften Zertifikat unterschrieben ist. Unter „Weitere Informationen“ lässt es sich trotzdem ausführen.

**Android:** `Inkaro.apk` auf dem Tablet öffnen und die Installation aus dieser Quelle erlauben. Die App läuft auf Geräten mit 64-Bit-ARM-Prozessor, das sind praktisch alle Tablets der letzten Jahre. Bei manchen Updates verlangt Android derzeit, die alte Fassung erst zu entfernen. Dabei gehen Notizen verloren, die nur auf dem Gerät liegen. Deshalb vorher den Abgleich einschalten oder sie exportieren.

## Erste Schritte

1. Beim ersten Start fragt eine kurze Einführung nach Schreibhand, Stift, Papier und Titelblatt. Sie lässt sich über den Zauberstab auf der Startseite wiederholen.
2. Oben rechts auf „Notizbuch“ tippen, Titelblatt und Papier wählen, losschreiben.
3. Verschreiber kritzelt man einfach durch. Hält man den Stift am Ende eines Strichs kurz still, wird daraus eine gerade Linie oder eine saubere Form.
4. Zum Scannen dient das Symbol mit dem Rahmen neben dem Titel. Die App zeigt den Blattrand schon im Kamerabild, löst aus, sobald das Blatt ruhig liegt, zieht es gerade und gleicht Schatten aus. Ein Tipp auf das kleine Bild öffnet die Ecken zum Nachziehen.

   ![Ein Foto vor und nach dem Scannen](docs/bilder/scannen.png)

5. Ein Notizbuch läuft von oben nach unten durch. Der Knopf unten links legt ein neues Blatt hinter das aktuelle.
6. Sobald ein Stift benutzt wird, schreibt nur noch er. Der Finger scrollt, die aufliegende Hand zählt nicht. Zweimal auf den Radierer tippen wechselt zwischen ganzem Strich und einzelner Stelle.
7. Mit dem Lasso wählt man aus. Ein Tipp auf die Auswahl zeigt Kopieren, Duplizieren, Löschen und mehr.
8. Unten links auf der Startseite verbindet man den Abgleich und den Obsidian-Vault. Zur Wahl stehen Google Drive, Nextcloud, WebDAV und unter Windows ein eigener Ordner.

Ohne Anmeldung bleiben alle Notizen auf dem Gerät.

## Was neu ist gegenüber Butterfly

- Startseite mit Ordnern in Ordnern, Favoriten und Papierkorb
- A3-Papier mit Rand als Standard, viele weitere Papiere, Titelblätter, dunkles Aussehen
- Kritzeln zum Löschen, Marker unter der Schrift statt darüber
- Laufender Abgleich mit Google Drive, Nextcloud, WebDAV oder einem Ordner, der bei Konflikten beide Fassungen behält
- Ältere Fassungen eines Notizbuchs ansehen und zurückholen
- Mindmaps, Tabellen, Lineal und Geodreieck, Klebeband zum Abdecken, Taschenrechner
- Gestrichelte und gepunktete Linien, gefüllte Formen
- Eine Seite oder das ganze Notizbuch als PDF oder Bild, mit wählbarer Dateigröße
- Eigener Bereich für Aufgaben mit Widget für den Android-Startbildschirm, dazu Aufgaben aus Google Tasks und Obsidian
- Notizbücher in Obsidian lesen
- Tagesseite mit fälligen Aufgaben, Terminen aus Google Kalender und dem Wetter Stunde für Stunde, dazu ein Blatt für die Notizen des Tages
- Landkarte aller Notizen und ihrer Verknüpfungen
- Eine zweite Seite im kleinen Fenster neben der eigenen, etwa die Formelsammlung
- QR-Code auf dem Ausdruck, der beim Scannen zur Seite zurückführt
- Lesbare PDFs zusätzlich zu den Notizdateien in Google Drive
- Tabellen und ER-Modelle, die mit der Schrift zusammen verschoben werden
- Umblättern, Radierkrümel, nasse Tinte und leuchtende Textmarker, jeweils einzeln abschaltbar
- Scanner mit Weißabgleich, Bilder zuschneiden und entzerren
- Ausschnitte aus Bildern und PDFs kopieren, aus PDFs auch den Text
- PDFs und Bilder mit einem Schalter dunkel lesen, wobei Farben ihren Ton behalten
- Whiteboards, die sich aus dem Notizbuch heraus öffnen lassen
- Getippter Text steht genau auf den Linien des Papiers
- Hauptfarbe frei wählbar, das App-Symbol zieht mit, auf Wunsch mit Glas-Look, dazu ein paar Animationen
- Titelblätter mit Motiven für verschiedene Fächer
- Durchgehendes Scrollen über alle Blätter eines Notizbuchs
- Kurze Werkzeugleiste mit wenigen festen Farben und Strichstärken

## Worauf es aufbaut

Inkaro ist eine Abspaltung von [Butterfly](https://github.com/LinwoodDev/Butterfly), einer freien Notiz-App von Linwood und vielen Mitwirkenden. Ausgangspunkt war der Commit [c69e2da](https://github.com/LinwoodDev/Butterfly/commit/c69e2dac621347cf46f3286347fd35385b57c0f4) aus der Entwicklungsversion. Zeichenfläche, Dateiformat, Werkzeuge und Übersetzungen stammen zum größten Teil von dort. Ohne diese Arbeit gäbe es Inkaro nicht. Inkaro gehört nicht zu Linwood, Fehler in Inkaro also bitte hier melden und nicht dort.

Geschrieben ist die App in Dart mit [Flutter](https://flutter.dev). Der Quelltext teilt sich so auf:

- `app` ist die eigentliche App mit Oberfläche und Zeichenfläche.
- `api` beschreibt das Dateiformat der Notizbücher.
- `packages/notiz_sync` gleicht Dateien mit Google Drive, Servern und Ordnern ab und ist von der App unabhängig.
- `tools` enthält Hilfsprogramme, auch das für die Zahlen weiter unten.

## Wie der Code entstanden ist

Die Änderungen gegenüber Butterfly sind per Vibe-Coding entstanden: Die Wünsche und Entscheidungen kommen von einem Menschen, programmiert hat sie Claude Code, ein KI-Werkzeug von Anthropic. Zu den neuen Teilen gehören automatische Tests, die bei jeder Änderung laufen. Eine Prüfung durch erfahrene Entwickler ersetzt das nicht. Wer Fehler findet, darf gern ein Issue öffnen.

## Zahlen

Diese Tabelle erneuert sich nach jeder Änderung von selbst.

<!-- statistik:anfang -->
Stand: 23.12.2026, gezählt ohne Leerzeilen und ohne erzeugten Code.

| | |
|---|---:|
| Zeilen Quelltext | 149.416 |
| Dateien | 642 |
| Automatische Tests | 993 |
| Seit der Abspaltung hinzugefügt | 46.612 Zeilen |
| Seit der Abspaltung entfernt | 3.233 Zeilen |
| Neue Dateien | 147 |

| Bereich | Zeilen | Anteil |
|---|---:|---:|
| Oberfläche und Zeichnen | 101.692 | 68 % |
| Tests | 35.901 | 24 % |
| Dateiformat | 5.703 | 4 % |
| Anbindung an Windows und Android, Werkzeuge | 3.569 | 2 % |
| Abgleich | 2.551 | 2 % |

Sprachen: Dart 98,7 %; C++ 0,7 %; Python 0,6 %; Inno Setup 0,1 %.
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

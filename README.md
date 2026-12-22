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
4. Zum Scannen dient das Symbol mit dem Rahmen neben dem Titel. Die App sucht den Blattrand, zieht das Blatt gerade und gleicht Schatten aus.

   ![Ein Foto vor und nach dem Scannen](docs/bilder/scannen.png)

5. Ein Notizbuch läuft von oben nach unten durch. Hinter dem letzten Blatt wartet ein leeres: antippen, weiterschreiben.
6. Sobald ein Stift benutzt wird, schreibt nur noch er. Der Finger scrollt, die aufliegende Hand zählt nicht. Zweimal auf den Radierer tippen wechselt zwischen ganzem Strich und einzelner Stelle.
7. Mit dem Lasso wählt man aus. Ein Tipp auf die Auswahl zeigt Kopieren, Duplizieren, Löschen und mehr.
8. Unten links auf der Startseite verbindet man Google Drive und den Obsidian-Vault.

Ohne Anmeldung bleiben alle Notizen auf dem Gerät.

## Was neu ist gegenüber Butterfly

- Startseite mit Ordnern in Ordnern, Favoriten und Papierkorb
- A3-Papier mit Rand als Standard, viele weitere Papiere, Titelblätter, dunkles Aussehen
- Kritzeln zum Löschen, Marker unter der Schrift statt darüber
- Laufender Abgleich mit Google Drive, der bei Konflikten beide Fassungen behält
- Notizbücher und Aufgaben in Obsidian, Aufgaben aus Google Tasks
- Scanner mit Weißabgleich, Bilder zuschneiden und entzerren
- Ausschnitte aus Bildern und PDFs kopieren, aus PDFs auch den Text
- PDFs auf dunklem Grund lesen, wobei Farben ihren Ton behalten
- Whiteboards, die sich aus dem Notizbuch heraus öffnen lassen
- Getippter Text steht genau auf den Linien des Papiers
- Hauptfarbe frei wählbar, auf Wunsch mit Glas-Look, dazu ein paar Animationen
- Titelblätter mit Motiven für verschiedene Fächer
- Durchgehendes Scrollen über alle Blätter eines Notizbuchs
- Kurze Werkzeugleiste mit wenigen festen Farben und Strichstärken

## Worauf es aufbaut

Inkaro ist eine Abspaltung von [Butterfly](https://github.com/LinwoodDev/Butterfly), einer freien Notiz-App von Linwood und vielen Mitwirkenden. Ausgangspunkt war der Commit [c69e2da](https://github.com/LinwoodDev/Butterfly/commit/c69e2dac621347cf46f3286347fd35385b57c0f4) aus der Entwicklungsversion. Zeichenfläche, Dateiformat, Werkzeuge und Übersetzungen stammen zum größten Teil von dort. Ohne diese Arbeit gäbe es Inkaro nicht. Inkaro gehört nicht zu Linwood, Fehler in Inkaro also bitte hier melden und nicht dort.

Geschrieben ist die App in Dart mit [Flutter](https://flutter.dev). Der Quelltext teilt sich so auf:

- `app` ist die eigentliche App mit Oberfläche und Zeichenfläche.
- `api` beschreibt das Dateiformat der Notizbücher.
- `packages/notiz_sync` gleicht Dateien mit Google Drive ab und ist von der App unabhängig.
- `tools` enthält Hilfsprogramme, auch das für die Zahlen weiter unten.

## Wie der Code entstanden ist

Die Änderungen gegenüber Butterfly sind per Vibe-Coding entstanden: Die Wünsche und Entscheidungen kommen von einem Menschen, programmiert hat sie Claude Code, ein KI-Werkzeug von Anthropic. Zu den neuen Teilen gehören automatische Tests, die bei jeder Änderung laufen. Eine Prüfung durch erfahrene Entwickler ersetzt das nicht. Wer Fehler findet, darf gern ein Issue öffnen.

## Zahlen

Diese Tabelle erneuert sich nach jeder Änderung von selbst.

<!-- statistik:anfang -->
Stand: 22.12.2026, gezählt ohne Leerzeilen und ohne erzeugten Code.

| | |
|---|---:|
| Zeilen Quelltext | 123.683 |
| Dateien | 551 |
| Automatische Tests | 794 |
| Seit der Abspaltung hinzugefügt | 17.320 Zeilen |
| Seit der Abspaltung entfernt | 1.658 Zeilen |
| Neue Dateien | 55 |

| Bereich | Zeilen | Anteil |
|---|---:|---:|
| Oberfläche und Zeichnen | 83.114 | 67 % |
| Tests | 30.584 | 25 % |
| Dateiformat | 5.357 | 4 % |
| Anbindung an Windows und Android, Werkzeuge | 2.545 | 2 % |
| Abgleich mit Google Drive | 2.083 | 2 % |

Sprachen: Dart 99,2 %; C++ 0,6 %; Inno Setup 0,1 %; Python 0,1 %.
<!-- statistik:ende -->

## Selbst bauen

Nötig sind [Flutter](https://docs.flutter.dev/get-started/install) in der Version aus `app/pubspec.yaml` und Rust.

```bash
cd app
flutter pub get
flutter run
```

Für die Anmeldung bei Google braucht ein eigener Bau eine eigene Client-ID vom Typ „Desktop-App“. Sie wird mit `--dart-define=GOOGLE_CLIENT_ID=…` und `--dart-define=GOOGLE_CLIENT_SECRET=…` übergeben. Alles andere läuft ohne.

## Datenschutz

Inkaro hat keinen eigenen Server, keine Werbung und keine Statistik. Ins Internet geht die App nur für das, was man selbst einschaltet, etwa den Abgleich mit dem eigenen Google Drive. Alle Einzelheiten stehen unter [DATENSCHUTZ.md](DATENSCHUTZ.md).

## Lizenz und Rechtliches

Der Quelltext steht wie der von Butterfly unter der [GNU AGPL 3.0](LICENSE). Man darf ihn benutzen, ändern und weitergeben, solange Änderungen unter derselben Lizenz offenliegen. Das Dateiformat im Ordner `api` steht unter [Apache 2.0](api/LICENSE), die Bilder und Logos von Butterfly unter [CC BY-SA 4.0](BRANDING_LICENSE).

Inkaro kommt ohne Gewähr. Hinweise zu Herkunft, Marken und Haftung stehen in [RECHTLICHES.md](RECHTLICHES.md), Sicherheitslücken meldet man nach [SECURITY.md](SECURITY.md).

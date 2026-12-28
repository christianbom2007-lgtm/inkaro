# Anleitung für Entwickler

Diese Seite hilft beim Zurechtfinden und zeigt, wie aus Inkaro eine eigene Fassung wird. Wie man das Programm baut, steht in der [README](../README.md#selbst-bauen).

## In fünf Minuten zur eigenen Fassung

Name, Kennung, Aussehen, Logo und Umfang stehen in [`fassung.json`](../fassung.json):

```json
{
  "name": "Physikheft",
  "kennung": "de.beispiel.physikheft",
  "kurz": "physikheft",
  "repository": "dein-name/physikheft",
  "design": "welt:forest",
  "logo": "mein-logo.png",
  "ohne": ["code", "mindmap", "calendar"]
}
```

Danach einmal im obersten Ordner:

```bash
python3 tools/eigene_fassung.py --probe
```

```bash
python3 tools/eigene_fassung.py
```

Der erste Aufruf zeigt nur, welche Dateien betroffen sind, der zweite ändert sie. Das Skript lässt sich wiederholen, auch mit anderen Werten. Weil sich die Kennung unterscheidet, lassen sich beide Apps nebeneinander installieren.

| Feld | Bedeutung |
|---|---|
| `name` | So heißt die App in allen Fenstern, dazu die Ordner für Notizen und in Google Drive |
| `kennung` | Kennung für Android |
| `kurz` | Name der Programmdatei unter Windows und der Links in die App |
| `repository` | Dort sucht die App nach Updates und führt „Fehler melden“ hin |
| `design` | Leer für Blau, eine Farbe wie `#2E8B57` oder eine Farbwelt wie `welt:forest` |
| `logo` | Quadratisches PNG ab 512 Pixeln, leer für den Kristall |
| `ohne` | Bereiche, die es nicht geben soll |

Abschalten lassen sich `calculator`, `cards`, `ai`, `talk`, `graph`, `code`, `mindmap`, `diagram`, `drawing`, `tasks`, `calendar` und `map`. Sie verschwinden aus Menüs und Einstellungen. Was damit schon gemacht wurde, bleibt in den Notizbüchern sichtbar.

Die Lizenz verlangt, dass du den Quelltext deiner Fassung offenlegst, wenn du sie weitergibst, und dass die Hinweise auf Inkaro und Butterfly stehen bleiben.

## Ein Design in die Galerie legen

Die Galerie im Baukasten zeigt jede Datei aus [`app/designs`](../app/designs). So kommt eine neue hinein:

1. In der App unter „Baukasten“ alles einstellen und den Stand als Design speichern.
2. Im Menü des Designs „Als Datei speichern“ wählen.
3. Die Datei nach `app/designs` legen. Der Dateiname besteht aus Kleinbuchstaben und Bindestrichen.

Mehr ist nicht nötig. Ein Design enthält nur Werte aus festen Listen, also keine Bilder, Adressen oder Programme. Beim Lesen wird jeder Wert geprüft. Ein Test sieht nach, ob sich alle Dateien der Galerie öffnen lassen.

## Was liegt wo

| Ordner | Inhalt |
|---|---|
| `app/lib/models` | Papiere, Titelblätter, Baukasten, Karteikarten, Termine |
| `app/lib/handlers` | Was ein Werkzeug mit Stift, Finger und Maus macht |
| `app/lib/renderers` | Wie Striche, Texte und Formen gezeichnet werden |
| `app/lib/services` | Alles ohne Oberfläche: Import, Export, Abgleich, Kalender, Rechner |
| `app/lib/views` | Startseite und Notizbuch |
| `app/lib/dialogs` | Fenster |
| `app/lib/widgets` | Bausteine der Oberfläche, darunter Bewegungen und Knöpfe |
| `api` | Dateiformat der Notizbücher |
| `packages/notiz_sync` | Abgleich mit Google Drive, WebDAV und Ordnern |

## Etwas hinzufügen

**Ein Titelblatt.** In `app/lib/models/cover_motifs.dart` eine kurze Funktion schreiben, die auf eine Fläche zeichnet, und ihren Namen in `CoverDesign` in `cover.dart` eintragen. Die Farben kommen aus der gewählten Palette.

**Ein Dateiformat zum Importieren.** Eine Datei in `app/lib/services/convert` anlegen, die den Inhalt in das Zwischenmodell aus `model.dart` übersetzt. Um Umbruch und Seiten kümmert sich `typeset.dart`. Vorher prüft `file_check.dart` Größe und Aufbau, denn Dateien von anderen können absichtlich kaputt sein.

**Ein Speicherort für den Abgleich.** `RemoteStore` in `packages/notiz_sync/lib/src/remote.dart` umsetzen. Regeln für Konflikte, Papierkorb und unterbrochene Übertragungen stehen in `engine.dart` und gelten dann von selbst.

**Ein Effekt.** In `app/lib/services/page_effects.dart` eintragen und vor dem Zeichnen mit `isOn` fragen. Der Schalter in den Einstellungen entsteht daraus.

**Ein Bereich, der sich abschalten lässt.** In `AppPart` in `app/lib/models/edition.dart` eintragen und überall dort, wo man hineinkommt, `isOn` fragen.

## Bausteine der Oberfläche

Damit sich alles gleich anfühlt, gibt es für das meiste schon einen Baustein:

- `openDialog` aus `widgets/feel.dart` öffnet jedes Fenster.
- `motion(context, 200)` aus `widgets/motion.dart` liefert die Dauer einer Bewegung. Sie folgt dem Tempo aus dem Baukasten und ist null, wenn jemand Bewegungen abgeschaltet hat.
- `SaysWhy` erklärt, warum ein Knopf grau ist.
- `HoldToConfirm` schützt, was sich nicht zurücknehmen lässt.
- `ProgressButton` zeigt Arbeit, Erfolg und Fehler auf dem Knopf selbst.
- `MenuGround` aus `widgets/look.dart` ist die Fläche aller Menüs, mit und ohne Glas.

Farben kommen immer aus `ColorScheme.of(context)`. Nur so passen sie zu jeder Farbwelt, hell wie dunkel.

## Tests

```bash
cd app
flutter analyze
flutter test
```

Bei jeder Änderung laufen sie auch auf GitHub, danach entstehen die Dateien für Windows und Android. Der Ablauf „Gerätetest“ installiert die fertige App auf einem echten Windows und auf Android-Emulatoren und bedient sie dort. Er liegt in `tools/geraetetest`.

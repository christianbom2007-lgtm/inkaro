# Datenschutz

Stand: 28. Dezember 2026. Diese Seite beschreibt die Inkaro-App für Android und Windows, wie sie auf der [Download-Seite](https://github.com/christianbom2007-lgtm/inkaro/releases/tag/aktuell) liegt.

**Kurz gesagt:** Inkaro hat keinen eigenen Server. Das Projekt bekommt weder deine Notizen noch Angaben über dich oder deine Nutzung. Es gibt kein Konto bei Inkaro, keine Werbung, keine Statistik und keine automatischen Fehlerberichte.

## Was auf deinem Gerät bleibt

- Notizbücher, Bilder, Scans und Einstellungen liegen im Speicher der App oder in dem Ordner, den du ausgewählt hast.
- Für die Suche über alle Notizbücher merkt sich die App auf dem Gerät, welcher Text auf welcher Seite steht. Dieses Verzeichnis wird nicht abgeglichen. Notizbücher mit Passwort kommen nicht hinein, und gelöschte verschwinden daraus bei der nächsten Suche.
- Das Fehlerprotokoll entsteht nur auf dem Gerät. Es kann Dateinamen enthalten. Weitergegeben wird es erst, wenn du es selbst kopierst oder teilst. Der Problembericht unter „Fehler melden“ nimmt Inhalte, Namen von Notizen, Konten und Adressen heraus und verlässt das Gerät ebenfalls erst, wenn du ihn weitergibst. Lies ihn vorher durch, denn die Filter arbeiten automatisch.
- Die Kamera läuft nur, solange der Scanner offen ist. Ton nimmt die App nicht auf.
- Der QR-Code auf einem Ausdruck enthält den Namen des Notizbuchs und der Seite. Wer das Blatt scannt, kann beides lesen, den Inhalt des Notizbuchs aber nicht. Ohne das Häkchen beim Export gibt es keinen Code.
- Den Ort für das Wetter wählst du selbst, eine Stadt oder einen Stadtteil. Nach dem Standort des Geräts fragt die App nicht. Ort und letzte Vorhersage liegen auf dem Gerät.
- Eigene Termine liegen als Datei bei deinen Notizen und werden mit ihnen abgeglichen. Links zu anderen Kalendern liegen im geschützten Speicher des Betriebssystems.
- Aufgaben ohne Konto und die Widgets liegen nur auf dem Gerät. Was in einem Widget steht, ist dort sichtbar, wo du es hinlegst, also auf dem Startbildschirm oder dem Sperrbildschirm.
- Für die Titelblätter liest die Startseite den Lagesensor des Tablets. Die Werte werden nicht gespeichert, und der Effekt lässt sich abschalten.
- Damit oft benutzte Notizbücher auf Wunsch Gebrauchsspuren zeigen, zählt die App auf dem Gerät mit, wie oft du jedes öffnest. Die Zahl verlässt das Gerät nicht.
- Zugänge zu Google und zu eigenen Servern liegen im geschützten Speicher des Betriebssystems.
- Ist die Sicherung von Android eingeschaltet, kann Android App-Daten in deinem Google-Konto sichern. Das steuerst du in den Einstellungen des Geräts.

## Wann die App ins Internet geht

Nur in diesen Fällen, und immer erst, nachdem du es eingeschaltet oder angetippt hast:

| Anlass | Empfänger | Was übertragen wird |
|---|---|---|
| Google Drive verbinden | Google | Anmeldung, danach deine Notizbücher und ihre Dateinamen, auf Wunsch zusätzlich als PDF |
| Notizbuch „Als Link teilen“ | Google, danach jeder, der den Link hat | das ganze Notizbuch als PDF mit seinem Namen, in deinem Google Drive für alle mit dem Link freigegeben |
| Nextcloud oder WebDAV-Server verbinden | der Server, den du einträgst | Anmeldung, danach deine Notizbücher und ihre Dateinamen |
| Google Tasks verbinden | Google | Anmeldung, danach deine Aufgaben |
| Google Kalender verbinden | Google | Anmeldung, danach Anfragen nach den Terminen des Zeitraums, den du ansiehst |
| „Auch in Google Kalender zeigen“ einschalten | Google | Anmeldung, danach deine in Inkaro angelegten Termine mit Ort und Bemerkung |
| Anderen Kalender als Link hinzufügen | der Server hinter dem Link | eine Anfrage nach dem Kalender, deine Termine nicht |
| Ort für das Wetter suchen | Open-Meteo | was du in das Suchfeld tippst |
| Tagesseite mit eingestelltem Wetter ansehen | Open-Meteo, das die Vorhersagen mehrerer Wetterdienste bündelt | ungefähre Lage des gewählten Ortes, auf zwei Nachkommastellen gerundet |
| Eigenen Server als Ort für Sicherungen eintragen | der Server, den du einträgst | Zugangsdaten und Notizen |
| Gemeinsam an einem Dokument arbeiten (nur vorhanden, wenn als Versuchsfunktion eingeschaltet) | die verbundenen Geräte und der Server, den du wählst | das geöffnete Dokument und deine Änderungen |
| Nach Updates suchen | GitHub | eine Anfrage nach der neuesten Fassung |
| Links antippen | die jeweilige Seite | öffnet sich im Browser |

Bei jeder Verbindung erfährt die Gegenseite technisch bedingt deine IP-Adresse. Für die Verarbeitung dort gelten die Regeln von [Open-Meteo](https://open-meteo.com/en/terms), [Google](https://policies.google.com/privacy), [GitHub](https://docs.github.com/site-policy/privacy-policies/github-general-privacy-statement) oder deinem Serverbetreiber. Google und GitHub können Daten auch außerhalb der EU verarbeiten.

Wählst du für den Abgleich einen Ordner, kopiert Inkaro deine Notizbücher dorthin. Ist das der Ordner von OneDrive, Dropbox oder einem anderen Dienst, lädt dessen Programm sie zu diesem Dienst hoch.

Schreibst du Notizen in einen Obsidian-Ordner, liegen dort gewöhnliche Dateien. Gleicht Obsidian oder ein anderes Programm diesen Ordner ab, geschieht das außerhalb von Inkaro.

## Google-Daten im Einzelnen

- **Drive:** Inkaro bittet nur um das Recht `drive.file`. Damit sieht die App ausschließlich Dateien, die sie selbst angelegt hat oder die du mit ihr öffnest, nicht den Rest deines Drive.
- **Änderungen:** Bei großen Notizbüchern liegen neue Striche zuerst in einem zweiten Ordner in deinem Drive, „Inkaro Änderungen“. Etwa zehn Minuten nach dem Schließen kommen sie in das Notizbuch selbst. Willst du alles löschen, gehört dieser Ordner dazu.
- **Geteilte Notizbücher:** Erst wenn du „Link erstellen“ antippst, legt Inkaro ein PDF in den Ordner „Inkaro geteilt“ und gibt nur diese eine Datei frei. Jeder mit dem Link kann sie ansehen, herunterladen und den Link weitergeben. Google zeigt den Besuchern dabei möglicherweise deinen Namen oder deine E-Mail-Adresse als Eigentümer. „Teilen beenden“ löscht das PDF endgültig aus deinem Drive. Bereits heruntergeladene Kopien lassen sich nicht zurückholen.
- **Tasks:** Das Recht `tasks` erlaubt, Aufgaben zu lesen und zu ändern. Es wird gebraucht, um sie anzuzeigen, anzulegen, zu ändern und abzuhaken.
- **Kalender:** Das Recht `calendar.readonly` erlaubt, Kalender und Termine zu lesen, aber nicht, sie zu ändern. Termine bleiben im Arbeitsspeicher. Unter Android liegen die nächsten Termine zusätzlich im Speicher der App, damit das Widget sie zeigen kann.
- **Kalender „Inkaro“:** Nur wenn du ihn einschaltest, bittet die App um das Recht `calendar.app.created`. Damit legt sie einen eigenen Kalender an und schreibt ausschließlich in diesen. Schaltest du ihn aus, bleibt er bei Google stehen, bis du ihn dort löschst.
- **E-Mail-Adresse:** Sie wird auf dem Gerät gespeichert, damit die App anzeigen kann, welches Konto verbunden ist.

Die Daten wandern direkt zwischen deinem Gerät und Google. Sie werden für nichts anderes verwendet, nicht verkauft, nicht für Werbung oder das Training von KI benutzt und von niemandem aus dem Projekt gelesen. Die Nutzung von Daten aus Google-Schnittstellen hält sich an die [Google API Services User Data Policy](https://developers.google.com/terms/api-services-user-data-policy) einschließlich der Anforderungen zur eingeschränkten Nutzung (Limited Use).

## Löschen und abmelden

- **Abmelden** entfernt den Zugang von diesem Gerät. Die Freigabe selbst gilt für alle deine Geräte und bleibt deshalb bei Google bestehen. Ganz entfernen lässt sie sich unter [myaccount.google.com/connections](https://myaccount.google.com/connections). Geteilte Links bleiben nach dem Abmelden offen. Beende sie vorher oder lösche die Dateien in Drive endgültig.
- **Notizen** landen zuerst im Papierkorb der App und verschwinden beim Leeren. Dateien in Google Drive, auf deinem Server oder im gewählten Ordner bleiben nach dem Abmelden dort, bis du den Ordner „Inkaro“ löschst. Auf Servern und in Ordnern liegen Gelöschtes und ältere Fassungen in versteckten Unterordnern, deren Name mit „.inkaro“ beginnt.
- **Alles auf dem Gerät** entfernst du unter Android mit „Daten löschen“ oder durch Deinstallieren. Unter Windows können ausgewählte Ordner und Einstellungen nach dem Deinstallieren übrig bleiben. Sie lassen sich von Hand löschen.

Da das Projekt keine Daten von dir hat, kann es auch keine herausgeben oder löschen.

## GitHub

Quelltext und Downloads liegen bei GitHub. Dort verarbeitet GitHub Daten nach eigenen Regeln. Was du in einem Issue schreibst, ist öffentlich. Bitte keine privaten Notizen oder Protokolle mit persönlichen Dateinamen anhängen.

## Fragen und Änderungen

Fragen bitte als [Issue](https://github.com/christianbom2007-lgtm/inkaro/issues) stellen, ohne persönliche Daten. Ändert sich etwas daran, was die App überträgt, wird diese Seite angepasst. Alle früheren Fassungen stehen im Verlauf der Datei.

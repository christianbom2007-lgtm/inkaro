# Sicherheitslücken melden

Bitte keine Einzelheiten in ein öffentliches Issue schreiben. Gibt es auf der Seite „Security“ dieses Repositorys den Knopf „Report a vulnerability“, ist das der richtige Weg. Sonst genügt ein kurzes [Issue](https://github.com/christianbom2007-lgtm/inkaro/issues) mit der Bitte um einen vertraulichen Kontakt.

Betreut wird nur der neueste Bau auf der [Download-Seite](https://github.com/christianbom2007-lgtm/inkaro/releases/tag/aktuell). Inkaro ist ein Freizeitprojekt, eine feste Antwortzeit gibt es nicht. Betrifft die Lücke auch [Butterfly](https://github.com/LinwoodDev/Butterfly), bitte dort ebenfalls melden.

## Fremde Dateien

Jede importierte Datei wird vor dem Öffnen geprüft. Es zählt ihr Inhalt, nicht ihre Endung. Programme, beschädigte Dateien, Archive mit Pfaden nach außen und Dateien, die beim Entpacken den Speicher füllen würden, werden abgelehnt. Word-, PowerPoint- und Excel-Dateien werden nur gelesen und auf dem Gerät in ein PDF gesetzt: Makros laufen nie, und Verweise auf andere Dateien oder Adressen werden nicht geladen. Quelltext wird angezeigt und nicht ausgeführt.

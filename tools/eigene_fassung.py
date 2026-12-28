"""Macht aus dieser App eine eigene Fassung mit eigenem Namen, Aussehen und Umfang.

Alles steht in fassung.json im obersten Ordner:

  name         So heißt die App überall, auch die Ordner für Notizen.
  kennung      Die Kennung für Android, etwa "de.schule.heft". Mit einer eigenen
               lassen sich beide Apps nebeneinander installieren.
  kurz         Kurzer Name aus Kleinbuchstaben für Programmdatei und Links.
  repository   Dein Repository bei GitHub, dort sucht die App nach Updates.
  design       Aussehen beim ersten Start: leer für Blau, eine Farbe wie
               "#2E8B57" oder eine Farbwelt wie "welt:forest".
  logo         Ein quadratisches PNG ab 512 Pixeln, leer für den Kristall.
  ohne         Bereiche, die es nicht geben soll. Welche es gibt, steht in
               app/lib/models/edition.dart.

Aufruf im obersten Ordner:  python3 tools/eigene_fassung.py
Mit --probe zeigt es nur, was sich ändern würde. Für ein Logo braucht es Pillow
(pip install pillow). Das Skript lässt sich beliebig oft wiederholen.
"""

import json
import pathlib
import re
import subprocess
import sys

WURZEL = pathlib.Path(__file__).resolve().parent.parent
APP = WURZEL / "app"
FASSUNG = APP / "lib/models/edition.dart"
RES = APP / "android/app/src/main/res"

# Diese Dateien nennen das Original mit Absicht oder gehören dir ganz.
BLEIBT = (
    "README.md", "ANFORDERUNGEN.md", "RECHTLICHES.md", "DATENSCHUTZ.md",
    "SECURITY.md", "CHANGELOG.md", "LICENSE", "docs/", "fassung.json",
    "tools/eigene_fassung.py", "api/", "packages/material_leap/", "packages/settings_leap/",
    "app/designs/",
    "app/lib/models/origin.dart",
)
TEXT = {
    ".dart", ".java", ".xml", ".kts", ".gradle", ".iss", ".rc", ".cpp", ".h",
    ".txt", ".yaml", ".yml", ".py", ".sh", ".ps1", ".arb", ".json", ".toml",
}
# Designs lassen sich so zwischen allen Fassungen tauschen.
FEST = "inkaro-design"


def ende(text):
    sys.exit(f"Nichts geändert: {text}")


def lesen():
    try:
        wunsch = json.loads((WURZEL / "fassung.json").read_text("utf-8"))
    except (OSError, ValueError) as fehler:
        ende(f"fassung.json lässt sich nicht lesen ({fehler}).")
    muster = {
        "name": (r"[A-Za-zÄÖÜäöüß][A-Za-zÄÖÜäöüß0-9 -]{1,28}[A-Za-zÄÖÜäöüß0-9]", "3 bis 30 Buchstaben, Ziffern, Leerzeichen"),
        "kennung": (r"[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+", "wie de.schule.heft"),
        "kurz": (r"[a-z][a-z0-9]{2,19}", "3 bis 20 Kleinbuchstaben oder Ziffern"),
        "repository": (r"[A-Za-z0-9-]+/[A-Za-z0-9._-]+", "wie name/repository"),
        "design": (r"|#[0-9A-Fa-f]{6}|welt:[a-z]+", "leer, #RRGGBB oder welt:name"),
    }
    for feld, (regel, hinweis) in muster.items():
        wert = wunsch.get(feld, "")
        if not isinstance(wert, str) or not re.fullmatch(regel, wert):
            ende(f"„{feld}“ passt nicht, erwartet wird: {hinweis}.")
    bereiche = re.findall(
        r"^  (\w+)\(", FASSUNG.read_text("utf-8").split("enum AppPart {")[1], re.M
    )
    ohne = wunsch.get("ohne", [])
    if not isinstance(ohne, list) or not set(ohne) <= set(bereiche):
        ende(f"„ohne“ kennt nur: {', '.join(bereiche)}.")
    return wunsch


def jetzt():
    """So heißt die App gerade."""
    kennung = re.search(
        r'applicationId = "(.+?)"', (APP / "android/app/build.gradle.kts").read_text()
    )[1]
    return {
        "name": re.search(r"name = '(.+?)'", FASSUNG.read_text("utf-8"))[1],
        "kennung": kennung,
        "kurz": re.search(
            r'BINARY_NAME "(.+?)"', (APP / "windows/CMakeLists.txt").read_text()
        )[1],
        "repository": re.search(
            r"projectUrl =\s*'https://github.com/(.+?)'",
            (APP / "lib/api/open.dart").read_text("utf-8"),
        )[1],
    }


def ersetzer(alt, neu):
    """Alles in einem Durchgang, damit nichts zweimal ersetzt wird."""
    paare = {
        alt["repository"]: neu["repository"],
        alt["kennung"]: neu["kennung"],
        alt["name"]: neu["name"],
        alt["kurz"]: neu["kurz"],
        alt["kurz"].upper(): neu["kurz"].upper(),
        FEST: FEST,
    }
    muster = re.compile(
        r"(?<![A-Za-z0-9_])("
        + "|".join(map(re.escape, sorted(paare, key=len, reverse=True)))
        + r")(?![A-Za-z0-9])"
    )
    return lambda text: muster.sub(lambda m: paare[m[1]], text)


def namen(neu, alt, probe):
    ersetzen = ersetzer(alt, neu)
    dateien = subprocess.run(
        ["git", "ls-files", "-z"], cwd=WURZEL, capture_output=True, check=True
    ).stdout.decode().split("\0")
    zahl = 0
    for datei in filter(None, dateien):
        pfad = WURZEL / datei
        if datei.startswith(BLEIBT) or pfad.suffix not in TEXT or not pfad.is_file():
            continue
        roh = pfad.read_bytes()
        try:
            text = roh.decode("utf-8")
        except UnicodeDecodeError:
            continue
        fertig = ersetzen(text)
        if fertig != text:
            zahl += 1
            print("  " + datei)
            if not probe:
                pfad.write_bytes(fertig.encode("utf-8"))
    return zahl


def fassung(neu):
    text = FASSUNG.read_text("utf-8")
    ohne = "".join(f"AppPart.{e}, " for e in neu.get("ohne", [])).removesuffix(", ")
    for muster, wert in (
        (r"name = '.*?'", f"name = '{neu['name']}'"),
        (r"design = '.*?'", f"design = '{neu['design']}'"),
        (r"ownLogo = \w+", f"ownLogo = {'true' if neu.get('logo') else 'false'}"),
        (r"without = <AppPart>\{.*?\}", f"without = <AppPart>{{{ohne}}}"),
    ):
        text, treffer = re.subn(muster, lambda _: wert, text, count=1, flags=re.S)
        assert treffer, muster
    FASSUNG.write_text(text, "utf-8")


def logo(datei):
    try:
        from PIL import Image, ImageDraw
    except ImportError:
        ende("für ein eigenes Logo fehlt Pillow (pip install pillow).")
    bild = Image.open(WURZEL / datei).convert("RGBA")
    if bild.width != bild.height or bild.width < 512:
        ende("das Logo muss quadratisch und mindestens 512 Pixel breit sein.")
    return bild, Image, ImageDraw


def symbole(bild, Image, ImageDraw):
    def gross(pixel):
        return bild.resize((pixel, pixel), Image.LANCZOS)

    gross(512).save(APP / "images/logo.png")
    bild.save(
        APP / "windows/runner/resources/app_icon.ico",
        sizes=[(n, n) for n in (16, 32, 48, 64, 128, 256)],
    )
    # Die Farbe am Rand füllt, was Android um das Symbol herum zeigt.
    rand = gross(64).getpixel((32, 1))
    grund = "#%02X%02X%02X" % (rand[:3] if rand[3] > 200 else (255, 255, 255))
    farbe = RES / "values/ic_launcher_background.xml"
    farbe.write_text(re.sub(r"#[0-9A-Fa-f]{6,8}", grund, farbe.read_text()))
    for dichte, faktor in dict(mdpi=1, hdpi=1.5, xhdpi=2, xxhdpi=3, xxxhdpi=4).items():
        ordner = RES / f"mipmap-{dichte}"
        klein, breit = int(48 * faktor), int(108 * faktor)
        gross(klein).save(ordner / "ic_launcher.webp", lossless=True)
        kreis = Image.new("L", (klein * 4, klein * 4))
        ImageDraw.Draw(kreis).ellipse((0, 0, klein * 4 - 1, klein * 4 - 1), fill=255)
        rund = Image.new("RGBA", (klein, klein))
        rund.paste(gross(klein), mask=kreis.resize((klein, klein), Image.LANCZOS))
        rund.save(ordner / "ic_launcher_round.webp", lossless=True)
        vorn = Image.new("RGBA", (breit, breit))
        innen = int(72 * faktor)
        vorn.paste(gross(innen), ((breit - innen) // 2,) * 2)
        vorn.save(ordner / "ic_launcher_foreground.webp", lossless=True)
        for ordner in (RES / f"drawable-{dichte}", RES / f"drawable-night-{dichte}"):
            gross(int(128 * faktor)).save(ordner / "splash.png")
    # Die einfarbige Form ist noch die des Kristalls.
    for datei in ("ic_launcher.xml", "ic_launcher_round.xml"):
        pfad = RES / "mipmap-anydpi-v26" / datei
        pfad.write_text(re.sub(r"\s*<monochrome[^>]*/>", "", pfad.read_text()))


def main():
    probe = "--probe" in sys.argv
    neu, alt = lesen(), jetzt()
    # Erst alles prüfen, dann schreiben.
    bild = logo(neu["logo"]) if neu.get("logo") else None
    zahl = namen(neu, alt, probe)
    print(f"{zahl} Dateien {'würden' if probe else 'wurden'} geändert.")
    if probe:
        return
    fassung(neu)
    if bild:
        symbole(*bild)
    print(
        "\nDas bleibt für dich:\n"
        "- README.md, DATENSCHUTZ.md und RECHTLICHES.md auf deine Fassung anpassen.\n"
        "  Der Hinweis auf Inkaro und Butterfly und die Lizenz müssen stehen bleiben.\n"
        "- Den Quelltext deiner Fassung veröffentlichen, wenn du sie weitergibst.\n"
        "- Für Google eine eigene Client-ID anlegen (siehe README.md).\n"
        "- In app: flutter pub get, dann flutter test und flutter run."
    )


if __name__ == "__main__":
    main()

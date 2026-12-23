"""Schreibt das App-Symbol für Android in allen Farben der App.

Die Farben entsprechen `accents` in app/lib/widgets/look.dart. Aufruf:
python3 tools/app_symbole.py
"""

import colorsys
import pathlib

FARBEN = {
    "tuerkis": 0x0E8C94,
    "gruen": 0x2E8B57,
    "orange": 0xD9661F,
    "rot": 0xCB3A3A,
    "pink": 0xC83D86,
    "violett": 0x7A4FD0,
    "graphit": 0x5B6270,
}
BLAU = 0x2F5FD0
FLAECHEN = [
    ("300,40 392,150 262,170", 0x5A86F0),
    ("300,40 262,170 150,176", 0x8FB0FF),
    ("392,150 410,300 300,330", 0x2550B8),
    ("392,150 300,330 262,170", 0x3F6FE4),
    ("150,176 262,170 196,322", 0x6A93F5),
    ("262,170 300,330 196,322", 0x2F5FD0),
    ("150,176 196,322 112,340", 0x4A78E6),
    ("112,340 196,322 236,476", 0x1F47A6),
    ("196,322 300,330 236,476", 0xFFFFFF),
    ("300,330 410,300 236,476", 0xC7D6FF),
]
RES = pathlib.Path(__file__).parent.parent / "app/android/app/src/main/res"


def hls(farbe):
    return colorsys.rgb_to_hls(*((farbe >> s & 255) / 255 for s in (16, 8, 0)))


def toenen(flaeche, ziel):
    h, l, s = hls(flaeche)
    if l > 0.99:
        return "#FFFFFF"
    (zh, zl, zs), (bh, bl, bs) = hls(ziel), hls(BLAU)
    r = colorsys.hls_to_rgb(
        (zh + h - bh) % 1,
        min(max(l + (zl - bl) * 0.5, 0.08), 0.95),
        min(max(s * zs / bs, 0), 1),
    )
    return "#" + "".join(f"{round(x * 255):02X}" for x in r)


def kristall(ziel):
    teile = []
    for punkte, farbe in FLAECHEN:
        a, b, c = punkte.split()
        ton = toenen(farbe, ziel)
        teile.append(
            f'<path android:pathData="M{a}L{b}L{c}Z" android:fillColor="{ton}" '
            f'android:strokeColor="{ton}" android:strokeWidth="2" '
            'android:strokeLineJoin="round"/>'
        )
    ton = toenen(BLAU, ziel)
    teile.append(
        f'<path android:pathData="M248,330L237,440" android:strokeColor="{ton}" '
        'android:strokeWidth="8" android:strokeLineCap="round"/>'
    )
    teile.append(
        '<path android:pathData="M235,352a13,13 0,1 0,26 0a13,13 0,1 0,-26 0" '
        f'android:fillColor="{ton}"/>'
    )
    return teile


def vektor(teile, groesse, rahmen, vorweg=""):
    """Der Kristall mittig in einem Feld, das [rahmen] Einheiten breit ist."""
    x, y = rahmen / 2 - 261, rahmen / 2 - 258
    innen = "\n        ".join(teile)
    return (
        '<vector xmlns:android="http://schemas.android.com/apk/res/android"\n'
        f'    android:width="{groesse}dp" android:height="{groesse}dp"\n'
        f'    android:viewportWidth="{rahmen}" android:viewportHeight="{rahmen}">\n'
        f"{vorweg}"
        f'    <group android:translateX="{x:g}" android:translateY="{y:g}">\n'
        f"        {innen}\n    </group>\n</vector>\n"
    )


def schreiben(pfad, text):
    ziel = RES / pfad
    ziel.parent.mkdir(parents=True, exist_ok=True)
    ziel.write_text(text, encoding="utf-8")


GRUND = (
    '    <path android:fillColor="#12172A" android:pathData="M112,0H400A112,112 '
    '0,0 1,512 112V400A112,112 0,0 1,400 512H112A112,112 0,0 1,0 400V112A112,112 '
    '0,0 1,112 0Z"/>\n'
)
for name, farbe in FARBEN.items():
    teile = kristall(farbe)
    schreiben(f"drawable/symbol_{name}_vorn.xml", vektor(teile, 108, 880))
    # Vor Android 8 gibt es keine geteilten Symbole.
    schreiben(f"drawable/symbol_{name}.xml", vektor(teile, 48, 512, GRUND))
    schreiben(
        f"drawable-anydpi-v26/symbol_{name}.xml",
        '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
        '    <background android:drawable="@color/ic_launcher_background"/>\n'
        f'    <foreground android:drawable="@drawable/symbol_{name}_vorn"/>\n'
        '    <monochrome android:drawable="@drawable/ic_launcher_monochrome"/>\n'
        "</adaptive-icon>\n",
    )

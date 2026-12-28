"""Schreibt aktuelle Zahlen zum Projekt in die README.

Zählt nur Dateien, die Git kennt. Erzeugter Code (*.g.dart, *.freezed.dart,
Übersetzungen) bleibt außen vor. Aufruf: python3 tools/statistik.py
"""

import re
import subprocess
from datetime import date
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
START, END = "<!-- statistik:anfang -->", "<!-- statistik:ende -->"
KINDS = {
    ".dart": "Dart",
    ".java": "Java",
    ".kt": "Kotlin",
    ".cpp": "C++",
    ".cc": "C++",
    ".h": "C++",
    ".rs": "Rust",
    ".py": "Python",
    ".iss": "Inno Setup",
}


def git(*args):
    return subprocess.run(
        ["git", "-C", str(ROOT), "-c", "core.quotePath=false", *args],
        check=True, capture_output=True, text=True,
    ).stdout


def counts(path):
    generated = path.endswith((".g.dart", ".freezed.dart"))
    if path.startswith(("packages/material_leap/", "packages/settings_leap/")):  # fast unverändert übernommen
        return False
    return Path(path).suffix in KINDS and not generated and "/generated/" not in path


def number(value):
    return f"{value:,}".replace(",", ".")


files = [e for e in git("ls-files").splitlines() if counts(e)]
lines, languages, areas, tests = 0, {}, {}, 0
for name in files:
    text = (ROOT / name).read_text(encoding="utf-8", errors="ignore")
    amount = sum(1 for line in text.splitlines() if line.strip())
    lines += amount
    language = KINDS[Path(name).suffix]
    languages[language] = languages.get(language, 0) + amount
    area = (
        "Tests" if "/test/" in name or "/integration_test/" in name
        else "Oberfläche und Zeichnen" if name.startswith("app/lib/")
        else "Dateiformat" if name.startswith("api/")
        else "Abgleich" if name.startswith("packages/notiz_sync/")
        else "Anbindung an Windows und Android, Werkzeuge"
    )
    areas[area] = areas.get(area, 0) + amount
    if name.endswith("_test.dart"):
        tests += len(re.findall(r"^\s*(?:test|testWidgets)\(", text, re.M))

base = git("log", "--format=%H", "--grep=^Ausgangspunkt: Butterfly", "-1").strip()
added = removed = new_files = 0
if base:
    known = set(git("ls-tree", "-r", "--name-only", base).splitlines())
    new_files = sum(1 for e in files if e not in known)
    # Zeile für Zeile, damit Leerzeilen auch hier nicht mitzählen.
    counted, header = False, False
    for row in git("diff", "-U0", "--no-renames", "--no-prefix", base, "--").split("\n"):
        if row.startswith("diff --git "):
            header = True
        elif header and row.startswith(("--- ", "+++ ")):
            if (name := row[4:].rstrip("\t")) != "/dev/null":
                counted = counts(name)
        elif row.startswith("@@"):
            header = False
        elif counted and not header and row[1:].strip():
            added += row.startswith("+")
            removed += row.startswith("-")

rows = [
    f"Stand: {date.today():%d.%m.%Y}, gezählt ohne Leerzeilen und ohne erzeugten Code.",
    "",
    "| | |",
    "|---|---:|",
    f"| Zeilen Quelltext | {number(lines)} |",
    f"| Dateien | {number(len(files))} |",
    f"| Automatische Tests | {number(tests)} |",
]
if base:
    rows += [
        f"| Seit der Abspaltung hinzugefügt | {number(added)} Zeilen |",
        f"| Seit der Abspaltung entfernt | {number(removed)} Zeilen |",
        f"| Anteil, der seitdem neu ist | {added * 100 / lines:.0f} % |",
        f"| Neue Dateien | {number(new_files)} |",
    ]
rows += ["", "| Bereich | Zeilen | Anteil |", "|---|---:|---:|"]
for name, amount in sorted(areas.items(), key=lambda e: -e[1]):
    rows.append(f"| {name} | {number(amount)} | {amount * 100 / lines:.0f} % |")
parts = [
    f"{name} {amount * 100 / lines:.1f} %".replace(".", ",")
    for name, amount in sorted(languages.items(), key=lambda e: -e[1])
]
rows += ["", "Sprachen: " + "; ".join(parts) + "."]

readme = ROOT / "README.md"
old = readme.read_text(encoding="utf-8")
before, rest = old.split(START)
after = rest.split(END)[1]
new = before + START + "\n" + "\n".join(rows) + "\n" + END + after
# Nur das Datum allein ist kein Grund für eine neue Fassung.
plain = lambda text: re.sub(r"Stand: [\d.]+", "", text)
if plain(new) != plain(old):
    readme.write_text(new, encoding="utf-8")
    print("README erneuert")
else:
    print("Keine Änderung")

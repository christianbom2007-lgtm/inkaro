"""Ergebnisse und Bilder im Protokoll des Laufs."""
import base64
import io
import sys

results = []


def check(name, good, detail=''):
    results.append((name, good))
    print(f"{'GUT   ' if good else 'FEHLER'} {name} {detail}".rstrip(), flush=True)
    return good


def picture(name, image, width=900):
    image = image.convert('RGB')
    image.thumbnail((width, width))
    out = io.BytesIO()
    image.save(out, 'JPEG', quality=60)
    data = base64.b64encode(out.getvalue()).decode()
    for i in range(0, len(data), 8000):
        print(f'BILD|{name}|{data[i:i + 8000]}')
    sys.stdout.flush()


def finish():
    bad = [name for name, good in results if not good]
    print(f'== {len(results) - len(bad)} gut, {len(bad)} Fehler')
    for name in bad:
        print(f'::error::{name}')
    sys.exit(1 if bad else 0)

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:butterfly/services/note_merge.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter_test/flutter_test.dart';

PadElement _stroke(String id, [double x = 0]) =>
    PenElement(id: id, points: [PathPoint(x, 0, 1), PathPoint(x + 5, 5, 1)]);

DocumentPage _page(List<PadElement> content, {Map<String, dynamic>? extra}) =>
    DocumentPage(
      layers: [DocumentLayer(id: 'ebene', content: content)],
      extra: extra ?? const {},
    );

/// A notebook with a page of its own for every entry.
NoteData _note(Map<String, List<String>> pages) {
  var note = NoteData(Archive()).setMetadata(
    FileMetadata(
      type: NoteFileType.document,
      fileVersion: kFileVersion,
      name: 'Heft',
      createdAt: DateTime.utc(2026),
    ),
  );
  for (final MapEntry(:key, :value) in pages.entries) {
    note = note.addPage(_page([for (final id in value) _stroke(id)]), key).$1;
  }
  return note;
}

NoteData _set(NoteData note, String page, List<PadElement> content) =>
    note.setPage(_page(content), page).$1;

Future<NoteData?> _merge(NoteData base, NoteData ours, NoteData theirs) async {
  final data = await mergeNotes(
    'Uni/Heft.bfly',
    base.exportAsBytes(),
    ours.exportAsBytes(),
    theirs.exportAsBytes(),
  );
  return data == null ? null : NoteData.fromData(data);
}

Map<String, List<String?>> _strokes(NoteData note) => {
  for (final (name, id) in note.getPagesWithNames())
    name: [for (final element in note.getPage(id)!.content) element.id],
};

void main() {
  final base = _note({
    'a': ['a1', 'a2'],
    'b': ['b1'],
    'c': ['c1'],
  });
  List<PadElement> strokes(List<String> ids) => [
    for (final id in ids) _stroke(id),
  ];

  test('verschiedene Seiten: von jedem Gerät die eigene', () async {
    final merged = await _merge(
      base,
      _set(base, 'a', strokes(['a1', 'a2', 'a3'])),
      _set(base, 'c', strokes(['c1', 'c2'])),
    );
    expect(_strokes(merged!), {
      'a': ['a1', 'a2', 'a3'],
      'b': ['b1'],
      'c': ['c1', 'c2'],
    });
  });

  test('dieselbe Seite: Striche beider, Radiertes bleibt weg', () async {
    final merged = await _merge(
      base,
      _set(base, 'a', strokes(['a2', 'links'])),
      _set(base, 'a', strokes(['a1', 'a2', 'rechts'])),
    );
    expect(_strokes(merged!)['a'], ['a2', 'links', 'rechts']);
  });

  test('hier radiert, dort verschoben: das Verschobene bleibt', () async {
    final merged = await _merge(
      base,
      _set(base, 'a', strokes(['a2'])),
      _set(base, 'a', [_stroke('a1', 50), _stroke('a2')]),
    );
    expect(_strokes(merged!)['a'], ['a2', 'a1']);
    expect(
      (merged.getPage('a')!.content.last as PenElement).points.first.x,
      50,
    );
  });

  test('derselbe Strich zweimal anders: beide Seiten bleiben', () async {
    final ours = _set(base, 'a', [_stroke('a1', 10), _stroke('a2')]);
    final theirs = _set(base, 'a', [_stroke('a1', 90), _stroke('a2')]);
    final merged = await _merge(base, ours, theirs);
    expect(_strokes(merged!).keys, ['a', 'a (anderes Gerät)', 'b', 'c']);
    double x(NoteData note, String page) =>
        (note.getPage(page)!.content.first as PenElement).points.first.x;
    expect(x(merged, 'a'), 10);
    expect(x(merged, 'a (anderes Gerät)'), 90);

    // The other device is still open and goes on. No third page.
    final next = await _merge(
      theirs,
      _set(theirs, 'a', [_stroke('a1', 95), _stroke('a2')]),
      merged,
    );
    expect(_strokes(next!).keys, ['a', 'a (anderes Gerät)', 'b', 'c']);
    expect(x(next, 'a'), 10);
    expect(x(next, 'a (anderes Gerät)'), 95);
  });

  test('neue, gelöschte und eingeschobene Seiten', () async {
    var ours = base.removePage('1.b');
    ours = ours.addPage(_page(strokes(['neu1'])), 'neu').$1;
    var theirs = base.addPage(_page(strokes(['davor'])), 'davor', index: 1).$1;
    theirs = theirs.addPage(_page(strokes(['ende'])), 'ende').$1;
    final merged = await _merge(base, ours, theirs);
    expect(_strokes(merged!), {
      'a': ['a1', 'a2'],
      'davor': ['davor'],
      'c': ['c1'],
      'ende': ['ende'],
      'neu': ['neu1'],
    });
    expect(_strokes(merged).keys, ['a', 'davor', 'c', 'neu', 'ende']);
  });

  test('gelöscht, aber dort weitergeschrieben: die Seite bleibt', () async {
    final merged = await _merge(
      base,
      base.removePage('1.b'),
      _set(base, 'b', strokes(['b1', 'b2'])),
    );
    expect(_strokes(merged!)['b'], ['b1', 'b2']);
  });

  test('beide legen Seite 4 an und schreiben offen weiter', () async {
    final base = _note({
      '1': ['x'],
      '2': ['y'],
      '3': ['z'],
    });
    var tablet = base.addPage(_page(strokes(['t1'])), '').$1;
    var pc = base.addPage(_page(strokes(['p1'])), '').$1;
    expect(tablet.getPages().last, '4');

    // The tablet sends first, the PC puts both together.
    var cloud = (await _merge(base, pc, tablet))!;
    expect(_strokes(cloud)['4'], ['p1']);
    expect(_strokes(cloud)['5'], ['t1']);

    // Both still have their own page 4 open.
    final tabletNext = _set(tablet, '4', strokes(['t1', 't2']));
    cloud = (await _merge(tablet, tabletNext, cloud))!;
    final pcNext = _set(pc, '4', strokes(['p1', 'p2']));
    cloud = (await _merge(pc, pcNext, cloud))!;
    final pages = _strokes(cloud);
    expect(pages.length, 5);
    expect(
      [pages['4'], pages['5']],
      unorderedEquals([
        ['p1', 'p2'],
        ['t1', 't2'],
      ]),
    );
  });

  test('umbenannt hier, beschrieben dort', () async {
    final merged = await _merge(
      base,
      base.renamePage('b', 'Beweis').$1,
      _set(base, 'b', strokes(['b1', 'b2'])),
    );
    expect(_strokes(merged!).keys, ['a', 'Beweis', 'c']);
    expect(_strokes(merged)['Beweis'], ['b1', 'b2']);
  });

  test('umsortiert hier, neue Seite dort', () async {
    final merged = await _merge(
      base,
      base.addPage(_page(strokes(['n'])), 'n').$1,
      base.reorderPage('2.c', 0),
    );
    expect(_strokes(merged!).keys, ['c', 'a', 'b', 'n']);
  });

  test('Bilder, Karteikarten und Name', () async {
    final picture = Uint8List.fromList([1, 2, 3]);
    final (ours, path) = base.importImage(picture, 'png');
    NoteData cards(NoteData note, Map<String, dynamic> value) =>
        note.setInfo(DocumentInfo(extra: {'karten': value}));
    final before = cards(base, {'x': 1});
    final merged = await _merge(
      before,
      cards(ours, {'x': 2}),
      cards(base, {'x': 1, 'y': 5}).setName('Anders'),
    );
    expect(merged!.getAsset(path), picture);
    expect(merged.getInfo()!.extra['karten'], {'x': 2, 'y': 5});
    expect(merged.name, 'Anders');
  });

  test('Notizen zu einer Seite, zweimal anders: beide bleiben', () async {
    NoteData talk(String? text) =>
        base.setPage(_page(strokes(['b1']), extra: {'notizen': ?text}), 'b').$1;
    final merged = await _merge(talk('alt'), talk('hier'), talk('dort'));
    expect(merged!.getPage('b')!.extra['notizen'], 'hier');
    expect(merged.getPage('b (anderes Gerät)')!.extra['notizen'], 'dort');
  });

  test('Verschlüsseltes, Kaputtes und Älteres bleibt getrennt', () async {
    final secret = base.changePassword('geheim');
    expect(await _merge(secret, secret, secret), isNull);
    final whole = base.exportAsBytes();
    expect(
      await mergeNotes('a.bfly', whole, whole, whole.sublist(0, 200)),
      isNull,
    );
    expect(await mergeNotes('a.pdf', whole, whole, whole), isNull);
    final old = base.setMetadata(
      base.getMetadata()!.copyWith(fileVersion: kFileVersion - 1),
    );
    expect(await _merge(old, base, base), isNull);
    // Two pages with one name cannot be told apart.
    final twice = base.setAsset(
      '$kPagesArchiveDirectory/9.a.json',
      utf8.encode(jsonEncode(_page([]).toJson())),
    );
    expect(await _merge(twice, base, base), isNull);
    // Without ids nobody knows which stroke is which: both pages stay.
    NoteData nameless(int count) => base.setAsset(
      '$kPagesArchiveDirectory/0.a.json',
      utf8.encode(
        jsonEncode({
          'layers': [
            {
              'id': 'ebene',
              'content': [
                for (var i = 0; i < count; i++)
                  {..._stroke('').toJson()..remove('id'), 'nr': i},
              ],
            },
          ],
        }),
      ),
    );
    final merged = await _merge(nameless(1), nameless(2), nameless(3));
    expect(merged!.getPage('a')!.content, hasLength(2));
    expect(merged.getPage('a (anderes Gerät)')!.content, hasLength(3));
  });

  test('nichts geht verloren, egal was beide tun', () async {
    for (var seed = 0; seed < 60; seed++) {
      final random = Random(seed);
      var count = 0;
      NoteData act(NoteData note, String who, Set<String> added) {
        for (var i = random.nextInt(5); i >= 0; i--) {
          final pages = note.getPages(true);
          final page = pages[random.nextInt(pages.length)];
          switch (random.nextInt(6)) {
            case 0:
              final id = '$who${count++}';
              added.add(id);
              note = note
                  .addPage(
                    _page([_stroke(id)]),
                    '',
                    index: random.nextBool()
                        ? null
                        : random.nextInt(pages.length),
                  )
                  .$1;
            case 1:
              note = note.reorderPage(page, random.nextInt(pages.length));
            case 2:
              note = note.renamePage(page, '$who-${count++}').$1;
            default:
              final id = '$who${count++}';
              added.add(id);
              note = note
                  .setPage(
                    _page([
                      for (final element in note.getPage(page)!.content)
                        if (added.contains(element.id) || random.nextInt(4) > 0)
                          element,
                      _stroke(id),
                    ]),
                    page,
                  )
                  .$1;
          }
        }
        return note;
      }

      final added = <String>{};
      final base = _note({
        for (var i = 1; i < 5; i++) '$i': ['s$i', 'z$i'],
      });
      final merged = await _merge(
        base,
        act(base, 't', added),
        act(base, 'p', added),
      );
      final strokes = _strokes(merged!).values.expand((e) => e).toList();
      expect(strokes, containsAll(added), reason: '$seed');
      expect(strokes.toSet().length, strokes.length, reason: '$seed doppelt');
    }
  });
}

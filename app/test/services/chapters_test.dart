import 'dart:math';

import 'package:archive/archive.dart';
import 'package:butterfly/services/chapters.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

DocumentPage _sheet([List<Waypoint> waypoints = const []]) => DocumentPage(
  waypoints: waypoints,
  areas: const [
    Area(
      name: 'Blatt',
      width: 100,
      height: 200,
      position: Point(0, 0),
      isInitial: true,
    ),
  ],
);

void main() {
  test('Kapitel stehen in der Reihenfolge der Seiten und auf der Seite', () {
    var data = NoteData(Archive());
    String second;
    (data, _) = data.setPage(
      _sheet(const [
        Waypoint('Unten', Point(0, 150)),
        Waypoint(null, Point(5, 5), 1),
        Waypoint('Oben', Point(0, 50), null, true),
      ]),
      'Eins',
    );
    (data, second) = data.setPage(_sheet(), 'Zwei');
    (data, _) = data.setPage(_sheet(), 'Leer');
    (data, _) = data.setPage(
      _sheet(const [Waypoint('Ende', Point(0, 0))]),
      'Vier',
    );
    // The open page counts as it is now, not as it was stored.
    final chapters = chaptersIn(
      NoteData.fromData(data.exportAsBytes()),
      second,
      _sheet(const [Waypoint('Offen', Point(0, 10))]),
    );
    expect(chapters.map((e) => (e.number, e.name, e.sub)), [
      (1, 'Oben', true),
      (1, 'Unten', false),
      (2, 'Offen', false),
      (4, 'Ende', false),
    ]);
    expect(chapters.first.share, .25);
    expect(chapters.first.sheet, const Rect.fromLTWH(0, 0, 100, 200));

    expect(chapterAt(chapters, 1, 20), -1);
    expect(chapterAt(chapters, 1, 60), 0);
    expect(chapterAt(chapters, 3, 0), 2);
    expect(chapterAt(chapters, 4, 0), 3);
  });

  test('ein Text, der wie ein Kapitel aussieht, stört nicht', () {
    var data = NoteData(Archive());
    (data, _) = data.setPage(
      _sheet(const [Waypoint('Echt', Point(0, 1))])
          .copyWith(extra: {'text': '"waypoints":[]'}),
      'Eins',
    );
    expect(chaptersIn(data, '', const DocumentPage()).single.name, 'Echt');
  });

  test('Unterkapitel überstehen Speichern, alte Wegpunkte bleiben lesbar', () {
    const waypoint = Waypoint('A', Point(1, 2), null, true);
    expect(Waypoint.fromJson(waypoint.toJson()), waypoint);
    final old = waypoint.toJson()..remove('sub');
    expect(Waypoint.fromJson(old).sub, isFalse);
  });

  test('liest Listen in mehreren Schreibweisen', () {
    expect(
      parseChapters('''
Kapitel für DM1
Seite 2, 6 %: Induktion
- Seite 2, 25 %: Beispiel 1: Summe
  3 Beispiel 2
S. 4 (120 %): 5 Aussagen

ohne Zahl
'''),
      [
        (number: 2, page: null, share: .06, name: 'Induktion', sub: false),
        (
          number: 2,
          page: null,
          share: .25,
          name: 'Beispiel 1: Summe',
          sub: true,
        ),
        (number: 3, page: null, share: 0.0, name: 'Beispiel 2', sub: true),
        (number: 4, page: null, share: 1.0, name: '5 Aussagen', sub: false),
      ],
    );
    expect(parseChapters('- Seite 1: A\n- Seite 2: B').map((e) => e.sub), [
      false,
      false,
    ]);
  });

  test('eine kopierte Liste ergibt dieselben Kapitel', () {
    const chapters = [
      Chapter(
        '0.a',
        1,
        Waypoint('Eins', Point(0, 50)),
        Rect.fromLTWH(0, 0, 100, 200),
      ),
      Chapter('1.b', 2, Waypoint('Zwei', Point(0, 0), null, true), null),
    ];
    final lines = parseChapters(writeChapters(chapters));
    expect(lines, [
      (number: 1, page: null, share: .25, name: 'Eins', sub: false),
      (number: 2, page: null, share: 0.0, name: 'Zwei', sub: true),
    ]);
    // Pasting it into the same notebook adds nothing.
    expect(
      newChapters(lines, chapters, [
        for (final e in ['a', 'b']) (e, '0.$e'),
      ]),
      isEmpty,
    );
    expect(newChapters(lines, const [], const [('a', '0.a')]), [lines.first]);
  });

  test('ein Name kommt auf jeder Seite nur einmal vor', () {
    final page = _sheet(const [
      Waypoint('A', Point(0, 0)),
      Waypoint('A (2)', Point(0, 1)),
    ]);
    expect(freeName(page, 'A'), 'A (3)');
    expect(freeName(page, 'A', except: 'A'), 'A');
    expect(freeName(page, 'B'), 'B');
  });

  test(
    'Vorschläge folgen dem Namen der Seite und weichen eigenen Kapiteln',
    () {
      var data = NoteData(Archive());
      (data, _) = data.setPage(_sheet(), 'Titel');
      (data, _) = data.setPage(
        _sheet(const [Waypoint('Eigener Name', Point(0, 101))]),
        'Heft',
      );
      final proposals = parseChapters('''
Seite 1 [Heft], 50 %: Gleiche Stelle
Seite 1 [Heft], 10 %: Neu
Seite 9: Fehlt
Seite 1 [Weg]: Fehlt auch
Seite 1: Vorn
''');
      final chapters = chaptersIn(data, '', const DocumentPage(), proposals);
      expect(chapters.map((e) => (e.number, e.name, e.y, e.proposed)), [
        (1, 'Vorn', 0, true),
        (2, 'Neu', 20, true),
        (2, 'Eigener Name', 101, false),
      ]);
    },
  );
}

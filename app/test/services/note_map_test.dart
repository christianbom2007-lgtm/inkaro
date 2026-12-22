import 'dart:io';
import 'dart:math';

import 'package:butterfly/api/file_system.dart';
import 'package:butterfly/models/defaults.dart';
import 'package:butterfly/models/paper.dart';
import 'package:butterfly/services/day_page.dart';
import 'package:butterfly/services/note_map.dart';
import 'package:butterfly/views/note_links.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lw_file_system/lw_file_system.dart';

NoteData _note(List<String> links) => DocumentDefaults.createDocument(
  name: 'Test',
  page: DocumentPage(
    layers: [
      DocumentLayer(
        id: 'a',
        content: [
          for (final link in links)
            createNoteLink(link, const Point(1, 1), dark: true),
        ],
      ),
    ],
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('liest Verknüpfungen aus der Datei, auch mit Sonderzeichen', () {
    final star = readStar((
      'Uni/Mathe.bfly',
      _note(['Uni/Übung "1".bfly', 'Ideen.bfly', 'Ideen.bfly']).toFile().data,
    ));
    expect(star.links, ['Uni/Übung "1".bfly', 'Ideen.bfly']);
    expect(star.name, 'Mathe');
    expect(star.folder, 'Uni');
    expect(star.pages, 1);
  });

  test('verbundene Notizen stehen nah, keine liegt auf einer anderen', () {
    final stars = [
      for (var i = 0; i < 24; i++)
        NoteStar(
          path: 'Ordner ${i % 3}/Notiz $i.bfly',
          links: [if (i % 4 == 0) 'Ordner ${(i + 3) % 3}/Notiz ${i + 3}.bfly'],
        ),
      const NoteStar(path: 'Tot.bfly', links: ['gibt es nicht.bfly']),
    ];
    final sky = arrangeSky(stars);
    expect(sky.lines, hasLength(6));
    var nearest = double.infinity, all = 0.0, count = 0;
    for (var a = 0; a < stars.length; a++) {
      for (var b = a + 1; b < stars.length; b++) {
        final distance = sky.places[a].distanceTo(sky.places[b]);
        nearest = min(nearest, distance);
        all += distance;
        count++;
      }
    }
    expect(nearest, greaterThan(50));
    final linked = [
      for (final (a, b) in sky.lines) sky.places[a].distanceTo(sky.places[b]),
    ].reduce((a, b) => a + b);
    expect(linked / sky.lines.length, lessThan(all / count));
    for (final place in sky.places) {
      expect(place.x, inInclusiveRange(100, sky.width));
      expect(place.y, inInclusiveRange(100, sky.height));
    }
    // The next time it looks the same, whatever the order of the files.
    expect(arrangeSky(stars.reversed.toList()).places, sky.places);
  });

  test('leer, eine einzige und sehr viele Notizen gehen auch', () {
    expect(arrangeSky(const []).stars, isEmpty);
    expect(arrangeSky(const [NoteStar(path: 'A.bfly')]).places, hasLength(1));
    final watch = Stopwatch()..start();
    arrangeSky([
      for (var i = 0; i < 400; i++) NoteStar(path: 'O${i % 20}/$i.bfly'),
    ]);
    expect(watch.elapsed, lessThan(const Duration(seconds: 4)));
  });

  group('Tagesseite', () {
    final day = DateTime(2026, 12, 23, 9);
    test('nimmt Fälliges zuerst und lässt Späteres weg', () {
      final tasks = tasksFor(day, [
        (title: 'ohne Tag', due: null),
        (title: 'morgen', due: DateTime(2026, 12, 24)),
        (title: 'heute', due: DateTime(2026, 12, 23, 23)),
        (title: 'überfällig', due: DateTime(2026, 12, 20)),
      ]);
      expect(tasks.map((e) => e.title), ['überfällig', 'heute', 'ohne Tag']);
    });

    test('das Datum aus Obsidian wird zum Datum', () {
      expect(obsidianTask('Bericht abgeben 📅 2027-01-15'), (
        title: 'Bericht abgeben',
        due: DateTime(2027, 1, 15),
      ));
      expect(obsidianTask('Lesen'), (title: 'Lesen', due: null));
    });

    test('bleibt auf dem Blatt, wie viele Aufgaben es auch sind', () {
      for (final paper in Paper.all) {
        for (final count in [0, 1, 200]) {
          final page = buildDayPage(day, [
            for (var i = 0; i < count; i++) (title: 'Aufgabe $i', due: null),
          ], paper);
          final area = page.areas.single;
          for (final element in page.content) {
            final Point<double> at = switch (element) {
              TextElement e => e.position,
              ShapeElement e => e.secondPosition,
              _ => throw element,
            };
            expect(at.x, inInclusiveRange(0, area.width), reason: paper.name);
            expect(
              at.y,
              inInclusiveRange(0, area.height * .7),
              reason: paper.name,
            );
          }
        }
      }
    });

    test(
      'jeder Tag hat ein Blatt, zweimal öffnen legt nichts doppelt an',
      () async {
        final folder = Directory.systemTemp.createTempSync('tagesseite');
        addTearDown(() => folder.deleteSync(recursive: true));
        final system = TypedDirectoryFileSystem<NoteFile>.build(
          FileSystemConfig(
            storeName: 'documents',
            getDirectory: (_) async => folder.path,
            database: 'test',
            databaseVersion: 1,
          ),
          onEncode: encodeNoteFile,
          onDecode: decodeNoteFile,
        );
        final first = await prepareDayPage(system, day, [
          (title: 'Einkaufen', due: null),
        ], paper: Paper.standardDark);
        expect(first.page, '23.12.2026');
        Future<NoteData> read() async =>
            ((await system.getAsset(first.path)) as FileSystemFile<NoteFile>)
                .data!
                .load()!;
        expect((await read()).getPages(), ['23.12.2026']);
        await prepareDayPage(system, day, const [], paper: Paper.standardDark);
        expect((await read()).getPages(), ['23.12.2026']);
        final next = await prepareDayPage(
          system,
          day.add(const Duration(days: 1)),
          const [],
          paper: Paper.standardDark,
        );
        expect(next.path, first.path);
        expect((await read()).getPages(), ['23.12.2026', '24.12.2026']);
        expect((await read()).resolvePageId('24.12.2026'), isNotNull);
      },
    );
  });
}

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:butterfly/dialogs/anki_export.dart';
import 'package:butterfly/models/flashcards.dart';
import 'package:butterfly/models/memory.dart';
import 'package:butterfly/models/paper.dart';
import 'package:butterfly/services/anki/anki_package.dart';
import 'package:butterfly/services/anki/sqlite_file.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:dart_leap/dart_leap.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

AnkiCard _card(int index, {bool covered = false}) => AnkiCard(
  id: 'karte-$index',
  question: covered ? '' : 'Ist $index < ${index + 1} & „wahr“?\nWarum?',
  front: covered ? Uint8List.fromList([1, index % 256, index ~/ 256]) : null,
  back: Uint8List.fromList([2, index % 256, index ~/ 256]),
  source: 'Mathe, Seite ${index + 1}',
  progress: index % 3 == 0
      ? const Progress()
      : Progress(
          2,
          dayNumber(DateTime(2026, 5, 4)) + index % 9 - 4,
          const Memory(12.345, 4.2),
          dayNumber(DateTime(2026, 4, 24)),
        ),
);

/// For looking at it with the real SQLite and the real Anki.
void _keep(String name, Uint8List bytes) {
  if (Platform.environment['ANKI'] case final folder?) {
    File('$folder/$name').writeAsBytesSync(bytes);
  }
}

void main() {
  test('schreibt Tabellen, die über viele Seiten gehen', () {
    final bytes = writeSqlite([
      const SqliteTable(
        'leer',
        'CREATE TABLE leer (id integer primary key)',
        [],
      ),
      SqliteTable('t', 'CREATE TABLE t (id integer primary key, a, b)', [
        for (var i = 0; i < 20000; i++)
          [i * 3 + 1, i.isEven ? -i : i * 1000000000, 'ä$i'],
      ]),
      SqliteTable('lang', 'CREATE TABLE lang (id integer primary key, a, b)', [
        for (var i = 0; i < 60; i++) [i + 1, 'x' * (i * 211), i / 8],
        for (final (i, size) in [4050, 4056, 4057, 4058, 4059, 100000].indexed)
          [100 + i, 'y' * size, null],
      ]),
    ], userVersion: 7);
    _keep('gross.sqlite', bytes);
    expect(bytes.length % 4096, 0);
    expect(ByteData.sublistView(bytes).getUint32(28) * 4096, bytes.length);
    expect(ascii.decode(bytes.sublist(0, 15)), 'SQLite format 3');
  });

  test('ein Paket enthält Karten und Bilder', () {
    final bytes = writeAnkiPackage((
      deck: 'Analysis::1',
      cards: [for (var i = 0; i < 300; i++) _card(i, covered: i.isOdd)],
      pace: 1,
      now: DateTime(2026, 5, 4, 15),
    ));
    _keep('viele.apkg', bytes);
    final archive = ZipDecoder().decodeBytes(bytes);
    final names =
        jsonDecode(utf8.decode(archive.findFile('media')!.content)) as Map;
    expect(names.length, 450);
    expect(names.values.toSet().length, 450);
    for (final key in names.keys) {
      expect(archive.findFile('$key'), isNotNull);
    }
    final text = latin1.decode(archive.findFile('collection.anki2')!.content);
    expect(text, contains('Inkaro::Analysis:1'));
    expect(text, contains('Ist 0 &lt; 1 &amp;'));
    expect(text, contains(names['0'] as String));
  });

  testWidgets('zeichnet Fragen verdeckt und Antworten offen', (tester) async {
    tester.view
      ..physicalSize = const Size(900, 640)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final answer = PenElement(
      id: 'l',
      points: [
        for (var x = 120.0; x < 640; x += 12)
          PathPoint(x, 300 + (x / 12).round() % 3 * 8, 1),
      ],
      property: PenProperty(
        strokeWidth: 4,
        paint: ElementPaint.solid(color: SRGBColor.white),
      ),
    );
    final (note, page) = NoteData(Archive())
        .setMetadata(FileMetadata(type: NoteFileType.document, name: 'Mathe'))
        .addPage(
          DocumentPage(
            backgrounds: [Paper.standardDark.toBackground()],
            areas: [Paper.standardDark.toArea('Blatt')],
            layers: [
              DocumentLayer(id: 'a', content: [answer]),
            ],
          ),
          'Seite 1',
        );
    Flashcard card(String id, String question, {String? on}) => Flashcard(
      id: id,
      page: on ?? page,
      rect: const Rect.fromLTRB(110, 290, 650, 330),
      question: question,
      progress: const Progress(1, 20, Memory(3, 5), 17),
    );
    final cards = [card('a', ''), card('b', 'Was?')];
    final steps = <double>[];
    final drawn = (await tester.runAsync(
      () => drawAnkiCards(note, [
        ...cards,
        card('c', '', on: 'gibt es nicht'),
      ], onProgress: steps.add),
    ))!;
    expect(drawn.failed, 1);
    expect(steps.last, 1);
    final [covered, asked] = drawn.cards;
    expect(covered.source, 'Mathe, Seite 1');
    expect(covered.front, isNot(covered.back));
    expect(asked.front, isNull);
    _keep(
      'echt.apkg',
      writeAnkiPackage((
        deck: 'Mathe',
        cards: drawn.cards,
        pace: 1,
        now: DateTime.now(),
      )),
    );

    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          theme: ThemeData(brightness: Brightness.dark),
          home: Scaffold(
            body: AnkiExportDialog(note: note, cards: cards),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('2 Karten aus „Mathe“'), findsOneWidget);
    expect(find.textContaining('Lernfortschritt'), findsOneWidget);
    if (Platform.environment['BILDER'] case final folder?) {
      await tester.runAsync(() async {
        final image =
            await (key.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary)
                .toImage();
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        await File('$folder/anki_fenster.png')
            .writeAsBytes(data!.buffer.asUint8List());
      });
    }
  });
}

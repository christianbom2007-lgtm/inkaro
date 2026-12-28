import 'dart:io';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:butterfly/dialogs/flashcards.dart';
import 'package:butterfly/handlers/handler.dart';
import 'package:butterfly/models/flashcards.dart';
import 'package:butterfly/models/paper.dart';
import 'package:butterfly/services/card_index.dart';
import 'package:butterfly/views/home/cards.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:dart_leap/dart_leap.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

PenElement _line(String id, double y, {double from = 120}) => PenElement(
  id: id,
  points: [
    for (var x = from; x < 640; x += 12)
      PathPoint(x, y + (x / 12).round() % 3 * 8, 1),
  ],
  property: PenProperty(
    strokeWidth: 4,
    paint: ElementPaint.solid(color: SRGBColor.white),
  ),
);

ShapeElement _tape(String id, double y) => createTape(
  Offset(300, y),
  Offset(560, y),
  width: 40,
  color: SRGBColor(0xFFF3C969),
)!.copyWith(id: id);

NoteData _note(List<List<PadElement>> pages) {
  var note = NoteData(Archive())
      .setMetadata(FileMetadata(type: NoteFileType.document, name: 'Mathe'));
  for (final (index, content) in pages.indexed) {
    (note, _) = note.addPage(
      DocumentPage(
        backgrounds: [Paper.standardDark.toBackground()],
        areas: [Paper.standardDark.toArea('Blatt')],
        layers: [DocumentLayer(id: 'a', content: content)],
      ),
      'Seite ${index + 1}',
    );
  }
  return note;
}

void main() {
  test('die Abstände wachsen und fallen beim Vergessen zurück', () {
    var progress = const Progress();
    var day = 100, last = 0;
    for (var i = 0; i < 5; i++) {
      progress = progress.next(Known.yes, day);
      expect(progress.due - day, greaterThan(last));
      last = progress.due - day;
      day = progress.due;
    }
    // The first answer has nothing before it to compare with.
    expect(progress.answers.length, 4);
    final after = progress.next(Known.no, day);
    expect((after.step, after.due), (0, day));
    // Once more on the same evening: back tomorrow or a little later, not
    // after the long pause from before.
    final again = after.next(Known.yes, day);
    expect(again.due - day, inInclusiveRange(1, 10));
    expect(again.answers.length, after.answers.length);
    // The clock change must not swallow a day.
    expect(
      dayNumber(DateTime(2026, 3, 30)) - dayNumber(DateTime(2026, 3, 28, 23)),
      2,
    );
  });

  test('der alte Lernstand bleibt erhalten', () async {
    Future<Progress> read(Map<String, dynamic> entry) async {
      final (cards, stored) = await findCards(
        _note([
          [_tape('a', 300)],
        ]),
        {
          flashcardsKey: {'a': entry},
        },
        50,
      );
      expect(stored['a'], entry);
      return cards.single.progress;
    }

    // Known four times in a row, asked again after 16 days.
    final old = await read({'n': 4, 'd': 60});
    expect((old.step, old.due, old.last), (4, 60, 44));
    expect(old.memory!.stability, 16);
    expect(old.next(Known.yes, 60).due - 60, greaterThan(16));
    // Never known: as new.
    expect((await read({'n': 0, 'd': 50})).memory, isNull);

    // What is written is read again.
    final now = old.next(Known.yes, 60);
    final entry = now.toEntry();
    final back = await read(entry);
    expect(back.toEntry(), entry);
    expect(back.answers.single.days, 16);
    expect(back.next(Known.yes, 200).due, now.next(Known.yes, 200).due);
    // An older version on another device went on from there.
    final elsewhere = await read({...entry, 'n': 6, 'd': 180});
    expect((elsewhere.due, elsewhere.memory!.stability), (180, 80));
    for (final junk in [
      {
        'n': 2,
        'd': 9,
        'k': [0, 'x', null, 9],
        'v': 'x',
      },
      {
        'n': 2,
        'd': 9,
        'k': [-3, 5, 1, 9],
        'v': [
          3,
          [1, 9, 1, 1],
          [1, 3, 0, 1],
          [1, 3, 1, 0],
        ],
      },
    ]) {
      final progress = await read(junk);
      expect(progress.memory!.stability, 3);
      expect(progress.answers, isEmpty);
    }
  });

  test('findet Klebeband und eigene Karten in Lesereihenfolge', () async {
    final answer = _line('antwort', 200);
    final own = newCard(
      page: 'weg',
      elements: [answer],
      rect: const Rect.fromLTRB(110, 190, 650, 230),
      question: ' Was ist das? ',
      today: 5,
    );
    final note = _note([
      [_tape('b', 500), _tape('a', 300)],
      [_line('andere', 100)],
      // It was moved since then.
      [
        answer.copyWith(
          points: [
            for (final p in answer.points) PathPoint(p.x + 10, p.y + 50, 1),
          ],
        ),
      ],
    ]);
    final (cards, stored) = await findCards(note, {
      flashcardsKey: {
        'eigen': own,
        'b': {'n': 3, 'd': 40},
        'alt': {'n': 1, 'd': 1},
      },
    }, 7);
    expect([for (final e in cards) e.id], ['a', 'b', 'eigen']);
    expect(cards[0].progress.due, 7);
    expect(cards[1].progress.step, 3);
    expect(cards[2].question, 'Was ist das?');
    expect(cards[2].rect, const Rect.fromLTRB(120, 240, 660, 280));
    // What was erased is kept, but nobody is asked for it.
    expect(stored['alt'], {'n': 1, 'd': 1, 'weg': true});
    expect(dueDays({flashcardsKey: stored}), [5, 7, 40]);
  });

  test('Unsinn in der Datei stört nicht', () async {
    for (final junk in [
      7,
      'x',
      [1],
      {'a': 3},
      {
        'a': {
          'n': 'x',
          'd': null,
          'e': 'antwort',
          'r': [1, 2],
          'a': 'q',
        },
      },
      {
        'a': {
          'n': -4,
          'e': 'antwort',
          'r': [0, 0, double.nan, 3],
        },
      },
    ]) {
      final extra = {flashcardsKey: junk};
      expect(() => dueDays(extra), returnsNormally);
      final (cards, _) = await findCards(
        _note([
          [_line('antwort', 200)],
        ]),
        extra,
        1,
      );
      expect(cards, isEmpty);
    }
  });

  test('das Verzeichnis liest nur, was sich geändert hat', () async {
    SharedPreferences.setMockInitialValues({});
    var read = 0;
    Future<List<int>> days(String path) async {
      read++;
      return path == 'a.bfly' ? [3, 9] : [];
    }

    const files = [
      (path: 'a.bfly', version: 'a@1'),
      (path: 'b.bfly', version: 'b@1'),
    ];
    final notes = await CardIndex().read(files, days);
    expect(notes.single.name, 'a');
    expect(notes.single.dueOn(3), 1);
    // Also after the next start.
    await CardIndex().read(files, days);
    expect(read, 2);
    await CardIndex().read([
      files.first,
      (path: 'b.bfly', version: 'b@2'),
    ], days);
    expect(read, 3);

    final note = _note([[]]).setInfo(
      DocumentInfo(
        extra: {
          flashcardsKey: {
            'x': {'n': 0, 'd': 12},
          },
        },
      ),
    );
    expect(readDueDays((note.toFile().data, null)), [12]);
    expect(readDueDays((Uint8List(3), null)), isEmpty);
  });

  testWidgets('umdrehen, werten, wiederkommen, fertig', (tester) async {
    tester.view
      ..physicalSize = const Size(1000, 760)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    final note = _note([
      [
        _line('l1', 220),
        _line('l2', 290),
        _line('l3', 360),
        _tape('a', 300),
        _tape('b', 370),
      ],
    ]);
    final answer = _line('l1', 220);
    final (cards, _) = (await tester.runAsync(
      () => findCards(note, {
        flashcardsKey: {
          'eigen': newCard(
            page: 'Seite 1',
            elements: [answer],
            rect: const Rect.fromLTRB(110, 210, 650, 250),
            question: 'Wie lautet der Satz des Pythagoras?',
            today: 1,
          ),
        },
      }, 1),
    ))!;
    final changes = <String, Map<String, dynamic>>{};
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          theme: ThemeData(
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF5B7CF0),
              brightness: Brightness.dark,
            ),
          ),
          home: Scaffold(
            body: FlashcardsDialog(
              note: note,
              cards: cards,
              today: 1,
              onChanged: (id, change) => changes[id] = change,
            ),
          ),
        ),
      ),
    );
    Future<void> shot(String name) async {
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 150)),
        );
        await tester.pump(const Duration(milliseconds: 300));
      }
      final folder = Platform.environment['BILDER'];
      if (folder == null) return;
      await tester.runAsync(() async {
        final image =
            await (key.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary)
                .toImage();
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        await File('$folder/$name.png')
            .writeAsBytes(data!.buffer.asUint8List());
      });
    }

    await shot('karte_1');
    expect(find.text('1 von 3'), findsOneWidget);
    expect(find.text('Wie lautet der Satz des Pythagoras?'), findsOneWidget);
    // Rating without having seen the answer does nothing.
    await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
    expect(changes, isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    await shot('karte_2');
    await tester.tap(find.text('Gewusst'));
    await tester.pump();
    expect(changes['eigen'], {
      'n': 1,
      'd': 3,
      'k': [2.307, 2.118, 1, 3],
    });
    await shot('karte_3');
    await tester.tap(find.text('Antwort zeigen'));
    await tester.pump();
    await shot('karte_4');
    await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
    await tester.pump(const Duration(seconds: 1));
    expect(changes['a'], containsPair('d', 1));
    // It comes back in the same round.
    for (final id in ['b', 'a']) {
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump(const Duration(seconds: 1));
      await tester.sendKeyEvent(LogicalKeyboardKey.digit3);
      await tester.pump(const Duration(seconds: 1));
      expect(changes[id]!['n'], 1);
    }
    // One was forgotten before, the other was easy right away.
    expect(changes['a']!['d'], lessThan(changes['b']!['d'] as int));
    expect(find.text('Fertig für heute'), findsOneWidget);
    expect(find.textContaining('kommt in 2 Tagen'), findsOneWidget);
    await shot('karte_5');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('die Tagesseite nennt fällige Notizbücher', (tester) async {
    String? opened;
    final today = DateTime(2026, 5, 4), day = dayNumber(today);
    Future<void> show(List<LearnedNote> notes) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CardsPanel(
            today: today,
            notes: notes,
            onLearn: (path) => opened = path,
          ),
        ),
      ),
    );
    await show([
      LearnedNote('Uni/Mathe.bfly', [day - 3, day, day + 1]),
      LearnedNote('Bio.bfly', [day + 2]),
    ]);
    expect(find.text('Mathe'), findsOneWidget);
    expect(find.text('2 Karten'), findsOneWidget);
    expect(find.text('Bio'), findsNothing);
    await tester.tap(find.text('Lernen'));
    expect(opened, 'Uni/Mathe.bfly');
    await show([
      LearnedNote('Bio.bfly', [day + 2]),
    ]);
    expect(find.textContaining('in 2 Tagen'), findsOneWidget);
  });
}

import 'dart:io';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:butterfly/dialogs/compare.dart';
import 'package:butterfly/models/paper.dart';
import 'package:butterfly/services/day_page.dart';
import 'package:butterfly/services/version_compare.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:dart_leap/dart_leap.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

PadElement _line(
  String? id,
  double y, {
  double from = 150,
  double to = 700,
  int color = 0xFFFFFFFF,
}) => PenElement(
  id: id,
  points: [
    for (var x = from; x < to; x += 12)
      PathPoint(x, y + (x / 12).round() % 3 * 9, 1),
  ],
  property: PenProperty(
    strokeWidth: 5,
    paint: ElementPaint.solid(color: SRGBColor(color)),
  ),
);

DocumentPage _page(
  List<PadElement> content, {
  Paper paper = Paper.standardDark,
}) => DocumentPage(
  backgrounds: [paper.toBackground()],
  areas: [paper.toArea('Blatt')],
  layers: [DocumentLayer(id: 'a', content: content)],
);

NoteData _note(List<(String, DocumentPage)> pages) {
  var note = NoteData(Archive())
      .setMetadata(FileMetadata(type: NoteFileType.document, name: 'Mathe'));
  for (final (name, page) in pages) {
    (note, _) = note.addPage(page, name, addNumber: false);
  }
  return note;
}

PadElement _text(String value, double y) =>
    writeOnPage(value, 40, y, 34, const SRGBColor(0xFFE8EAF0), width: 200);

final _title = _text('Ableitungen', 24);

NoteData get _before => _note([
  (
    'Seite 1',
    _page([_title, _line('a', 200), _line('b', 260), _line('c', 320)]),
  ),
  ('Seite 2', _page([_line('d', 200)])),
  ('Seite 3', _page([_line('e', 200)])),
]);

NoteData get _after => _note([
  ('Seite 0', _page([_line('neu', 200)])),
  (
    'Seite 1',
    _page([
      _title,
      _line('a', 200),
      _line('b', 260, to: 900, color: 0xFFFFC83D),
      _line('f', 420, color: 0xFF7FB2FF),
      _line('g', 450, color: 0xFF7FB2FF),
    ]),
  ),
  ('Seite 2', _page([_line('d', 200)])),
]);

void main() {
  test('findet, was dazukam, wegfiel und sich änderte', () {
    final pages = compareNotes(_before, _after);
    expect(
      [for (final page in pages) (page.name, page.summary)],
      [
        ('Seite 0', 'Neue Seite'),
        ('Seite 1', '2 dazu, 1 weg, 1 geändert'),
        ('Seite 2', 'Unverändert'),
        ('Seite 3', 'Gibt es nicht mehr'),
      ],
    );
    expect(pages[1].marksBefore, {2: Change.changed, 3: Change.removed});
    expect(pages[1].marksAfter, {
      2: Change.changed,
      3: Change.added,
      4: Change.added,
    });
  });

  test('gleich bleibt gleich, auch ohne Kennung, umsortiert und umbenannt', () {
    PageDifference compare(DocumentPage a, DocumentPage b) =>
        compareNotes(_note([('S', a)]), _note([('S', b)])).single;
    expect(
      compare(
        _page([_line('a', 200), _line(null, 300)]),
        _page([_line('x', 300), _line('y', 200)]),
      ).isSame,
      isTrue,
    );
    expect(
      compare(
        _page([_line('a', 200)]),
        _page([_line('a', 200)], paper: Paper.standard),
      ).summary,
      'anderes Papier',
    );
    // Two strokes that look alike, and one of them is gone.
    expect(
      compare(
        _page([_line('a', 200), _line('b', 200)]),
        _page([_line('b', 200)]),
      ).marksBefore,
      {0: Change.removed},
    );
    final renamed = compareNotes(
      _note([
        ('Alt', _page([_line('a', 200)])),
      ]),
      _note([
        ('Neu', _page([_line('a', 200)])),
      ]),
    );
    expect(renamed.single.isSame, isTrue);
  });

  test('nahe Rahmen werden einer, ferne bleiben getrennt', () {
    const a = Rect.fromLTWH(0, 0, 10, 10), b = Rect.fromLTWH(25, 0, 10, 10);
    expect(mergeNear([a, b], 10), [const Rect.fromLTRB(-10, -10, 45, 20)]);
    expect(mergeNear([a, b], 5), hasLength(2));
    // The one in the middle joins both.
    expect(
      mergeNear([a, b, const Rect.fromLTWH(12, 0, 10, 10)], 5),
      hasLength(1),
    );
  });

  testWidgets('die Rahmen liegen um die geänderten Striche', (tester) async {
    await tester.runAsync(() async {
      final difference = compareNotes(_before, _after)[1];
      final (old, now) = await drawDifference(
        _before,
        _after,
        difference,
        longest: 400,
      );
      final height = Paper.standardDark.heightMm * unitsPerMm;
      Rect frame(ComparedPicture picture, Change change) =>
          picture.frames.singleWhere((e) => e.$1 == change).$2;
      expect(frame(old!, Change.removed).center.dy * height, closeTo(329, 8));
      expect(frame(now!, Change.changed).center.dy * height, closeTo(269, 8));
      // Both new lines share one frame.
      final added = frame(now, Change.added);
      expect(added.top * height, lessThan(420));
      expect(added.bottom * height, greaterThan(450));
      old.image.dispose();
      now.image.dispose();

      // Whiteboards show the same part, although something was added far away.
      DocumentPage board(List<PadElement> content) => DocumentPage(
        layers: [DocumentLayer(id: 'a', content: content)],
      );
      final small = _note([
        ('W', board([_line('a', 0)])),
      ]);
      final large = _note([
        ('W', board([_line('a', 0), _line('b', 3000)])),
      ]);
      final (first, second) = await drawDifference(
        small,
        large,
        compareNotes(small, large).single,
        longest: 400,
      );
      expect(
        (first!.image.width, first.image.height),
        (second!.image.width, second.image.height),
      );
      first.image.dispose();
      second.image.dispose();
    });
  });

  testWidgets('das Fenster zeigt nur geänderte Seiten', (tester) async {
    tester.view
      ..physicalSize = const Size(1200, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final folder = Platform.environment['BILDER'];
    if (folder != null) {
      final icons =
          '${Platform.environment['FLUTTER_ROOT']}/bin/cache/'
          'artifacts/material_fonts/MaterialIcons-Regular.otf';
      for (final (family, path) in [
        ('Roboto', 'fonts/Roboto-Variable.ttf'),
        ('MaterialIcons', icons),
      ]) {
        final file = File(path);
        if (!file.existsSync()) continue;
        final bytes = file.readAsBytesSync();
        await (FontLoader(
          family,
        )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
      }
    }
    final key = GlobalKey();
    final before = _before.toFile().data, after = _after.toFile().data;
    Future<Uint8List> read(Uint8List bytes) async => bytes;
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            fontFamily: 'Roboto',
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF5B7CF0),
              brightness: Brightness.dark,
            ),
          ),
          home: Scaffold(
            body: CompareDialog(
              versions: [
                NoteVersion(label: 'Jetzt', read: () => read(after)),
                NoteVersion(
                  label: '27.12.2026, 18:20',
                  read: () => read(before),
                ),
              ],
              before: 1,
            ),
          ),
        ),
      ),
    );
    Future<void> shot(String name) async {
      for (var i = 0; i < 12; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 150)),
        );
        await tester.pump(const Duration(milliseconds: 300));
      }
      if (folder == null) return;
      await tester.runAsync(() async {
        final image =
            await (key.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary)
                .toImage(pixelRatio: 2);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        await File('$folder/$name.png')
            .writeAsBytes(data!.buffer.asUint8List());
      });
    }

    tester.view.physicalSize = const Size(390, 800);
    await shot('vergleich_handy');
    expect(tester.takeException(), isNull);
    tester.view.physicalSize = const Size(1200, 900);
    await shot('vergleich_1');
    expect(find.textContaining('Neue Seite'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, -560));
    await shot('vergleich_2');
    expect(find.textContaining('2 dazu, 1 weg, 1 geändert'), findsOneWidget);
    expect(find.textContaining('Seite 2'), findsNothing);
    await tester.tap(find.bySemanticsLabel(RegExp('Seite 1 groß zeigen')));
    await shot('vergleich_3');
    expect(find.byType(InteractiveViewer), findsOneWidget);
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    for (var i = 0; i < 3; i++) {
      await tester.drag(find.byType(ListView), const Offset(0, -3000));
      await shot('vergleich_4');
    }
    expect(
      find.text('Eine weitere Seite ist gleich geblieben.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  });
}

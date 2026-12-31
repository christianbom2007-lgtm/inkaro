import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:butterfly/dialogs/choose_notebook.dart';
import 'package:butterfly/dialogs/flashcards.dart';
import 'package:butterfly/dialogs/learn_notes.dart';
import 'package:butterfly/dialogs/quick_note.dart';
import 'package:butterfly/handlers/handler.dart';
import 'package:butterfly/models/flashcards.dart';
import 'package:butterfly/models/paper.dart';
import 'package:butterfly/models/writing_lines.dart';
import 'package:butterfly/services/card_index.dart';
import 'package:butterfly/services/day_page.dart';
import 'package:butterfly/services/note_export.dart';
import 'package:butterfly/services/page_text.dart';
import 'package:butterfly/services/quick_note.dart';
import 'package:butterfly/views/home/learn.dart';
import 'package:butterfly/views/reader.dart';
import 'package:butterfly/api/file_system.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:dart_leap/dart_leap.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lw_file_system/lw_file_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/mocks.dart';

final _frame = GlobalKey();

/// Only when asked for, to look at it: BILDER=folder
Future<void> _picture(WidgetTester tester, String name) async {
  final folder = Platform.environment['BILDER'];
  if (folder == null) return;
  await tester.runAsync(() async {
    final boundary =
        _frame.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 1.5);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$folder/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 60)),
    );
    await tester.pump(const Duration(milliseconds: 150));
  }
}

Future<void> _show(WidgetTester tester, Widget child) async {
  tester.view
    ..physicalSize = const Size(390, 844)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    RepaintBoundary(
      key: _frame,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF5B7CF0),
            brightness: Brightness.dark,
          ),
          fontFamily: Platform.environment['BILDER'] == null
              ? null
              : 'Comfortaa',
        ),
        home: child,
      ),
    ),
  );
  await _settle(tester);
}

ShapeElement _tape(String id, double y) => createTape(
  Offset(520, y),
  Offset(820, y),
  width: 44,
  color: const SRGBColor(0xFFF3C969),
)!.copyWith(id: id);

NoteData _note() {
  const paper = Paper.standardDark;
  return NoteData(Archive())
      .setMetadata(FileMetadata(type: NoteFileType.document, name: 'Mathe'))
      .addPage(
        DocumentPage(
          backgrounds: [paper.toBackground()],
          areas: [paper.toArea('Blatt')],
          layers: [
            DocumentLayer(
              id: 'a',
              content: [
                writeOnPage(
                  'Die Ableitung von sin(x) ist   cos(x)',
                  40,
                  70,
                  34,
                  SRGBColor.white,
                  width: 200,
                ),
                writeOnPage(
                  'Die Ableitung von ln(x) ist    1/x',
                  40,
                  110,
                  34,
                  SRGBColor.white,
                  width: 200,
                ),
                _tape('sinus', 290),
                _tape('log', 442),
              ],
            ),
          ],
        ),
        'Seite 1',
      )
      .$1;
}

/// Lists what it holds, which the usual one does not do for the root.
class _Books extends Mock implements DocumentFileSystem {
  final notes = <String, NoteFile>{};

  @override
  Future<FileSystemEntity<NoteFile>?> getAsset(
    String path, {
    int listLevel = oneListLevel,
    bool readData = true,
    bool forceRemote = false,
    bool absolute = false,
  }) async => path.isEmpty
      ? FileSystemDirectory(
          const AssetLocation(path: '', remote: ''),
          assets: [
            for (final name in notes.keys)
              FileSystemFile(AssetLocation(path: name, remote: '')),
          ],
        )
      : FileSystemFile(
          AssetLocation(path: path, remote: ''),
          data: notes[path],
        );

  @override
  Future<FileSystemFile<NoteFile>> createFileWithName(
    NoteFile data, {
    String? name,
    String? suffix,
    String? directory,
    bool forceSync = false,
  }) async {
    final path = '$name$suffix';
    notes[path] = data;
    return FileSystemFile(
      AssetLocation(path: path, remote: ''),
      data: data,
    );
  }

  @override
  Future<void> updateFile(
    String path,
    NoteFile data, {
    bool forceSync = false,
  }) async => notes[path] = data;
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    if (Platform.environment['BILDER'] == null) return;
    final fonts = jsonDecode(await rootBundle.loadString('FontManifest.json'));
    for (final family in fonts as List) {
      final loader = FontLoader(family['family'] as String);
      for (final font in family['fonts'] as List) {
        loader.addFont(rootBundle.load(font['asset'] as String));
      }
      await loader.load();
    }
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('Text aus PDF', () {
    test('Zeilen eines Skripts werden zu Absätzen', () {
      expect(
        toParagraphs(
          'Eine Funktion heißt stetig, wenn kleine Ände-\r\n'
          'rungen des Arguments nur zu kleinen Änderungen\r\n'
          'des Funktionswerts führen.\r\n'
          'Jede differenzierbare Funktion ist stetig, die\r\n'
          'Umkehrung gilt nicht.',
        ),
        [
          'Eine Funktion heißt stetig, wenn kleine Änderungen des Arguments '
              'nur zu kleinen Änderungen des Funktionswerts führen.',
          'Jede differenzierbare Funktion ist stetig, die Umkehrung gilt '
              'nicht.',
        ],
      );
    });

    test('Folien behalten ihre Punkte', () {
      expect(
        toParagraphs(
          'Agenda\n• Grundlagen der Kostenrechnung\nund ihre Begriffe\n'
          '• Deckungsbeitrag\n1. Übung\n\nFragen',
        ),
        [
          'Agenda',
          '• Grundlagen der Kostenrechnung und ihre Begriffe',
          '• Deckungsbeitrag',
          '1. Übung',
          'Fragen',
        ],
      );
      expect(toParagraphs(' \n\n'), isEmpty);
    });

    test('ein ergänzender Bindestrich bleibt', () {
      expect(
        toParagraphs(
          'Sie betrachten hier die gesamten Einkaufs-\n'
          'und Verkaufspreise der letzten drei Jahre\n'
          'im Vergleich.',
        ).single,
        contains('Einkaufs- und Verkaufspreise'),
      );
    });
  });

  group('Schnellnotiz', () {
    final paper = quickPaper(true);

    test('steht auf den Linien und geht auf weiteren Blättern weiter', () {
      final text = [for (var i = 0; i < 400; i++) 'Wort$i'].join(' ');
      final pages = buildQuickPages(text, 'Heute', paper);
      expect(pages.length, greaterThan(1));
      final lines = WritingLines.ofPaper(paper)!;
      final parts = <String>[];
      for (final page in pages) {
        final element = page.content.whereType<TextElement>().last;
        parts.add(element.area.paragraph.text);
        expect(element.extra[kLineSpacingKey], lines.spacing);
        expect(element.position.x, greaterThan(lines.left!));
        expect(element.position.y, greaterThan(0));
      }
      // Nothing is lost between two sheets and no word is cut.
      expect(parts.join(' '), text);
      expect(buildQuickPages('Kurz', 'Heute', paper), hasLength(1));
    });

    test('sammelt sich in einem Notizbuch', () async {
      final system = _Books();
      Future<({String path, String page})> add(String text) => addPagesTo(
        system,
        buildQuickPages(text, 'Heute', paper),
        note: quickNote,
        paper: paper,
        nameOf: (_) => 'Heute',
      );
      final first = await add('Eins');
      final second = await add('Zwei');
      expect(second.path, first.path);
      expect(second.page, isNot(first.page));
      final file = await system.getAsset(first.path);
      final note = (file! as FileSystemFile<NoteFile>).data!.load()!;
      expect(note.getPages(), hasLength(2));
      expect(typedText(note).map((e) => e.$2).join(), contains('Zwei'));
      expect(note.resolvePageId(second.page), second.page);
    });

    testWidgets('geht nicht verloren, wenn das Ablegen scheitert', (
      tester,
    ) async {
      final saved = <(String, PagesTarget)>[];
      var works = false;
      final page = QuickNotePage(
        paths: const ['Uni/Mathe.bfly'],
        onSave: (text, target) async {
          if (!works) throw StateError('voll');
          saved.add((text, target));
        },
      );
      await _show(
        tester,
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () =>
                  Navigator.of(context)
                      .push(MaterialPageRoute<void>(builder: (_) => page)),
              child: const Text('auf'),
            ),
          ),
        ),
      );
      Future<void> open() async {
        await tester.tap(find.text('auf'));
        await tester.pumpAndSettle();
      }

      await open();
      await tester.enterText(find.byType(TextField), 'Milch');
      await tester.pump();
      await tester.tap(find.text('Ablegen'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Dein Text ist noch da'), findsOneWidget);
      // Somebody goes away and comes back later.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await open();
      expect(find.text('Milch'), findsOneWidget);
      works = true;
      await tester.tap(find.text('Ablegen'));
      await tester.pumpAndSettle();
      expect(saved.single.$1, 'Milch');
      expect(saved.single.$2.name, quickNote);
      await open();
      expect(find.text('Milch'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('Lernen', () {
    test('der Ausschnitt zeigt vor allem, was davor steht', () {
      const row = Rect.fromLTWH(0, 100, 1120, 300);
      final part = readablePart(row, const Rect.fromLTWH(700, 200, 200, 40));
      expect(part.width, 820);
      expect(part.right, 940);
      final edge = readablePart(row, const Rect.fromLTWH(10, 200, 200, 40));
      expect(edge.left, 0);
      final long = readablePart(row, const Rect.fromLTWH(50, 200, 900, 40));
      expect(long.left, lessThanOrEqualTo(50));
      expect(long.right, greaterThanOrEqualTo(950));
    });

    testWidgets('ohne das Notizbuch zu öffnen, mit dem Daumen', (tester) async {
      final system = buildMockDocumentFileSystem();
      await tester.runAsync(
        () => system.createFile('Mathe.bfly', _note().toFile()),
      );
      late BuildContext context;
      await _show(
        tester,
        Builder(
          builder: (inner) {
            context = inner;
            return const Scaffold();
          },
        ),
      );
      final done = learnNotes(context, system, [
        (path: 'Mathe.bfly', name: 'Mathe'),
      ]);
      await _settle(tester);
      expect(tester.takeException(), isNull);
      expect(find.text('1 von 2'), findsOneWidget);
      await _picture(tester, 'handy-karte-frage');
      // Before the answer is seen nothing can be pushed aside.
      await tester.drag(find.byType(Flip), const Offset(250, 0));
      await _settle(tester);
      expect(find.text('1 von 2'), findsOneWidget);
      await tester.tap(find.text('Antwort zeigen'));
      await _settle(tester);
      await _picture(tester, 'handy-karte-antwort');
      final finger = await tester.startGesture(
        tester.getCenter(find.byType(Flip)),
      );
      await finger.moveBy(const Offset(40, 0));
      await finger.moveBy(const Offset(110, 0));
      await tester.pump();
      await _picture(tester, 'handy-karte-wischen');
      await finger.up();
      await _settle(tester);
      expect(find.text('2 von 2'), findsOneWidget);
      await tester.tap(find.byTooltip('Schließen'));
      await _settle(tester);
      await tester.runAsync(() => done);
      final extra = await tester.runAsync(() async {
        final file = await system.getAsset('Mathe.bfly');
        return (file! as FileSystemFile<NoteFile>).data!
            .load()!
            .getInfo()!
            .extra;
      });
      final today = dayNumber(DateTime.now());
      final learned = storedCards(extra!)['sinus']!;
      expect((learned['n'], learned['d']), (1, today + 2));
      expect(learned['k'], isNotNull);
      expect(storedCards(extra)['log'], {'n': 0, 'd': today});
      expect(tester.takeException(), isNull);
    });

    test('behält, was inzwischen ein anderes Gerät gelernt hat', () {
      final now = _note().setInfo(
        const DocumentInfo(
          extra: {
            'anderes': 1,
            flashcardsKey: {
              'sinus': {'n': 3, 'd': 50},
              'neu': {'n': 0, 'd': 9},
            },
          },
        ),
      );
      final result = withLearned(
        now,
        {
          'sinus': {'n': 0, 'd': 9},
          'log': {'n': 0, 'd': 9},
        },
        {
          'log': {'n': 1, 'd': 10},
        },
      ).getInfo()!.extra;
      expect(result['anderes'], 1);
      expect(storedCards(result), {
        'sinus': {'n': 3, 'd': 50},
        'neu': {'n': 0, 'd': 9},
        'log': {'n': 1, 'd': 10},
      });
    });

    testWidgets('alle fälligen auf einmal', (tester) async {
      final today = DateTime(2026, 12, 28), day = dayNumber(today);
      List<String>? asked;
      await _show(
        tester,
        Scaffold(
          body: LearnView(
            today: today,
            onLearn: (paths) => asked = paths,
            notes: Future.value([
              LearnedNote('Uni/Statistik.bfly', [day - 1, day, day + 3]),
              LearnedNote('Recht.bfly', [day + 2, day + 3]),
              LearnedNote('Datenbanken.bfly', [
                for (var i = 0; i < 9; i++) day,
              ]),
            ]),
          ),
        ),
      );
      expect(find.text('11 Karten für heute'), findsOneWidget);
      await _picture(tester, 'handy-lernen');
      await tester.tap(find.text('Jetzt lernen'));
      expect(asked, ['Datenbanken.bfly', 'Uni/Statistik.bfly']);
    });
  });

  testWidgets('ein Notizbuch lässt sich als Text lesen', (tester) async {
    final paper = quickPaper(false);
    var note = NoteData(Archive())
        .setMetadata(FileMetadata(type: NoteFileType.document, name: 'Skript'));
    for (final (index, text) in const [
      'Deckungsbeitrag\n\nDer Deckungsbeitrag ist die Differenz aus Erlösen '
          'und variablen Kosten. Er zeigt, wie viel ein Produkt zur Deckung '
          'der fixen Kosten beiträgt.\n\nIst er negativ, lohnt sich das '
          'Produkt auch kurzfristig nicht.',
      'Zweite Seite',
    ].indexed) {
      (note, _) = note.addPage(
        buildQuickPages(text, 'x', paper).first,
        'Seite ${index + 1}',
      );
    }
    String? opened;
    await _show(
      tester,
      ReaderPage(
        note: note,
        title: 'Kostenrechnung',
        onOpen: (id) => opened = id,
      ),
    );
    expect(find.textContaining('Differenz aus Erlösen'), findsOneWidget);
    await _picture(tester, 'handy-lesen');
    await tester.tap(find.byTooltip('Schrift größer'));
    await _settle(tester);
    expect(
      (await SharedPreferences.getInstance()).getDouble(ReaderPage.sizeKey),
      20,
    );
    // On Android selecting text must not take the swipe.
    await tester.fling(find.byType(PageView), const Offset(-300, 0), 1200);
    await _settle(tester);
    expect(find.text('2 von 2'), findsOneWidget);
    await tester.tap(find.byTooltip('Diese Seite öffnen'));
    expect(opened, note.getPages(true)[1]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Bild der Schnellnotiz', (tester) async {
    await tester.runAsync(() async {
      final page = buildQuickPages(
        'Prof. sagt: Kapitel 4 kommt sicher dran, Kapitel 6 nur die '
            'Definitionen.\n\nÜbungsblatt bis Freitag, Gruppe mit Lena '
            'abklären.',
        '28.12.2026, 15.20',
        quickPaper(true),
      ).first;
      final note = NoteData(Archive());
      final image = await drawPage(note, page, scaleFor: (_) => 1);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      expect(bytes!.lengthInBytes, greaterThan(1000));
      if (Platform.environment['BILDER'] case final folder?) {
        File('$folder/handy-notizblatt.png')
            .writeAsBytesSync(bytes.buffer.asUint8List());
      }
      image.dispose();
    });
  });
}

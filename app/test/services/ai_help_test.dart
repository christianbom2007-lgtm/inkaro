import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly/cubits/editor_controller.dart';
import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/cubits/transform.dart';
import 'package:butterfly/dialogs/ai_help.dart';
import 'package:butterfly/helpers/rect.dart';
import 'package:butterfly/models/ai_answer.dart';
import 'package:butterfly/models/flashcards.dart';
import 'package:butterfly/models/paper.dart';
import 'package:butterfly/models/viewport.dart';
import 'package:butterfly/renderers/renderer.dart';
import 'package:butterfly/services/ai_marks.dart';
import 'package:butterfly/services/ai_pages.dart';
import 'package:butterfly/services/convert/model.dart';
import 'package:butterfly/services/convert/typeset.dart';
import 'package:butterfly/services/note_export.dart';
import 'package:butterfly/services/readable_text.dart';
import 'package:butterfly/theme.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lw_file_system/lw_file_system.dart';
import 'package:material_leap/material_leap.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pdfrx/pdfrx.dart';

import '../helpers/mocks.dart';

const _first =
    'Vorräte sind Vermögensgegenstände, die zum Verbrauch oder zum Verkauf '
    'bestimmt sind. Sie gehören zum Umlaufvermögen und werden höchstens mit '
    'den Anschaffungs- oder Herstellungskosten bewertet.';
const _second =
    'Das strenge Niederstwertprinzip verlangt eine Abschreibung, sobald der '
    'Börsen- oder Marktpreis am Abschlussstichtag niedriger ist.';

const _answer = '''
```
# MARKIERUNGEN
- Seite 1: "Sie gehören zum Umlaufvermögen und werden höchstens mit den Anschaffungs- oder Herstellungskosten bewertet."
- Seite 1: "Das strenge Niederstwertprinzip verlangt eine Abschreibung"
- Seite 2: "Der Lifo gilt weiter"
- Seite 2: "Dieser Satz steht nirgends im Skript."

# LERNZETTEL
# Bewertung von Vorräten
Vorräte gehören zum **Umlaufvermögen**. Sie stehen höchstens mit den Anschaffungs- oder Herstellungskosten in der Bilanz.
## Strenges Niederstwertprinzip
- Ist der Marktpreis am **Stichtag** niedriger, muss abgeschrieben werden.
- Es gilt nur für das Umlaufvermögen.
  - Im Anlagevermögen gilt das gemilderte Prinzip.
## Verbrauchsfolgen
1. **Fifo:** Was zuerst kam, geht zuerst.
2. **Lifo:** Was zuletzt kam, geht zuerst.
3. Durchschnitt: x = Σ Wert / Σ Menge

# KARTEIKARTEN
F: Womit werden Vorräte höchstens bewertet?
A: Mit den Anschaffungs- oder Herstellungskosten.

F: Was verlangt das strenge Niederstwertprinzip?
A: Eine Abschreibung, sobald der Marktpreis am Stichtag niedriger ist.
- gilt für das Umlaufvermögen

F: Was bedeutet Fifo?
A: Was zuerst ins Lager kam, wird zuerst verbraucht.
```
''';

final _folder = Platform.environment['BILDER'];

Future<void> _save(String name, ui.Image image) async {
  if (_folder case final folder?) {
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    await File('$folder/$name.png').writeAsBytes(data!.buffer.asUint8List());
  }
}

Future<NoteData> _notebook() async {
  const title = 24.0;
  final pdf = await typeset(
    const Pages([
      Para([
        Span('Bewertung von Vorräten', bold: true, size: title),
      ], after: 14),
      Para([Span(_first, size: 14)], after: 10, line: 1.3),
      Para([Span(_second, size: 14)], after: 10, line: 1.3),
    ]),
  );
  var (note, source) = NoteData(Archive())
      .setMetadata(
        const FileMetadata(type: NoteFileType.document, name: 'Rechnungswesen'),
      )
      .importPdf(pdf);
  note = note
      .addPage(
        DocumentPage(
          backgrounds: [Paper.standard.toBackground()],
          areas: [
            const Area(
              name: 'a',
              width: 794,
              height: 1123,
              position: Point(0, 0),
              isInitial: true,
            ),
          ],
          layers: [
            DocumentLayer(
              id: 'l1',
              content: [
                PdfElement(id: 'pdf', source: source, width: 794, height: 1123),
              ],
            ),
          ],
        ),
        'Seite 1',
        addNumber: false,
      )
      .$1;
  final typed = await buildStudySheet(
    AiAnswer.blocksOf('Fifo und **Lifo**. Der Lifo gilt weiter.'),
    Paper.standard,
    note: note,
  );
  return note.addPage(typed.single, 'Seite 2', addNumber: false).$1;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    pdfrxInitialize();
    registerFallbackValue(const AssetLocation(path: 'fallback.bfly'));
    if (_folder == null) return;
    final fonts = jsonDecode(await rootBundle.loadString('FontManifest.json'));
    for (final family in fonts as List) {
      final loader = FontLoader(family['family'] as String);
      for (final font in family['fonts'] as List) {
        loader.addFont(rootBundle.load(font['asset'] as String));
      }
      await loader.load();
    }
  });

  test('findet Zitate im PDF und in Getipptem', () async {
    final note = await _notebook();
    final finder = MarkFinder(note);
    addTearDown(finder.dispose);
    final marks = AiAnswer.parse(_answer).marks;
    final long = (await finder.find(marks[0]))!;
    expect(long.number, 1);
    expect(long.lines.length, greaterThan(1));
    for (final line in long.lines) {
      expect(line.left, greaterThan(60));
      expect(line.right, lessThan(740));
      expect(line.height, inInclusiveRange(8, 40));
    }
    // The strokes cover the whole line.
    for (final (index, stroke) in markerStrokes(long, const []).indexed) {
      final covered = PenRenderer(stroke as PenElement).rect;
      expect(covered.left, closeTo(long.lines[index].left, 6));
      expect(covered.right, closeTo(long.lines[index].right, 6));
    }
    final typed = (await finder.find(marks[2]))!;
    expect(typed.number, 2);
    expect(typed.lines, hasLength(1));
    expect(await finder.find(marks[3]), isNull);
    // A wrong number, other signs and a line break do no harm.
    final other = await finder.find(
      const AiMark(
        2,
        'VORRATE sind Vermögens-\ngegenstände, die … bestimmt sind',
      ),
    );
    expect(other?.number, 1);
    expect(other?.lines, isNotEmpty);
    // Short words are everywhere.
    expect(await finder.find(const AiMark(null, 'sind')), isNull);
    // Not in the middle of a word.
    expect(await finder.find(const AiMark(1, 'mlaufvermögen')), isNull);
  });

  test('lange Lernzettel bleiben auf dem Papier', () async {
    final note = NoteData(Archive());
    final long = [
      for (var i = 0; i < 60; i++) ...[
        '## Abschnitt $i',
        'Wort ' * 60,
        '- Punkt ${'sehr lang ' * 20}',
      ],
      'Riesig ' * 9000,
    ].join('\n');
    for (final paper in [
      Paper.standard,
      const Paper(size: AreaSizePreset.a5, ruling: PaperRuling.blank),
      const Paper(
        size: AreaSizePreset.a4,
        ruling: PaperRuling.lined,
        spacing: 9,
      ),
    ]) {
      final pages = await buildStudySheet(
        AiAnswer.blocksOf(long),
        paper,
        note: note,
      );
      expect(pages.length, greaterThan(3), reason: paper.name);
      final transform = TransformCubit(1);
      for (final page in [pages.first, pages[1], pages.last]) {
        final sheet = page.areas.single.rect;
        final view = await CameraViewport.build(
          transform,
          note,
          MarkFinder(note).assets,
          page,
        );
        Rect? before;
        for (final renderer in view.unbakedElements) {
          final rect = renderer.rect!;
          expect(sheet.contains(rect.topLeft), isTrue, reason: paper.name);
          expect(rect.bottom, lessThanOrEqualTo(sheet.bottom));
          expect(rect.right, lessThanOrEqualTo(sheet.right));
          if ((renderer.element as TextElement).area.paragraph.text == '•') {
            continue;
          }
          if (before != null) {
            expect(rect.top, greaterThan(before.bottom - 3));
          }
          before = rect;
        }
      }
      await transform.close();
    }
  });

  test('Karten bekommen eine Seite und stehen in der Lernansicht', () async {
    final note = NoteData(Archive());
    final cards = AiAnswer.parse(_answer).cards;
    final built = await buildCardPages(
      cards,
      Paper.standardDark,
      note: note,
      today: 100,
    );
    final filled = note.addPage(built.pages.single, 'Karteikarten').$1;
    final (found, _) = await findCards(filled, {
      flashcardsKey: built.cards,
    }, 100);
    expect(found.map((e) => e.question), cards.map((e) => e.question));
    // The picture of an answer shows no other one.
    for (final (index, card) in found.indexed) {
      for (final other in found.skip(index + 1)) {
        expect(card.rect.inflate(24).overlaps(other.rect.deflate(6)), isFalse);
      }
    }
  });

  test('übernimmt alles in das offene Notizbuch', () async {
    final note = await _notebook();
    final fileSystem = MockButterflyFileSystem();
    final settings = fileSystem.settingsCubit as MockSettingsCubit;
    when(() => settings.state)
        .thenReturn(const ButterflySettings(autosave: false));
    when(() => settings.stream).thenAnswer((_) => const Stream.empty());
    when(() => settings.addRecentHistory(any())).thenAnswer((_) async {});
    final editor = EditorController(
      settings,
      TransformCubit(1),
      CameraViewport.unbaked(),
    );
    final window = WindowCubit(fullScreen: false);
    // The second page is open, the marks belong to both.
    final open = note.getPages(true).last;
    final bloc = DocumentBloc(
      fileSystem,
      editor,
      window,
      note,
      const AssetLocation(path: 'test.bfly'),
      null,
      note.getPage(open),
      open,
    );
    addTearDown(() async {
      await bloc.close();
      await editor.close();
      await window.close();
    });

    final answer = AiAnswer.parse(_answer);
    final finder = MarkFinder(note);
    addTearDown(finder.dispose);
    final cards = await buildCardPages(
      answer.cards,
      Paper.standard,
      note: note,
      today: 100,
    );
    await takeOver(
      bloc,
      AiResult(
        marks: [for (final mark in answer.marks) ?await finder.find(mark)],
        sheets: await buildStudySheet(answer.sheet, Paper.standard, note: note),
        cardPages: cards.pages,
        cards: cards.cards,
      ),
    );
    await pumpEventQueue();
    final state = bloc.state as DocumentLoadSuccess;
    final saved = await state.saveData();
    expect(
      [for (final page in saved.getPagesWithNames()) page.$1],
      ['Seite 1', 'Seite 2', 'Lernzettel', 'Karteikarten'],
    );
    expect(storedCards(state.info.extra), hasLength(3));
    int strokes(int page) => saved
        .getPage(saved.getPages(true)[page])!
        .content
        .whereType<PenElement>()
        .where((e) => PenRenderer(e).isHighlighter)
        .length;
    expect(strokes(0), greaterThan(2));
    expect(strokes(1), 1);

    final text = await notebookMarkdown(saved, 'Rechnungswesen');
    expect(text, isNot(contains('Handschrift')));
    final one = await notebookMarkdown(saved, 'R', only: (i) => i == 1);
    expect(one, contains('## Seite 2'));
    expect(one, isNot(contains('## Seite 1')));

    for (final (index, id) in saved.getPages(true).indexed) {
      final image = await drawPage(
        saved,
        saved.getPage(id)!,
        scaleFor: (_) => 1.2,
      );
      await _save('seite${index + 1}', image);
      image.dispose();
    }
  });

  for (final (name, size, dark) in [
    ('tablet', const Size(1280, 800), true),
    ('handy', const Size(400, 780), false),
  ]) {
    testWidgets('das Fenster vom Prompt bis zur Vorschau, $name', (
      tester,
    ) async {
      tester.view
        ..physicalSize = size * 2
        ..devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final note = (await tester.runAsync(_notebook))!;
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
          }
          return call.method == 'Clipboard.getData' ? {'text': _answer} : null;
        },
      );
      AiResult? result;
      final key = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: getThemeData('', dark),
            localizationsDelegates: const [LeapLocalizations.delegate],
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () async => result = await showDialog<AiResult>(
                    context: context,
                    builder: (_) => AiHelpDialog(
                      note: note,
                      title: 'Rechnungswesen',
                      page: 0,
                      paperPage: note.getPage(note.getPages(true).last)!,
                      known: {sameQuestion('Was bedeutet Fifo?')},
                      onPdf: () async {},
                    ),
                  ),
                  child: const Text('Los'),
                ),
              ),
            ),
          ),
        ),
      );
      Future<void> picture(String step) async {
        expect(tester.takeException(), isNull);
        if (_folder == null) return;
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        await tester.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 2);
          await _save('$name-$step', image);
          image.dispose();
        });
      }

      Future<void> until(Finder finder) async {
        for (var i = 0; i < 100 && finder.evaluate().isEmpty; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump(const Duration(milliseconds: 50));
        }
        await tester.pumpAndSettle();
        expect(finder, findsWidgets);
      }

      await tester.tap(find.text('Los'));
      await tester.pumpAndSettle();
      await picture('1-prompt');
      await tester.tap(find.text('Prompt kopieren'));
      await until(find.text('Einfügen'));
      expect(copied, contains('Das strenge Niederstwertprinzip'));
      await tester.tap(find.text('Einfügen'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Erkannt: 4 Stellen'), findsOneWidget);
      await picture('2-antwort');
      await tester.tap(find.text('Vorschau'));
      await until(find.text('Übernehmen'));
      await picture('3-vorschau');
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -2000));
      await tester.pumpAndSettle();
      expect(find.text('Diese Frage gibt es schon.'), findsOneWidget);
      await picture('4-vorschau');
      await tester.tap(find.text('Übernehmen'));
      for (var i = 0; i < 100 && result == null; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();
      expect(result?.marks, hasLength(3));
      expect(result?.sheets, isNotEmpty);
      // The question that is there already was left out.
      expect(result?.cards, hasLength(2));
      expect(result?.summary, '3 Markierungen, Lernzettel, 2 Karteikarten');
    });
  }
}

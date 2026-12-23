import 'dart:io';
import 'dart:math' show Point;
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:butterfly/dialogs/terms.dart';
import 'package:butterfly/services/day_page.dart';
import 'package:butterfly/services/note_export.dart';
import 'package:butterfly/services/terms.dart';
import 'package:butterfly/views/note_links.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:dart_leap/dart_leap.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

PadElement _written(String text, {String? term}) {
  final element = writeOnPage(
    text,
    20,
    40,
    16,
    const SRGBColor(0xFF1F2126),
    width: 120,
  );
  return element.copyWith(extra: {termKey: ?term});
}

NoteData _note(List<PadElement> elements) => NoteData(Archive())
    .setMetadata(FileMetadata(type: NoteFileType.document, name: 'DB'))
    .setPage(
      DocumentPage(
        layers: [DocumentLayer(id: 'e', content: elements)],
      ),
      'Seite 1',
      0,
    )
    .$1;

void main() {
  final note = _note([
    _written('Primärschlüssel: eindeutig je Zeile', term: 'Primär "schlüssel"'),
    createNoteLink(
      'Uni/BWL.bfly',
      const Point(10, 10),
      dark: false,
      term: 'Deckungsbeitrag',
    ),
    createNoteLink('Uni/BWL.bfly', const Point(10, 60), dark: false),
  ]);

  test('Begriffe und Verweise werden ohne die Striche gefunden', () {
    final found = termsIn(note, 'Uni/DB.bfly');
    expect(found.meanings.single.term, 'Primär "schlüssel"');
    expect(found.meanings.single.note, 'DB');
    expect(found.meanings.single.pageName, 'Seite 1');
    expect(found.links.single.term, 'Deckungsbeitrag');
    expect(cleanTerm('  a#b | [c]\n'), 'a b c');
    expect(sameTerm('Primär  Schlüssel', 'primär schlüssel'), isTrue);
  });

  test('In Obsidian sind es Überschriften und echte Links', () {
    final (_, text) = typedText(note).single;
    expect(text, contains('### Primär "schlüssel"\n\nPrimärschlüssel: '));
    expect(
      text,
      contains('[[Inkaro/Uni/BWL#Deckungsbeitrag|Deckungsbeitrag]]'),
    );
    expect(text, contains('[[Inkaro/Uni/BWL|BWL]]'));
  });

  testWidgets('Die Erklärung erscheint, ohne die Seite zu verlassen', (
    tester,
  ) async {
    Future<void> shoot(String name) async {
      final folder = Platform.environment['BILDER'];
      if (folder == null) return;
      await tester.runAsync(() async {
        final image = await tester
            .renderObject<RenderRepaintBoundary>(find.byKey(const Key('bild')))
            .toImage();
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        File('$folder/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
      });
    }

    final image = (await tester.runAsync(
      () => drawPage(
        note,
        note.getPage(note.getPages(true).single)!,
        around: (e) => termOf(e) != null,
        scaleFor: (_) => 2,
      ),
    ))!;
    // Only the explanation and a little around it, not the whole page.
    expect(image.height, lessThan(300));
    final found = termsIn(note, 'Uni/DB.bfly');
    Object? result;
    await tester.pumpWidget(
      RepaintBoundary(
        key: const Key('bild'),
        child: MaterialApp(
          theme: ThemeData.dark(),
          home: Builder(
            builder: (context) => Column(
              children: [
                TextButton(
                  onPressed: () async => result = await showDialog<TermPlace>(
                    context: context,
                    builder: (_) => TermDialog(
                      term: 'Primärschlüssel',
                      found: Future.value((
                        TermView(found.meanings.single, image),
                        found.links,
                      )),
                    ),
                  ),
                  child: const Text('Begriff'),
                ),
                TextButton(
                  onPressed: () async => result = await showLinkDialog(
                    context,
                    notes: ['Uni/BWL.bfly', 'Statistik.bfly'],
                    terms: Future.value(found),
                  ),
                  child: const Text('Link'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Begriff'));
    await tester.pumpAndSettle();
    expect(find.text('Kommt auch vor in'), findsOneWidget);
    await shoot('begriff');
    await tester.tap(find.text('Zur Stelle'));
    await tester.pumpAndSettle();
    expect((result as TermPlace?)?.path, 'Uni/DB.bfly');

    await tester.tap(find.text('Link'));
    await tester.pumpAndSettle();
    await shoot('link');
    await tester.enterText(find.byType(TextField), 'schl');
    await tester.pumpAndSettle();
    expect(find.text('Statistik'), findsNothing);
    await tester.tap(find.text('Primär "schlüssel"'));
    await tester.pumpAndSettle();
    expect(result, (path: 'Uni/DB.bfly', term: 'Primär "schlüssel"'));
    expect(tester.takeException(), isNull);
  });
}

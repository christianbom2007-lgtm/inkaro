import 'dart:math';

import 'package:archive/archive.dart';
import 'package:butterfly/services/readable_text.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('typed text is there, handwriting points to the PDF', () async {
    DocumentPage page(List<PadElement> content) => DocumentPage(
      layers: [DocumentLayer(id: 'a', content: content)],
    );
    var note = NoteData(Archive());
    note = note
        .addPage(page([MarkdownElement(text: 'Eine **Ableitung**')]), 'a')
        .$1;
    note = note
        .addPage(
          page([
            PenElement(points: [PathPoint.fromPoint(Point(1, 1))]),
          ]),
          'b',
        )
        .$1;
    note = note.addPage(page([]), 'c').$1;
    final text = await notebookMarkdown(note, 'Mathe\nTeil 1');
    expect(text, startsWith('---\n'));
    expect(text, contains('# Mathe Teil 1'));
    expect(text, contains('Eine **Ableitung**'));
    expect(text, contains('*Handschrift: siehe Seite 2 der PDF-Datei'));
    expect(text, contains('*Leere Seite.*'));
    expect('## Seite'.allMatches(text), hasLength(3));
  });
}

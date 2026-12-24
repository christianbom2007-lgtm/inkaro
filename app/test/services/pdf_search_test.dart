import 'dart:math';

import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly/services/asset.dart';
import 'package:butterfly/services/pdf_search.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pdfrx/pdfrx.dart';

class _Assets extends Mock implements AssetService {}

class _State extends Mock implements DocumentLoadSuccess {}

class _Document extends Mock implements PdfDocument {}

class _Page extends Mock implements PdfPage {}

void main() {
  test('finds words in imported PDFs and where they stand', () async {
    final note = NoteData(Archive()), assets = _Assets(), state = _State();
    final document = _Document();
    var read = 0;
    _Page page(String text) {
      final page = _Page();
      when(() => page.width).thenReturn(100);
      when(() => page.height).thenReturn(200);
      when(page.loadText).thenAnswer((_) async {
        read++;
        return PdfPageRawText(text, [
          for (var i = 0; i < text.length; i++)
            PdfRect(10.0 + i, 150, 11.0 + i, 140),
        ]);
      });
      return page;
    }

    final pages = [
      page('Die Ableitung'),
      page('Nichts'),
      page('die\nableitung'),
    ];
    when(() => document.pages).thenReturn(pages);
    when(() => state.assetService).thenReturn(assets);
    when(() => state.data).thenReturn(note);
    when(() => assets.getPdfDocument('a', note))
        .thenAnswer((_) async => document);
    final sheets = [
      for (final i in [0, 1, 2])
        (
          'Seite $i',
          PdfElement(
            source: 'a',
            page: i,
            width: 200,
            height: 400,
            position: const Point(1000, 0),
          ),
        ),
    ];
    final search = PdfSearch();
    final found = await search.find(state, sheets, 'Die  ABLEITUNG').toList();
    expect(found.map((e) => e.page), ['Seite 0', 'Seite 2']);
    expect(found.first.position, const Point(1020, 100));

    read = 0;
    final again = await search.find(state, sheets, 'leit').toList();
    expect(again, hasLength(2));
    // Only to find the place, not to search again.
    expect(read, 2);
    expect(await search.find(state, sheets, '(').toList(), isEmpty);
  });
}

import 'dart:math';

import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:pdfrx/pdfrx.dart';

/// Finds [query] in any case and across the end of a line.
RegExp searchPattern(String query) => RegExp(
  query.trim().split(RegExp(r'\s+')).map(RegExp.escape).join(r'\s+'),
  caseSensitive: false,
);

/// Searches the text of imported PDFs. What was read once is kept, so the next
/// letter of the query is answered at once.
class PdfSearch {
  final _texts = <(String, int), String>{};

  Future<PdfPage?> _page(DocumentLoaded state, PdfElement element) async {
    final document = await state.assetService.getPdfDocument(
      element.source,
      state.data,
    );
    return document?.pages.elementAtOrNull(element.page);
  }

  /// At most one hit for each sheet, in the order of [sheets].
  Stream<ElementResult> find(
    DocumentLoaded state,
    List<(String, PdfElement)> sheets,
    String query,
  ) async* {
    final pattern = searchPattern(query);
    for (final (pageName, element) in sheets) {
      final key = (element.source, element.page);
      final text = _texts[key] ??=
          (await (await _page(state, element))?.loadText())?.fullText ?? '';
      final match = pattern.firstMatch(text);
      if (match == null) continue;
      yield ElementResult(
        text,
        pageName,
        await _placeOf(state, element, match.start),
        element,
      );
    }
  }

  Future<Point<double>> _placeOf(
    DocumentLoaded state,
    PdfElement element,
    int index,
  ) async {
    final page = await _page(state, element);
    final rect = (await page?.loadText())?.charRects.elementAtOrNull(index);
    if (page == null || rect == null) return element.position;
    return element.position +
        Point(
          rect.left / page.width * element.width,
          (1 - rect.top / page.height) * element.height,
        );
  }
}

import 'dart:math';

import 'package:butterfly/models/paper.dart';
import 'package:butterfly/models/writing_lines.dart';
import 'package:butterfly/services/day_page.dart';
import 'package:butterfly/visualizer/text.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:butterfly_api/butterfly_text.dart' as txt;
import 'package:flutter/painting.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:lw_file_system/lw_file_system.dart';

/// Where quick notes go if nobody chose another notebook.
const quickNote = 'Schnellnotizen';

/// Where the text waits until it is saved, so that a call does not cost it.
const quickDraftKey = 'schnellnotiz_entwurf';

/// Small enough to be read on a phone without zooming.
Paper quickPaper(bool dark) => Paper(
  size: AreaSizePreset.a5,
  ruling: PaperRuling.lined,
  spacing: 9,
  marginLeft: 20,
  marginRight: 20,
  dark: dark,
);

String quickName(DateTime time) => DateFormat('dd.MM.yyyy, HH.mm').format(time);

const _size = 20.0;

/// The text on as many sheets as it needs, each row on a line of the paper.
List<DocumentPage> buildQuickPages(String value, String name, Paper paper) {
  final lines = WritingLines.ofPaper(paper)!;
  final (:ink, :soft, accent: _) = inksFor(paper);
  final left = lines.startAt(lines.left!);
  final width = lines.widthFrom(left)!;
  final rows = ((lines.end - lines.start) / lines.spacing).floor();
  final property = txt.DefinedSpanProperty(size: _size, color: ink);
  // The same layout as the page itself draws later.
  final painter = TextPainter(
    textDirection: TextDirection.ltr,
    strutStyle: StrutStyle(
      fontFamily: property.getFontFamily(),
      fontSize: lines.spacing,
      height: 1,
      forceStrutHeight: true,
    ),
  );
  void layout(String part) {
    painter
      ..text = TextSpan(text: part, style: property.toFlutter())
      ..layout(maxWidth: width);
  }

  final pages = <DocumentPage>[];
  var rest = value.trim();
  try {
    do {
      layout(rest);
      final metrics = painter.computeLineMetrics();
      var part = rest;
      if (metrics.length > rows) {
        final row = metrics[rows];
        final end = painter
            .getPositionForOffset(Offset(0, row.baseline - row.ascent / 2))
            .offset;
        // Something always moves on, whatever stands there.
        part = rest.substring(0, max(1, end));
      }
      rest = rest.substring(part.length).trimLeft();
      final first = metrics.firstOrNull?.baseline ?? lines.spacing;
      pages.add(
        DocumentPage(
          backgrounds: [paper.toBackground()],
          areas: [paper.toArea(name)],
          layers: [
            DocumentLayer(
              id: createUniqueId(),
              content: [
                if (pages.isEmpty)
                  writeOnPage(
                    name,
                    left / unitsPerMm,
                    8,
                    13,
                    soft,
                    width: width / unitsPerMm,
                  ),
                PadElement.text(
                  id: createUniqueId(),
                  position: Point(
                    left,
                    lines.start +
                        lines.spacing -
                        WritingLines.gap -
                        first * painter.stretch,
                  ),
                  constraint: ElementConstraint(size: width),
                  foreground: ink,
                  extra: {kLineSpacingKey: lines.spacing},
                  area: txt.TextArea(
                    paragraph: txt.TextParagraph(
                      textSpans: [
                        txt.InlineSpan.text(
                          text: part.trimRight(),
                          property: property,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    } while (rest.isNotEmpty);
  } finally {
    painter.dispose();
  }
  return pages;
}

/// Puts [pages] at the end of a notebook: the one at [path], or the one called
/// [note], which is created if there is none. Tells where the first one is.
Future<({String path, String page})> addPagesTo(
  TypedDirectoryFileSystem<NoteFile> system,
  List<DocumentPage> pages, {
  required String note,
  String? path,
  required Paper paper,
  required String Function(int index) nameOf,
}) async {
  String? first;
  final changed = await changeNotebook(
    system,
    note: note,
    path: path,
    paper: paper,
    change: (data) {
      for (final (index, page) in pages.indexed) {
        final (next, id) = data.addPage(page, nameOf(index), addNumber: false);
        data = next;
        first ??= id;
      }
      return data;
    },
  );
  return (path: changed, page: first!);
}

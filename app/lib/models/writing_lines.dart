import 'dart:math';

import 'package:butterfly/models/notes_column.dart';
import 'package:butterfly/models/paper.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:butterfly_api/butterfly_text.dart' as txt;
import 'package:flutter/painting.dart';

/// Key in the extra data of a text that is written on lines. The value is the
/// distance of these lines in units of the page.
const kLineSpacingKey = 'zeilenabstand';

/// The lines of a page that typed text can stand on.
class WritingLines {
  final double start, spacing, end;

  /// Edges between which the text is wrapped.
  final double? left, right;

  const WritingLines({
    required this.start,
    required this.spacing,
    this.end = double.infinity,
    this.left,
    this.right,
  });

  /// Kept with the sheet, so that it still works if its drawing changes.
  List<double> toList() => [start, spacing, end, left ?? 0, right ?? 0];

  /// Letters touch the line instead of covering it.
  static const gap = .5;

  /// Size of text that fits one line well, before the scale of the tool.
  double get fontSize => min(spacing * .8, 24);

  /// The baseline of the row that was tapped.
  double baselineAt(double y) {
    var row = ((y - start) / spacing).ceil();
    // A whiteboard goes on in all directions, a sheet does not.
    if (end.isFinite) {
      row = row.clamp(0, ((end - start) / spacing + 1e-6).floor());
    }
    return start + row * spacing - gap;
  }

  /// Text that begins near the margin begins right at it.
  double startAt(double x) {
    final left = this.left;
    if (left == null) return x;
    final edge = left + 2 * unitsPerMm;
    return x >= left && x < left + 10 * unitsPerMm ? edge : x;
  }

  double? widthFrom(double x) {
    final right = this.right;
    if (right == null) return null;
    final width = right - 2 * unitsPerMm - x;
    return width < 10 * unitsPerMm ? null : width;
  }

  static final _bySource = <String, WritingLines?>{};

  /// With [x] only if there are lines at this place. A PDF beside a column for
  /// notes has none, there text stands exactly where it was put.
  static WritingLines? of(DocumentPage page, {double? x}) {
    if (x != null) {
      final pdf = NotesColumn.of(page)?.$2;
      if (pdf != null && x < pdf) return null;
    }
    for (final background in page.backgrounds.reversed) {
      switch (background) {
        case SvgBackground(:final source, :final extra)
            when extra.containsKey('papier'):
          if (extra['zeilen'] case final List stored
              when stored.length == 5 && stored.every((e) => e is num)) {
            final [start, spacing, end, left, right] = [
              for (final e in stored) (e as num).toDouble(),
            ];
            return WritingLines(
              start: start,
              spacing: spacing,
              end: end,
              left: left,
              right: right,
            );
          }
          // Sheets of older notebooks are recognised by their picture.
          if (_bySource.isEmpty) {
            for (final paper in Paper.all) {
              final own = paper.toBackground() as SvgBackground;
              _bySource[own.source] = ofPaper(paper);
            }
          }
          return _bySource[source];
        case TextureBackground(texture: PatternTexture texture)
            when texture.boxHeight > 0 &&
                texture.boxYCount > 0 &&
                texture.boxYSpace == 0:
          return WritingLines(
            // Dots are drawn as wide stripes, the dots lie between them.
            start: texture.boxYStroke > texture.boxHeight / 2
                ? texture.boxHeight / 2
                : 0,
            spacing: texture.boxHeight,
          );
        default:
      }
    }
    return null;
  }

  static WritingLines? ofPaper(Paper paper) {
    final w = paper.widthMm, h = paper.heightMm;
    final framed = paper.marginLeft != null || paper.marginRight != null;
    final rows = switch (paper.ruling) {
      PaperRuling.squared => (
        framed ? 17.5 : 0.0,
        paper.spacing,
        framed ? h - 17.5 : h,
      ),
      PaperRuling.lined => (framed ? 17.5 : 25.0, paper.spacing, h - 10),
      PaperRuling.dotted => (paper.spacing, paper.spacing, h),
      PaperRuling.millimetre => ((h % 10) / 2, 5.0, h),
      PaperRuling.cornell => (30.0, paper.spacing, h - 55),
      PaperRuling.week => (33.0, 8.0, h - 14),
      PaperRuling.music || PaperRuling.month || PaperRuling.blank => null,
    };
    if (rows == null) return null;
    final (start, spacing, end) = rows;
    return WritingLines(
      start: start * unitsPerMm,
      spacing: spacing * unitsPerMm,
      end: end * unitsPerMm,
      left: (paper.marginLeft ?? 0) * unitsPerMm,
      right: (w - (paper.marginRight ?? 0)) * unitsPerMm,
    );
  }
}

extension ExactLines on TextPainter {
  /// Flutter rounds every line to whole units, which adds up to a millimetre
  /// after some forty lines of 5 mm. This is the factor that brings text on
  /// lines back to their exact distance.
  double get stretch {
    final strut = strutStyle;
    if (strut == null || strut.forceStrutHeight != true) return 1;
    final wanted = textScaler.scale(strut.fontSize!);
    return wanted < 1 ? 1 : wanted / wanted.roundToDouble();
  }

  double get exactHeight => height * stretch;
}

/// How far the lines of [paragraph] are apart so that each one stands on a
/// line of the paper. Most of the text decides, a larger heading in between
/// does not spread all the rest.
double lineHeightFor(
  txt.TextParagraph paragraph,
  double spacing,
  double Function(txt.InlineSpan? span) sizeOf,
) {
  final amounts = <double, int>{};
  for (final span in paragraph.textSpans) {
    if (span.length == 0) continue;
    final size = sizeOf(span);
    amounts[size] = (amounts[size] ?? 0) + span.length;
  }
  final size = amounts.isEmpty
      ? sizeOf(null)
      : amounts.entries.reduce((a, b) => b.value > a.value ? b : a).key;
  return max(1, (size / spacing - .05).ceil()) * spacing;
}

import 'dart:convert';
import 'dart:math';
import 'dart:ui';

import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/models/paper.dart';
import 'package:butterfly_api/butterfly_api.dart';

enum ColumnWidth {
  none('Ohne', 0),
  narrow('Schmal', .45),
  wide('Breit', .75),
  full('Doppelt', 1);

  final String label;

  /// Part of the shorter side of the page, so that slides do not get a column
  /// that is wider than they are high.
  final double part;
  const ColumnWidth(this.label, this.part);
}

/// Room for notes to the right of a PDF page. Both together are one sheet.
class NotesColumn {
  final ColumnWidth width;
  final PaperRuling ruling;

  const NotesColumn({
    this.width = ColumnWidth.wide,
    this.ruling = PaperRuling.squared,
  });

  static const rulings = [
    PaperRuling.squared,
    PaperRuling.lined,
    PaperRuling.dotted,
    PaperRuling.blank,
  ];

  /// Key in the extra data of the paper: how wide the page of the PDF is, and
  /// how the column beside it was chosen.
  static const key = 'spalte';

  static String _widthFlag(ColumnWidth e) => 'pdf_spalte_${e.name}';
  static String _rulingFlag(PaperRuling e) => 'pdf_lineatur_${e.name}';

  /// What was chosen last time.
  factory NotesColumn.last(ButterflySettings settings) => NotesColumn(
    width: ColumnWidth.values.firstWhere(
      (e) => settings.hasFlag(_widthFlag(e)),
      orElse: () => ColumnWidth.wide,
    ),
    ruling: rulings.firstWhere(
      (e) => settings.hasFlag(_rulingFlag(e)),
      orElse: () => PaperRuling.squared,
    ),
  );

  Map<String, bool> get flags => {
    for (final e in ColumnWidth.values) _widthFlag(e): e == width,
    for (final e in rulings) _rulingFlag(e): e == ruling,
  };

  NotesColumn copyWith({ColumnWidth? width, PaperRuling? ruling}) =>
      NotesColumn(width: width ?? this.width, ruling: ruling ?? this.ruling);

  /// The column of a sheet and the width of the PDF page on it.
  static (NotesColumn, double)? of(DocumentPage page) {
    for (final background in page.backgrounds) {
      if (background.extra[key] case [
        final num pdf,
        final String width,
        final String ruling,
      ]) {
        return (
          NotesColumn(
            width: ColumnWidth.values.asNameMap()[width] ?? ColumnWidth.none,
            ruling: PaperRuling.values.asNameMap()[ruling] ?? PaperRuling.blank,
          ),
          pdf.toDouble(),
        );
      }
    }
    return null;
  }

  double get _spacing => ruling == PaperRuling.lined ? 8 : 5;

  /// In whole squares, so that the last one is not cut.
  double unitsFor(Size pdf) {
    if (width == ColumnWidth.none) return 0;
    const square = 5 * unitsPerMm;
    final wanted = width == ColumnWidth.full
        ? pdf.width
        : width.part * min(pdf.width, pdf.height);
    return max(1, (wanted / square).round()) * square;
  }

  Size sizeFor(Size pdf) => Size(pdf.width + unitsFor(pdf), pdf.height);

  Area areaFor(Size pdf, String name) {
    final size = sizeFor(pdf);
    return Area(
      name: name,
      width: size.width,
      height: size.height,
      position: const Point(0, 0),
      isInitial: true,
    );
  }

  Background backgroundFor(Size pdf, {required bool dark}) => _paper(
    sizeFor(pdf),
    from: pdf.width,
    dark: dark,
    extra: {
      key: [pdf.width, width.name, ruling.name],
    },
  );

  /// A sheet of the same size without a PDF, ruled from edge to edge.
  Background emptySheet(Size size, {required bool dark}) =>
      _paper(size, from: 0, dark: dark);

  Background _paper(
    Size size, {
    required double from,
    required bool dark,
    Map<String, dynamic> extra = const {},
  }) {
    String n(double value) => value.toStringAsFixed(2);
    final w = size.width, h = size.height, step = _spacing * unitsPerMm;
    final line = dark ? '#454a54' : '#c7ccd6';
    final svg = StringBuffer(
      '<svg xmlns="http://www.w3.org/2000/svg" width="${n(w)}" '
      'height="${n(h)}" viewBox="0 0 ${n(w)} ${n(h)}">'
      '<rect width="${n(w)}" height="${n(h)}" '
      'fill="${dark ? '#1f2126' : '#ffffff'}"/>',
    );
    final first = ruling == PaperRuling.lined ? 2 * step : step;
    final hasLines = ruling != PaperRuling.blank && w - from > 1;
    if (hasLines) {
      final path = StringBuffer();
      if (ruling == PaperRuling.dotted) {
        for (var y = step; y < h; y += step) {
          for (var x = from + step; x < w - 1; x += step) {
            path.write('M${n(x - .8)} ${n(y - .8)}h1.6v1.6h-1.6z');
          }
        }
        svg.write('<path fill="${dark ? '#6b7280' : '#8d96a6'}" d="$path"/>');
      } else {
        for (var y = first; y < h; y += step) {
          path.write('M${n(from)} ${n(y)}H${n(w)}');
        }
        if (ruling == PaperRuling.squared) {
          for (var x = from + step; x < w - 1; x += step) {
            path.write('M${n(x)} 0V${n(h)}');
          }
        }
        svg.write(
          '<path fill="none" stroke="$line" stroke-width=".45" d="$path"/>',
        );
      }
    }
    if (from > 0 && w - from > 1) {
      svg.write(
        '<path fill="none" stroke="${dark ? '#c75c5c' : '#d97373'}" '
        'stroke-width=".8" d="M${n(from)} 0V${n(h)}"/>',
      );
    }
    svg.write('</svg>');
    return Background.svg(
      source: UriData.fromBytes(
        utf8.encode(svg.toString()),
        mimeType: 'image/svg+xml',
      ).toString(),
      width: w,
      height: h,
      extra: {
        'papier': dark ? 'dunkel' : 'hell',
        if (hasLines) 'zeilen': [first, step, h, from, w],
        ...extra,
      },
    );
  }
}

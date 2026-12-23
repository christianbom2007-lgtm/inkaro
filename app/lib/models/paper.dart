import 'dart:convert';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:butterfly/models/writing_lines.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:dart_leap/dart_leap.dart';
import 'package:flutter_svg/flutter_svg.dart';

const unitsPerMm = 96 / 25.4;

enum PaperRuling {
  squared('kariert'),
  lined('liniert'),
  dotted('gepunktet'),
  millimetre('Millimeterpapier'),
  cornell('Cornell'),
  music('Notenlinien'),
  week('Wochenplan'),
  blank('blanko');

  final String label;
  const PaperRuling(this.label);
}

/// A sheet of paper with real dimensions. Drawn as vectors, so it stays sharp
/// at every zoom and in every export.
class Paper {
  final AreaSizePreset size;
  final bool landscape, dark;
  final PaperRuling ruling;

  /// Distance of the lines in millimetres.
  final double spacing;

  /// Red margin lines, in millimetres from the left and right edge.
  final double? marginLeft, marginRight;

  const Paper({
    this.size = AreaSizePreset.a3,
    this.landscape = false,
    this.dark = false,
    this.ruling = PaperRuling.squared,
    this.spacing = 5,
    this.marginLeft,
    this.marginRight,
  });

  /// The person's own sheet: A3, 5 mm squares, a red margin of 26 mm on both
  /// sides and 17.5 mm of space above and below. Same values as in their PDF.
  static const standard = Paper(marginLeft: 26, marginRight: 26);
  static const standardDark = Paper(
    marginLeft: 26,
    marginRight: 26,
    dark: true,
  );

  static List<Paper> get all => [
    for (final dark in [false, true]) ...[
      dark ? standardDark : standard,
      Paper(dark: dark),
      Paper(dark: dark, landscape: true, marginLeft: 26, marginRight: 26),
      Paper(dark: dark, landscape: true),
      Paper(
        dark: dark,
        ruling: PaperRuling.lined,
        spacing: 9,
        marginLeft: 26,
        marginRight: 26,
      ),
      Paper(dark: dark, ruling: PaperRuling.dotted),
      Paper(dark: dark, ruling: PaperRuling.millimetre, spacing: 1),
      Paper(dark: dark, ruling: PaperRuling.week, landscape: true),
      Paper(dark: dark, ruling: PaperRuling.blank),
      for (final size in [AreaSizePreset.a4, AreaSizePreset.a5]) ...[
        Paper(dark: dark, size: size, marginLeft: 20, marginRight: 20),
        Paper(dark: dark, size: size),
        Paper(
          dark: dark,
          size: size,
          ruling: PaperRuling.lined,
          spacing: 9,
          marginLeft: 20,
          marginRight: 20,
        ),
        Paper(dark: dark, size: size, ruling: PaperRuling.dotted),
        Paper(dark: dark, size: size, ruling: PaperRuling.blank),
      ],
      Paper(
        dark: dark,
        size: AreaSizePreset.a4,
        ruling: PaperRuling.cornell,
        spacing: 8,
      ),
      Paper(dark: dark, size: AreaSizePreset.a4, ruling: PaperRuling.music),
      Paper(
        dark: dark,
        size: AreaSizePreset.a4,
        ruling: PaperRuling.week,
        landscape: true,
      ),
    ],
  ];

  double get widthMm => (landscape ? size.height : size.width) / unitsPerMm;
  double get heightMm => (landscape ? size.width : size.height) / unitsPerMm;

  String get name => [
    size.label,
    if (landscape) 'quer',
    ruling.label,
    if (marginLeft != null || marginRight != null) 'mit Rand',
    if (dark) 'dunkel',
  ].join(' ');

  /// The name in a list that is sorted by size and tone already.
  String get shortName => [
    ruling.label,
    if (landscape) 'quer',
    if (marginLeft != null || marginRight != null) 'mit Rand',
  ].join(' ');

  SRGBColor get color => SRGBColor(dark ? 0xFF1F2126 : 0xFFFFFFFF);

  String toSvg() {
    final w = widthMm, h = heightMm;
    // The app draws an SVG in the units of its view box, so these have to be
    // the units of the page.
    final buffer = StringBuffer(
      '<svg xmlns="http://www.w3.org/2000/svg" '
      'width="${_n(w * unitsPerMm)}" height="${_n(h * unitsPerMm)}" '
      'viewBox="0 0 ${_n(w * unitsPerMm)} ${_n(h * unitsPerMm)}">'
      '<g transform="scale($unitsPerMm)">'
      '<rect width="${_n(w)}" height="${_n(h)}" '
      'fill="${dark ? '#1f2126' : '#ffffff'}"/>',
    );
    final line = dark ? '#454a54' : '#c7ccd6';
    final strong = dark ? '#6b7280' : '#8d96a6';
    final red = dark ? '#c75c5c' : '#d97373';
    // One path for all lines of a kind is much faster to draw than many lines.
    void lines(
      Iterable<(double, double, double, double)> all,
      String color,
      double width,
    ) {
      buffer.write(
        '<path fill="none" stroke="$color" stroke-width="$width" d="',
      );
      for (final (x1, y1, x2, y2) in all) {
        buffer.write('M${_n(x1)} ${_n(y1)}L${_n(x2)} ${_n(y2)}');
      }
      buffer.write('"/>');
    }

    Iterable<double> steps(double from, double to, double step) sync* {
      for (var i = 0; from + i * step <= to + 1e-6; i++) {
        yield from + i * step;
      }
    }

    const thin = 0.10583; // 0.3 pt
    const topMargin = 17.5;
    final left = marginLeft ?? 0, right = w - (marginRight ?? 0);
    final framed = marginLeft != null || marginRight != null;
    final top = framed ? topMargin : 0.0;
    final bottom = framed
        ? top + ((h - 2 * top) / spacing + 1e-6).floor() * spacing
        : h;

    switch (ruling) {
      case PaperRuling.squared:
        lines(
          [
            for (final x in steps(left, right, spacing)) (x, top, x, bottom),
            for (final y in steps(top, bottom, spacing)) (left, y, right, y),
          ],
          line,
          thin,
        );
      case PaperRuling.lined:
        lines(
          [
            for (final y in steps(framed ? top : 25, h - 10, spacing))
              (0, y, w, y),
          ],
          line,
          .15,
        );
      case PaperRuling.dotted:
        buffer.write('<path fill="$strong" d="');
        for (final y in steps(spacing, h - spacing / 2, spacing)) {
          for (final x in steps(spacing, w - spacing / 2, spacing)) {
            buffer.write('M${_n(x - .2)} ${_n(y - .2)}h.4v.4h-.4z');
          }
        }
        buffer.write('"/>');
      case PaperRuling.millimetre:
        final x0 = (w % 10) / 2, y0 = (h % 10) / 2;
        lines(
          [
            for (final x in steps(x0, w - x0, 1)) (x, y0, x, h - y0),
            for (final y in steps(y0, h - y0, 1)) (x0, y, w - x0, y),
          ],
          line,
          .05,
        );
        lines(
          [
            for (final x in steps(x0, w - x0, 10)) (x, y0, x, h - y0),
            for (final y in steps(y0, h - y0, 10)) (x0, y, w - x0, y),
          ],
          strong,
          .15,
        );
      case PaperRuling.cornell:
        lines(
          [for (final y in steps(30, h - 55, spacing)) (0, y, w, y)],
          line,
          .15,
        );
        lines(
          [(60, 25, 60, h - 50), (0, 25, w, 25), (0, h - 50, w, h - 50)],
          red,
          .3,
        );
      case PaperRuling.music:
        lines(
          [
            for (final y in steps(20, h - 28, 20))
              for (var i = 0; i < 5; i++) (15, y + i * 2, w - 15, y + i * 2),
          ],
          strong,
          .15,
        );
      case PaperRuling.week:
        final column = (w - 20) / 7;
        lines(
          [
            for (var i = 0; i <= 7; i++)
              (10 + i * column, 15, 10 + i * column, h - 10),
            (10, 15, w - 10, 15),
            (10, 25, w - 10, 25),
            (10, h - 10, w - 10, h - 10),
          ],
          strong,
          .3,
        );
        lines(
          [for (final y in steps(33, h - 14, 8)) (10, y, w - 10, y)],
          line,
          .12,
        );
        final names = ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'];
        for (final (i, name) in names.indexed) {
          buffer.write(
            '<text x="${_n(10 + (i + .5) * column)}" y="21.8" '
            'font-family="sans-serif" font-size="5" text-anchor="middle" '
            'fill="$strong">$name</text>',
          );
        }
      case PaperRuling.blank:
        break;
    }
    if (framed) {
      lines(
        [
          if (marginLeft != null) (left, 0, left, h),
          if (marginRight != null) (right, 0, right, h),
        ],
        red,
        .21167,
      ); // 0.6 pt
    }
    return (buffer..write('</g></svg>')).toString();
  }

  static final _corners = <String, Future<ui.Image>>{};

  /// The size of [toCorner].
  static const cornerSize = ui.Size(320, 452);

  /// The upper corner for lists, large enough to tell the rulings apart.
  Future<ui.Image> toCorner() => _corners.putIfAbsent(name, () async {
    final info = await vg.loadPicture(SvgStringLoader(toSvg()), null);
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder)
      ..scale(480 / size.width)
      ..drawPicture(info.picture);
    final picture = recorder.endRecording();
    final image = await picture.toImage(
      cornerSize.width.round(),
      cornerSize.height.round(),
    );
    info.picture.dispose();
    picture.dispose();
    return image;
  });

  /// The same sheet in dark or light.
  Paper toned(bool dark) {
    final papers = all;
    final half = papers.length ~/ 2;
    final index = papers.indexWhere((e) => e.name == name) % half;
    return papers[dark ? half + index : index];
  }

  Background toBackground() => Background.svg(
    source: UriData.fromBytes(
      utf8.encode(toSvg()),
      mimeType: 'image/svg+xml',
    ).toString(),
    width: widthMm * unitsPerMm,
    height: heightMm * unitsPerMm,
    extra: {
      'papier': dark ? 'dunkel' : 'hell',
      'zeilen': ?WritingLines.ofPaper(this)?.toList(),
    },
  );

  Area toArea(String name) => Area(
    name: name,
    width: widthMm * unitsPerMm,
    height: heightMm * unitsPerMm,
    position: const Point(0, 0),
    isInitial: true,
  );
}

/// Whether a page shows a sheet of paper rather than an endless surface.
bool isPaper(Iterable<Background> backgrounds) =>
    backgrounds.any((e) => e is SvgBackground && e.extra.containsKey('papier'));

/// Whether the sheet is dark. Other backgrounds count as light.
bool isDarkPaper(Iterable<Background> backgrounds) =>
    backgrounds.any((e) => e is SvgBackground && e.extra['papier'] == 'dunkel');

String _n(double value) {
  final text = value.toStringAsFixed(3);
  return text.contains('.') ? text.replaceFirst(RegExp(r'\.?0+$'), '') : text;
}

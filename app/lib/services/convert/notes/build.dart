import 'dart:convert';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:butterfly/helpers/pdf.dart';
import 'package:butterfly/services/convert/file_check.dart';
import 'package:butterfly/services/convert/notes/model.dart';
import 'package:butterfly/services/convert/picture.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:butterfly_api/butterfly_text.dart' as text;
import 'package:dart_leap/dart_leap.dart';
import 'package:flutter/foundation.dart';

/// The sheets of a notebook from another app, and the files on them.
typedef BuiltNotes = ({
  List<DocumentPage> pages,
  Map<String, Uint8List> assets,
  Set<String> missing,
});

/// Makes sheets of paper out of [note], with strokes that can be written on,
/// moved and erased like own ones.
Future<BuiltNotes> buildForeignNote(
  ForeignNote note, {
  void Function(double progress)? onProgress,
}) async {
  final builder = _Builder({...note.missing});
  final pages = <DocumentPage>[];
  for (final (i, page) in note.pages.indexed) {
    onProgress?.call(i / note.pages.length);
    // Lets the progress be drawn.
    await Future<void>.delayed(Duration.zero);
    pages.add(await builder.page(page));
  }
  return (pages: pages, assets: builder.assets, missing: builder.missing);
}

double _u(double points) => pdfPointsToCanvasUnits(points);

class _Builder {
  final Set<String> missing;
  final assets = <String, Uint8List>{};
  var _files = NoteData(Archive());
  final _known = <Uint8List, String>{};

  _Builder(this.missing);

  /// The same script lies below every page, but is kept only once.
  String _keep(Uint8List bytes, String extension) =>
      _known.putIfAbsent(bytes, () {
        final (files, path) = extension == 'pdf'
            ? _files.importPdf(bytes)
            : _files.importImage(bytes, extension);
        _files = files;
        assets[path] = bytes;
        return Uri.file(path, windows: false).toString();
      });

  Future<DocumentPage> page(ForeignPage page) async {
    final width = _u(page.width), height = _u(page.height);
    final content = <PadElement>[for (final pdf in page.pdfs) _pdf(pdf)];
    for (final item in page.items) {
      switch (item) {
        case ForeignPdf():
          content.add(_pdf(item, clear: true));
        case ForeignPicture():
          final picture = await _picture(item);
          if (picture != null) content.add(picture);
        case ForeignInk():
          final ink = _ink(item);
          if (ink != null) content.add(ink);
        case ForeignShape():
          content.add(_shape(item));
        case ForeignText():
          content.add(_text(item));
      }
    }
    return DocumentPage(
      layers: [DocumentLayer(id: createUniqueId(), content: content)],
      areas: [
        Area(
          name: '',
          width: width,
          height: height,
          position: const Point(0, 0),
          isInitial: true,
        ),
      ],
      backgrounds: [_paper(page.paper ?? 0xFFFFFFFF, width, height)],
    );
  }

  static Background _paper(int color, double width, double height) {
    final w = width.toStringAsFixed(2), h = height.toStringAsFixed(2);
    final hex = (color & 0xFFFFFF).toRadixString(16).padLeft(6, '0');
    final light =
        (color >> 16 & 255) * .3 +
        (color >> 8 & 255) * .59 +
        (color & 255) * .11;
    return Background.svg(
      source: UriData.fromBytes(
        utf8.encode(
          '<svg xmlns="http://www.w3.org/2000/svg" width="$w" height="$h" '
          'viewBox="0 0 $w $h"><rect width="$w" height="$h" '
          'fill="#$hex"/></svg>',
        ),
        mimeType: 'image/svg+xml',
      ).toString(),
      width: width,
      height: height,
      extra: {'papier': light < 110 ? 'dunkel' : 'hell'},
    );
  }

  PdfElement _pdf(ForeignPdf pdf, {bool clear = false}) => PdfElement(
    id: createUniqueId(),
    source: _keep(pdf.bytes, 'pdf'),
    page: pdf.page,
    position: Point(_u(pdf.rect.left), _u(pdf.rect.top)),
    width: _u(pdf.rect.width),
    height: _u(pdf.rect.height),
    background: SRGBColor.transparent,
  );

  Future<ImageElement?> _picture(ForeignPicture picture) async {
    var bytes = picture.bytes;
    var extension = switch (bytes) {
      [0xFF, 0xD8, ...] => 'jpg',
      [0x89, 0x50, 0x4E, 0x47, ...] => 'png',
      _ => '',
    };
    if (extension.isEmpty || picture.crop != null) {
      try {
        bytes = await _redraw(bytes, picture.crop);
        extension = 'png';
      } on ImportRefused {
        missing.add('ein Bild in einem unbekannten Format');
        return null;
      }
    }
    return ImageElement(
      id: createUniqueId(),
      source: _keep(bytes, extension),
      position: Point(_u(picture.rect.left), _u(picture.rect.top)),
      width: _u(picture.rect.width),
      height: _u(picture.rect.height),
      constraints: null,
      rotation: picture.rotation,
    );
  }

  static Future<Uint8List> _redraw(
    Uint8List bytes,
    Rectangle<double>? crop,
  ) async {
    final image = await readPicture(bytes);
    final whole = ui.Rect.fromLTWH(
      0,
      0,
      image.width.toDouble(),
      image.height.toDouble(),
    );
    var part = whole;
    if (crop != null) {
      final wanted = ui.Rect.fromLTWH(
        crop.left,
        crop.top,
        crop.width,
        crop.height,
      ).intersect(whole);
      if (wanted.width >= 1 && wanted.height >= 1) part = wanted;
    }
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder)
        .drawImageRect(image, part, ui.Offset.zero & part.size, ui.Paint());
    final picture = recorder.endRecording();
    final result = await picture.toImage(
      part.width.round(),
      part.height.round(),
    );
    picture.dispose();
    image.dispose();
    final data = await result.toByteData(format: ui.ImageByteFormat.png);
    result.dispose();
    if (data == null) throw const ImportRefused('');
    return data.buffer.asUint8List();
  }

  static PenElement? _ink(ForeignInk ink) {
    if (ink.points.isEmpty) return null;
    final widest = ink.points.map((e) => e.width).reduce(max);
    final thinnest = ink.points.map((e) => e.width).reduce(min);
    if (!widest.isFinite || widest <= 0) return null;
    // An even line needs no pressure. Otherwise the pressure says how wide the
    // line is at every point.
    final even = widest - thinnest < widest * .01;
    var color = SRGBColor(ink.color);
    if (ink.highlighter && color.a >= 0xE0) color = color.withValues(a: 0x66);
    return PenElement(
      id: createUniqueId(),
      points: [
        for (final point in ink.points)
          PathPoint(
            _round(_u(point.x)),
            _round(_u(point.y)),
            even ? 1 : _round(max(0, point.width) / widest / 2, 1000),
          ),
      ],
      property: PenProperty(
        strokeWidth: _round(_u(widest), 1000),
        thinning: even ? 0 : 1,
        smoothing: .5,
        streamline: 0,
        paint: ElementPaint.solid(color: color),
        tip: ink.pencil ? const BrushTip() : null,
      ),
    );
  }

  /// A hundredth of a unit is far finer than any pen, and the file much
  /// smaller.
  static double _round(double value, [int parts = 100]) =>
      (value * parts).round() / parts;

  static PolygonElement _shape(ForeignShape shape) {
    SimplePoint? handle(Point<double>? point) =>
        point == null ? null : SimplePoint(_u(point.x), _u(point.y));
    return PolygonElement(
      id: createUniqueId(),
      points: [
        for (final point in shape.points)
          PolygonPoint(
            _u(point.x),
            _u(point.y),
            handleIn: handle(point.before),
            handleOut: handle(point.after),
          ),
      ],
      property: PolygonProperty(
        strokeWidth: _u(shape.width),
        paint: ElementPaint.solid(color: SRGBColor(shape.color)),
        fillPaint: ElementPaint.solid(
          color: shape.fill == null
              ? SRGBColor.transparent
              : SRGBColor(shape.fill!),
        ),
      ),
    );
  }

  static TextElement _text(ForeignText box) {
    final spans = <text.InlineSpan>[];
    var size = 12.0;
    for (final (i, line) in box.lines.indexed) {
      if (line.runs.isNotEmpty) size = line.runs.first.size;
      if (i > 0) {
        spans.add(
          text.InlineSpan.text(
            text: '\n',
            property: text.SpanProperty.defined(size: _u(size)),
          ),
        );
      }
      for (final run in line.runs) {
        size = run.size;
        final background = run.background ?? box.background;
        spans.add(
          text.InlineSpan.text(
            text: run.text,
            property: text.SpanProperty.defined(
              size: _u(run.size),
              color: SRGBColor(run.color),
              backgroundColor: background == null
                  ? null
                  : SRGBColor(background),
              fontWeight: run.bold ? text.kFontWeightBold : null,
              italic: run.italic ? true : null,
              underline: run.underline ? true : null,
              lineThrough: run.strike ? true : null,
              decorationColor: run.underline || run.strike
                  ? SRGBColor(run.color)
                  : null,
            ),
          ),
        );
      }
    }
    final width = box.width;
    return TextElement(
      id: createUniqueId(),
      position: Point(_u(box.x), _u(box.y)),
      rotation: box.rotation,
      constraint: ElementConstraint(size: width == null ? 1000 : _u(width)),
      area: text.TextArea(
        paragraph: text.TextParagraph(
          property: text.ParagraphProperty.defined(
            alignment: switch (box.lines.first.side) {
              TextSide.left => text.HorizontalAlignment.left,
              TextSide.center => text.HorizontalAlignment.center,
              TextSide.right => text.HorizontalAlignment.right,
              TextSide.justify => text.HorizontalAlignment.justify,
            },
          ),
          textSpans: spans,
        ),
      ),
    );
  }
}

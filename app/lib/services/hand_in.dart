import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:butterfly/api/save.dart';
import 'package:butterfly/helpers/brightness.dart';
import 'package:butterfly/helpers/pdf.dart';
import 'package:butterfly/services/light_print.dart';
import 'package:butterfly/services/note_export.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter/painting.dart';
import 'package:pdfrx/pdfrx.dart';

/// What stands above every page of something that is handed in.
class HandIn {
  /// [student] is the number a university gives to its students.
  final String name, student, course, title, pattern;
  final bool numbers, light;
  const HandIn({
    this.name = '',
    this.student = '',
    this.course = '',
    this.title = '',
    this.pattern = usualPattern,
    this.numbers = true,
    this.light = true,
  });

  static const usualPattern = '{fach}_{titel}_{name}';

  bool get hasHeader =>
      numbers || [name, student, course, title].any((e) => e.trim().isNotEmpty);

  /// Whatever is empty takes the separators around it with it.
  String get fileName {
    final now = DateTime.now();
    final values = {
      'name': name,
      'nummer': student,
      'fach': course,
      'titel': title,
      'datum':
          '${now.year}-${'${now.month}'.padLeft(2, '0')}-'
          '${'${now.day}'.padLeft(2, '0')}',
    };
    final text = pattern
        .replaceAllMapped(
          RegExp(r'\{(\w+)\}'),
          (e) => values[e[1]!.toLowerCase()]?.trim() ?? '',
        )
        .replaceAll(RegExp(r'\s+'), '-')
        .replaceAllMapped(RegExp(r'([_-])[_-]+'), (e) => e[1]!)
        .replaceAll(RegExp(r'^[_-]+|[_-]+$'), '');
    return '${sanitizeExportFileName(text.isEmpty ? 'Abgabe' : text)}.pdf';
  }

  /// Which page is drawn how. Copies of the sheet are changed, never the
  /// notebook itself.
  Future<({ui.Image image, double scale})?> drawSheet(
    NoteData note,
    String id,
    int number,
    int count, {
    double quality = 2,
  }) async {
    final original = note.getPage(id);
    if (original == null) return null;
    final page = light ? lightPage(original) : original;
    final info = note.getInfo() ?? const DocumentInfo();
    late double scale;
    final sheet = await drawPage(
      note,
      page,
      info: light
          ? info.copyWith(extra: {...info.extra}..remove(darkImportsKey))
          : info,
      scaleFor: (bounds) => scale = min(quality, 6000 / bounds.longestSide),
    );
    if (!hasHeader) return (image: sheet, scale: scale);
    final ground = Color(
      page.backgrounds.firstOrNull?.defaultColor.value ?? 0xFFFFFFFF,
    );
    try {
      final image = await _withHeader(sheet, ground, number, count);
      return (image: image, scale: scale);
    } finally {
      sheet.dispose();
    }
  }

  /// The sheet keeps its size, so the page below gets a little smaller. That
  /// way nothing that was written close to the edge is covered.
  Future<ui.Image> _withHeader(
    ui.Image sheet,
    Color ground,
    int number,
    int count,
  ) {
    final size = Size(sheet.width.toDouble(), sheet.height.toDouble());
    final font = size.shortestSide * .019;
    final band = font * 3.4;
    final part = (size.height - band) / size.height;
    final ink = ground.computeLuminance() > .4
        ? const Color(0xFF20242C)
        : const Color(0xFFE8EAEE);
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder)
      ..drawColor(ground, BlendMode.src)
      ..drawImageRect(
        sheet,
        Offset.zero & size,
        Rect.fromLTWH(
          size.width * (1 - part) / 2,
          band,
          size.width * part,
          size.height * part,
        ),
        Paint()..filterQuality = FilterQuality.medium,
      );
    final edge = font * 2, width = size.width - 2 * edge;
    TextPainter write(String text, double most, [FontWeight? weight]) =>
        TextPainter(
          text: TextSpan(
            text: text,
            style: TextStyle(
              color: ink,
              fontSize: font,
              fontFamily: 'Roboto',
              fontWeight: weight,
            ),
          ),
          maxLines: 1,
          ellipsis: '…',
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: most);
    final top = font * 1.2;
    final page = write(
      numbers ? (count > 1 ? 'Seite $number von $count' : 'Seite 1') : '',
      width * .25,
    );
    final left = write(
      [
        name.trim(),
        student.trim(),
        course.trim(),
      ].where((e) => e.isNotEmpty).join('  ·  '),
      width * .42,
    );
    final middle = write(title.trim(), width * .3, FontWeight.w600);
    left.paint(canvas, Offset(edge, top));
    middle.paint(canvas, Offset((size.width - middle.width) / 2, top));
    page.paint(canvas, Offset(size.width - edge - page.width, top));
    canvas.drawLine(
      Offset(edge, band - font * .5),
      Offset(size.width - edge, band - font * .5),
      Paint()
        ..color = ink.withValues(alpha: .25)
        ..strokeWidth = max(1, font * .06),
    );
    for (final text in [page, left, middle]) {
      text.dispose();
    }
    final picture = recorder.endRecording();
    return picture
        .toImage(sheet.width, sheet.height)
        .whenComplete(picture.dispose);
  }

  /// All [pages] as one file.
  Future<Uint8List> toPdf(
    NoteData note,
    List<String> pages, {
    void Function(double done)? onProgress,
    double quality = 2,
  }) async {
    final pdf = await PdfDocument.createNew(sourceName: 'abgabe.pdf');
    final parts = <PdfDocument>[];
    try {
      final sheets = <PdfPage>[];
      for (final (index, id) in pages.indexed) {
        final sheet = await drawSheet(
          note,
          id,
          index + 1,
          pages.length,
          quality: quality,
        );
        if (sheet == null) throw StateError('Seite $id fehlt');
        final (:image, :scale) = sheet;
        final width = image.width / scale, height = image.height / scale;
        final part = await PdfDocument.createFromJpegData(
          await imageToJpeg(image).whenComplete(image.dispose),
          sourceName: '$index.jpg',
          width: canvasUnitsToPdfPoints(width),
          height: canvasUnitsToPdfPoints(height),
        );
        parts.add(part);
        sheets.addAll(part.pages);
        onProgress?.call((index + 1) / pages.length);
      }
      pdf.pages = sheets;
      return await pdf.encodePdf();
    } finally {
      await pdf.dispose();
      for (final part in parts) {
        await part.dispose();
      }
    }
  }
}

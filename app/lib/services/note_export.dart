import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:butterfly/cubits/transform.dart';
import 'package:butterfly/helpers/brightness.dart';
import 'package:butterfly/helpers/pdf.dart';
import 'package:butterfly/helpers/rect.dart';
import 'package:butterfly/models/paper.dart';
import 'package:butterfly/models/viewport.dart';
import 'package:butterfly/renderers/renderer.dart';
import 'package:butterfly/services/asset.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/view_painter.dart';
import 'package:butterfly/services/terms.dart';
import 'package:butterfly/views/note_links.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:pdfrx/pdfrx.dart';

typedef PageImage = ({Uint8List jpeg, double width, double height});

/// One page of a notebook as a picture, without opening it.
Future<PageImage?> renderPage(
  NoteData note,
  String pageId, {
  double quality = 2,
}) async {
  final page = note.getPage(pageId);
  if (page == null) return null;
  late double scale;
  final image = await drawPage(
    note,
    page,
    // Very large whiteboards get a coarser picture instead of none.
    scaleFor: (bounds) => scale = min(quality, 6000 / bounds.longestSide),
  );
  final width = image.width, height = image.height;
  final jpeg = await imageToJpeg(image);
  image.dispose();
  return (jpeg: jpeg, width: width / scale, height: height / scale);
}

Future<Uint8List> imageToJpeg(ui.Image image) async {
  final bytes = await image.toByteData(
    format: ui.ImageByteFormat.rawStraightRgba,
  );
  return compute(_encodeJpeg, (
    bytes!.buffer.asUint8List(),
    image.width,
    image.height,
  ));
}

/// Sheets are drawn whole, whiteboards as far as something is on them.
Future<ui.Image> drawPage(
  NoteData note,
  DocumentPage page, {
  required double Function(ui.Rect bounds) scaleFor,
  Set<String> invisibleLayers = const {},
  DocumentInfo? info,
  ui.Rect? part,

  /// Draws only what these elements cover, and a little around them.
  bool Function(PadElement element)? around,

  /// The shape of the picture where no sheet gives one.
  double? ratio,

  /// Without it everything between the strokes stays clear.
  bool background = true,

  /// Keeps imported documents open for the next page. The caller disposes it.
  AssetService? assets,

  /// How sharp imported pages are read.
  double pdfScale = 2,
}) async {
  final ownAssets = assets == null;
  assets ??= AssetService();
  final transform = TransformCubit(1);
  CameraViewport? viewport;
  try {
    viewport = await CameraViewport.build(transform, note, assets, page);
    for (final renderer in viewport.unbakedElements) {
      if (renderer is PdfRenderer) {
        await renderer.loadFor(assets, note, pdfScale);
      } else if (renderer is ImageRenderer) {
        await renderer.loadFor(assets, note);
      }
    }
    final sheet = isPaper(page.backgrounds) || page.areas.length == 1
        ? page.areas.firstOrNull
        : null;
    ui.Rect? bounds = part ?? sheet?.rect;
    if (around != null) {
      ui.Rect? found;
      for (final renderer in viewport.unbakedElements) {
        final rect = around(renderer.element) ? renderer.expandedRect : null;
        if (rect != null) found = found?.expandToInclude(rect) ?? rect;
      }
      bounds = found?.inflate(24) ?? bounds;
    }
    if (bounds == null) {
      for (final renderer in viewport.unbakedElements) {
        final rect = renderer.expandedRect;
        if (rect != null) bounds = bounds?.expandToInclude(rect) ?? rect;
      }
      bounds = bounds?.inflate(40) ?? const ui.Rect.fromLTWH(0, 0, 1000, 700);
      if (ratio != null) {
        bounds = ui.Rect.fromCenter(
          center: bounds.center,
          width: max(bounds.width, bounds.height * ratio),
          height: max(bounds.height, bounds.width / ratio),
        );
      }
    }
    final scale = scaleFor(bounds);
    final width = (bounds.width * scale).ceil();
    final height = (bounds.height * scale).ceil();
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder)..scale(scale);
    ViewPainter(
      note,
      page,
      info ?? note.getInfo() ?? const DocumentInfo(),
      currentArea: sheet,
      invisibleLayers: invisibleLayers,
      renderBackground: background,
      cameraViewport: viewport.unbake(rendererStates: const {}),
      transform: CameraTransform(scale, bounds.topLeft, 1),
    ).paint(canvas, bounds.size);
    final picture = recorder.endRecording();
    final image = await picture.toImage(width, height);
    picture.dispose();
    return image;
  } finally {
    for (final renderer in [
      ...?viewport?.backgrounds,
      ...?viewport?.unbakedElements,
    ]) {
      renderer.dispose();
    }
    viewport?.disposeImages();
    await transform.close();
    if (ownAssets) await assets.dispose();
  }
}

Uint8List _encodeJpeg((Uint8List, int, int) input) {
  final (bytes, width, height) = input;
  return img.encodeJpg(
    img.Image.fromBytes(
      width: width,
      height: height,
      bytes: bytes.buffer,
      numChannels: 4,
    ),
    quality: 85,
  );
}

/// Writes the whole notebook as a PDF with the real size of its sheets to
/// [target]. A long one is too large to be put together in memory.
///
/// Pages that look as they did in [before] are taken from there, because
/// drawing them again costs far more time and battery. [between] is awaited
/// after each page that was drawn.
Future<NotebookPictures> renderPdf(
  NoteData note,
  File target, {
  double quality = 2,
  (File, NotebookPictures)? before,
  Future<void> Function()? between,
}) async {
  final looks = <(String, String)>[];
  for (final id in note.getPages(true)) {
    looks.add((id, _lookOf(note, id, quality)));
    await Future<void>.delayed(Duration.zero);
  }
  final pdf = await PdfDocument.createNew(sourceName: 'notizbuch.pdf');
  final parts = <PdfDocument>[];
  try {
    final kept = <String, List<PdfPage>>{};
    if (before case (final file, final old)?
        when await file.exists() && await file.length() == old.size) {
      try {
        final document = await PdfDocument.openFile(file.path);
        parts.add(document);
        if (document.pages.length == old.looks.length) {
          for (final (index, look) in old.looks.indexed) {
            (kept[look] ??= []).add(document.pages[index]);
          }
        }
      } catch (error, stackTrace) {
        talker.warning('Altes PDF nicht lesbar', error, stackTrace);
      }
    }
    final pages = <PdfPage>[], drawn = <String>[];
    for (final (id, look) in looks) {
      if (kept[look] case final same? when same.isNotEmpty) {
        pages.add(same.removeLast());
        drawn.add(look);
        continue;
      }
      final image = await renderPage(note, id, quality: quality);
      if (image == null) continue;
      final part = await PdfDocument.createFromJpegData(
        image.jpeg,
        sourceName: '$id.jpg',
        width: canvasUnitsToPdfPoints(image.width),
        height: canvasUnitsToPdfPoints(image.height),
      );
      parts.add(part);
      pages.addAll(part.pages);
      drawn.add(look);
      await between?.call();
    }
    pdf.pages = pages;
    final file = await target.open(mode: FileMode.write);
    try {
      final size = await pdf.saveTo((chunk, _) async {
        await file.writeFrom(chunk);
        return chunk.length;
      });
      await file.flush();
      return NotebookPictures(size, drawn);
    } finally {
      await file.close();
    }
  } finally {
    await pdf.dispose();
    for (final part in parts) {
      await part.dispose();
    }
  }
}

/// Which pages a finished PDF shows, and its size to recognize it again.
class const NotebookPictures(final int size, final List<String> looks) {
  static NotebookPictures? fromJson(Object? json) => switch (json) {
    {'size': final int size, 'looks': final List looks} => NotebookPictures(
      size,
      looks.cast<String>(),
    ),
    _ => null,
  };
  Map<String, dynamic> toJson() => {'size': size, 'looks': looks};
}

/// Changes whenever the page would look different. Pictures and PDFs carry
/// the check sum of their content in their name.
String _lookOf(NoteData note, String id, double quality) {
  // Raise this number when pages are drawn differently.
  const drawing = 2;
  final dark = hasDarkImports(note.getInfo() ?? const DocumentInfo());
  return '$drawing-$quality-$dark-'
      '${md5.convert(note.getRawPage(id) ?? const [])}';
}

/// Everything that was typed, page by page.
/// A link to another notebook or a term becomes one in Obsidian.
String _withLink(PadElement element) {
  final typed = element is TextElement ? element.area.paragraph.text : '';
  final path = noteLinkOf(element);
  if (path == null) return typed;
  final note = path.replaceFirst(RegExp(r'\.bfly$'), '');
  // These signs would end the link early.
  if (RegExp(r'[\[\]|#^]').hasMatch(note)) return typed;
  final page = cleanTerm(linkedPageOf(element) ?? '');
  if (page.isNotEmpty) {
    return '[[Inkaro/$note#$page|${note.split('/').last}, $page]]';
  }
  final term = element.extra[termLinkKey];
  return term is String && term.isNotEmpty
      ? '[[Inkaro/$note#${cleanTerm(term)}|${cleanTerm(term)}]]'
      : '[[Inkaro/$note|${note.split('/').last}]]';
}

/// Terms are headings, so that others can link to them.
String _withTerm(PadElement element, String typed, Set<String> named) {
  final term = termOf(element);
  if (term == null || !named.add(term)) return typed;
  return '### ${cleanTerm(term)}\n\n$typed'.trim();
}

/// What was typed on the pages, for Obsidian.
List<(String, String)> typedText(NoteData note) => [
  for (final (name, id) in note.getPagesWithNames())
    (
      name,
      [
        for (final named in [<String>{}])
          for (final element
              in note.getPage(id)?.content ?? const <PadElement>[])
            _withTerm(element, switch (element) {
              TextElement() || ImageElement() => _withLink(element),
              MarkdownElement e => e.text,
              MindmapElement e => e.root.toOutline(),
              DiagramElement e => e.content.toOutline(),
              _ => '',
            }, named),
      ].where((e) => e.trim().isNotEmpty).join('\n\n'),
    ),
];

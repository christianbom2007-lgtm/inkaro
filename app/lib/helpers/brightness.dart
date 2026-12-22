import 'dart:typed_data';
import 'dart:ui' as ui;
import 'dart:ui' show Canvas, ColorFilter, Offset, Paint;

import 'package:butterfly/renderers/renderer.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:material_leap/material_leap.dart';

const _cells = 48;
final _brightness = Expando<Uint8List>();

/// Remembers a tiny grey copy of a picture, so that a highlighter can tell a
/// white page from a dark slide.
Future<void> measureBrightness(ui.Image image) async {
  if (_brightness[image] != null) return;
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder)
    // Transparent parts count as white paper, like in most viewers.
    ..drawColor(const ui.Color(0xFFFFFFFF), ui.BlendMode.src)
    ..drawImageRect(
      image,
      ui.Offset.zero & ui.Size(image.width.toDouble(), image.height.toDouble()),
      const ui.Rect.fromLTWH(0, 0, _cells * 1.0, _cells * 1.0),
      ui.Paint()..filterQuality = ui.FilterQuality.medium,
    );
  final picture = recorder.endRecording();
  final small = await picture.toImage(_cells, _cells);
  picture.dispose();
  final data = await small.toByteData();
  small.dispose();
  if (data == null) return;
  _brightness[image] = Uint8List.fromList([
    for (var i = 0; i < _cells * _cells * 4; i += 4)
      (data.getUint8(i) * 299 +
              data.getUint8(i + 1) * 587 +
              data.getUint8(i + 2) * 114) ~/
          1000,
  ]);
}

/// Set in a note whose imports are shown dark. The files stay as they are.
const darkImportsKey = 'importeDunkel';

/// Set in a picture that keeps its colours in any case, such as a photo.
const keepColorsKey = 'originalfarben';

bool hasDarkImports(DocumentInfo info) => info.extra[darkImportsKey] == true;

/// Whether an import has to be turned dark while it is drawn.
bool isDarkened(PadElement element, DocumentInfo info) =>
    hasDarkImports(info) &&
    element.extra[keepColorsKey] != true &&
    !(element is PdfElement && element.invert);

bool _isDark(ui.Image image, ui.Rect bounds, ui.Rect part) {
  final cells = _brightness[image];
  if (cells == null) return false;
  int cell(double value, double start, double length) =>
      ((value - start) / length * _cells).floor().clamp(0, _cells - 1);
  final values = [
    for (
      var y = cell(part.top, bounds.top, bounds.height);
      y <= cell(part.bottom, bounds.top, bounds.height);
      y++
    )
      for (
        var x = cell(part.left, bounds.left, bounds.width);
        x <= cell(part.right, bounds.left, bounds.width);
        x++
      )
        cells[y * _cells + x],
  ]..sort();
  // The middle value is the ground, not the writing on it.
  return values[values.length ~/ 2] < 110;
}

/// Whether the ground is dark where a highlighter stroke lies.
bool isDarkBelow(
  ui.Rect stroke,
  Iterable<Renderer> elements,
  DocumentPage page,
  DocumentInfo info,
) {
  for (final renderer in elements.toList().reversed) {
    final image = switch (renderer) {
      PdfRenderer e => e.image,
      ImageRenderer e => e.image,
      _ => null,
    };
    final bounds = renderer.rect;
    if (image == null || bounds == null || bounds.isEmpty) continue;
    if (!bounds.contains(stroke.center)) continue;
    // Of white paper and dark ground the filter makes the other one.
    return _isDark(image, bounds, stroke) != isDarkened(renderer.element, info);
  }
  return isDarkGround(page.backgrounds);
}

bool isDarkGround(Iterable<Background> backgrounds) {
  for (final background in backgrounds.toList().reversed) {
    switch (background) {
      case SvgBackground(:final extra) when extra['papier'] != null:
        return extra['papier'] == 'dunkel' || extra['dunkel'] == true;
      case TextureBackground(texture: PatternTexture(:final boxColor)):
        return boxColor.a > 127 && boxColor.toColor().computeLuminance() < .2;
      default:
    }
  }
  return false;
}

/// Swaps light and dark but keeps the hue, so that a red mark stays red.
/// White paper gets the same dark as the app's own dark sheets.
const darkPageFilter = ColorFilter.matrix([
  0.3374,
  -0.9852,
  -0.1913,
  0,
  245.0,
  -0.4972,
  -0.1447,
  -0.1896,
  0,
  245.0,
  -0.4854,
  -0.9530,
  0.6267,
  0,
  245.0,
  0,
  0,
  0,
  1,
  0,
]);

Future<ui.Image> darkenPage(ui.Image page) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder)
      .drawImage(page, Offset.zero, Paint()..colorFilter = darkPageFilter);
  final picture = recorder.endRecording();
  try {
    return await picture.toImage(page.width, page.height);
  } finally {
    picture.dispose();
  }
}

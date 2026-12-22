import 'dart:math';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:butterfly/cubits/transform.dart';
import 'package:butterfly/helpers/brightness.dart';
import 'package:butterfly/renderers/renderer.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<ui.Image> white() {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawColor(const ui.Color(0xFFFFFFFF), ui.BlendMode.src);
    return recorder.endRecording().toImage(20, 20);
  }

  /// The brightness that an import has on the page.
  Future<int> draw(PadElement element, DocumentInfo info) async {
    final image = await white();
    final Renderer renderer = switch (element) {
      PdfElement e => PdfRenderer(e, null, image, 1),
      ImageElement e => ImageRenderer(e, null, image),
      _ => throw StateError('no import'),
    };
    final recorder = ui.PictureRecorder();
    const size = ui.Size(20, 20);
    renderer.build(
      ui.Canvas(recorder),
      size,
      NoteData(Archive()),
      const DocumentPage(),
      info,
      const CameraTransform(1),
    );
    final result = await recorder.endRecording().toImage(20, 20);
    final bytes = await result.toByteData();
    renderer.dispose();
    return bytes!.getUint8((10 * 20 + 10) * 4);
  }

  test('zeigt Importe dunkel, ohne sie zu ändern', () async {
    const dark = DocumentInfo(extra: {darkImportsKey: true});
    final picture = ImageElement(
      source: '',
      width: 20,
      height: 20,
      position: const Point(0, 0),
    );
    final pdf = PdfElement(source: '', width: 20, height: 20);
    for (final element in <PadElement>[picture, pdf]) {
      expect(await draw(element, const DocumentInfo()), 255);
      expect(await draw(element, dark), lessThan(60));
    }
    expect(
      await draw(picture.copyWith(extra: {keepColorsKey: true}), dark),
      255,
    );
    // Already dark on its own: not turned back to light.
    expect(isDarkened(pdf.copyWith(invert: true), dark), isFalse);
  });
}

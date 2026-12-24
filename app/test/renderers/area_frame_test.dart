import 'dart:math';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:butterfly/models/viewport.dart';
import 'package:butterfly/view_painter.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('der Rahmen um ein Blatt steht nur auf dem Bildschirm', () async {
    final area = Area(
      name: 'a',
      width: 80,
      height: 80,
      position: const Point(10, 10),
    );
    Future<bool> framed(ColorScheme? colors) async {
      final recorder = ui.PictureRecorder();
      ViewPainter(
        NoteData(Archive()),
        DocumentPage(areas: [area]),
        const DocumentInfo(),
        currentArea: area,
        colorScheme: colors,
        cameraViewport: const CameraViewport.unbaked(),
      ).paint(ui.Canvas(recorder), const Size(100, 100));
      final image = await recorder.endRecording().toImage(100, 100);
      final bytes = (await image.toByteData())!;
      int at(int x) => bytes.getUint32((50 * 100 + x) * 4);
      return at(8) != at(2);
    }

    expect(await framed(const ColorScheme.dark()), isTrue);
    expect(await framed(null), isFalse);
  });
}

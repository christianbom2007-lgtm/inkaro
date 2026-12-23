import 'dart:ui';

import 'package:butterfly/models/paper.dart';
import 'package:butterfly/renderers/textures/texture.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';

void main() {
  Future<int Function(int x, int y)> paint(double scale, Offset offset) async {
    final recorder = PictureRecorder();
    drawSurfaceTextureOnCanvas(
      whiteboardPaper(),
      Canvas(recorder),
      scale,
      offset,
      const Size(200, 200),
    );
    final image = await recorder.endRecording().toImage(200, 200);
    final bytes = (await image.toByteData())!;
    return (x, y) => bytes.getUint32((y * 200 + x) * 4);
  }

  const ground = 0x14161BFF;

  test('dots are round and stay on the paper when it is moved', () async {
    final still = await paint(4, Offset.zero);
    // One dot in the middle of the picture, 160 pixels from one to the next.
    expect(still(160, 80), isNot(ground));
    expect(still(160 + 7, 80 + 7), ground, reason: 'the corner is empty');
    expect(still(80, 80), ground);
    final moved = await paint(4, const Offset(10, 5));
    expect(moved(120, 60), isNot(ground));
    expect(moved(160, 80), ground);
  });

  test('from far away there are no dots', () async {
    final far = await paint(.1, Offset.zero);
    for (var x = 0; x < 200; x++) {
      expect(far(x, 2), ground);
    }
  });

  test('an SVG has the same dots', () {
    final xml = XmlDocument([XmlElement(XmlName.parts('svg'))]);
    drawSurfaceTextureOnSvg(
      whiteboardPaper(),
      xml,
      Offset.zero,
      const Size(100, 100),
    );
    final dots = xml.findAllElements('circle').toList();
    expect(dots.map((e) => e.getAttribute('cx')).toSet(), {
      '0.0px',
      '40.0px',
      '80.0px',
    });
    expect(dots.first.getAttribute('fill')?.toLowerCase(), contains('3a3f4a'));
  });
}

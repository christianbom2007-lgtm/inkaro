import 'dart:ui';

import 'package:butterfly/renderers/renderer.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final (name, nib) in [('Füller', .8), ('Kugelschreiber', null)]) {
    for (final (index, points) in const [
      // Tapped, with and without a second report of the same place.
      [(20.0, 20.0)],
      [(20.0, 20.0), (20.0, 20.0)],
      // Tiny loops that end where they began.
      [(19.0, 19.0), (19.0, 20.8), (20.8, 20.8), (19.0, 19.0)],
      [(19.0, 20.0), (20.8, 20.0), (19.0, 20.0)],
    ].indexed) {
      test('ein getippter Punkt ist zu sehen: $name, $index', () async {
        final renderer = PenRenderer(
          PenElement(
            zoom: 1.1,
            points: [for (final (x, y) in points) PathPoint(x, y, .5)],
            property: PenProperty(strokeWidth: 6, nib: nib),
          ),
        );
        final recorder = PictureRecorder();
        renderer.buildCombined(Canvas(recorder));
        final picture = recorder.endRecording();
        final image = await picture.toImage(40, 40);
        final data = (await image.toByteData())!;
        var inked = 0;
        for (var i = 3; i < data.lengthInBytes; i += 4) {
          if (data.getUint8(i) > 128) inked++;
        }
        expect(inked, inInclusiveRange(20, 60));
        expect(renderer.rect.contains(const Offset(20, 20)), isTrue);
        expect(renderer.rect.width, inInclusiveRange(5.5, 8));
        image.dispose();
        picture.dispose();
      });
    }
  }

  for (final width in [6.0, 20.0, 40.0]) {
    test('ein schnell gezogener Strich hat glatte Ränder: $width', () async {
      final recorder = PictureRecorder();
      PenRenderer(
        PenElement(
          points: [for (var x = 0; x <= 10; x++) PathPoint(50 + x * 40.0, 50)],
          property: PenProperty(strokeWidth: width, thinning: 0),
        ),
      ).buildCombined(Canvas(recorder));
      final image = await recorder.endRecording().toImage(500, 100);
      final data = (await image.toByteData())!;
      // Just inside the upper edge.
      final y = (50 - width / 2 + 1).ceil();
      for (var x = 80; x < 420; x++) {
        expect(data.getUint8((y * 500 + x) * 4 + 3), 255, reason: 'x $x');
      }
    });
  }
}

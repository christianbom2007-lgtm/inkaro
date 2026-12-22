import 'dart:ui' as ui;

import 'package:butterfly/helpers/brightness.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'dunkle PDF-Seiten: Papier dunkel, Schrift hell, Rot bleibt rot',
    () async {
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder)
        ..drawRect(
          const ui.Rect.fromLTWH(0, 0, 1, 1),
          ui.Paint()..color = const ui.Color(0xFFFFFFFF),
        )
        ..drawRect(
          const ui.Rect.fromLTWH(1, 0, 1, 1),
          ui.Paint()..color = const ui.Color(0xFF000000),
        )
        ..drawRect(
          const ui.Rect.fromLTWH(2, 0, 1, 1),
          ui.Paint()..color = const ui.Color(0xFFC00000),
        );
      final page = await recorder.endRecording().toImage(3, 1);
      final dark = await darkenPage(page);
      final data = (await dark.toByteData())!;
      expect(data.getUint8(0), closeTo(0x1f, 2));
      expect(data.getUint8(2), closeTo(0x26, 2));
      expect(data.getUint8(4), closeTo(245, 2));
      expect(data.getUint8(8), greaterThan(data.getUint8(9) + 60));
    },
  );
}

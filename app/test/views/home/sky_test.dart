import 'dart:ui';

import 'package:butterfly/services/weather.dart';
import 'package:butterfly/views/home/sky.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('weiße Schrift bleibt oben im Himmel immer lesbar', () {
    for (final sky in Sky.values) {
      for (var minute = 0; minute < 24 * 60; minute += 20) {
        final look = SkyLook(DateTime(2026, 6, 1, 0, minute), sky);
        final (top, bottom) = look.colors;
        // The writing stands on the left, where the sky is darkened.
        for (final color in [top, Color.lerp(top, bottom, .8)!]) {
          final shown = Color.alphaBlend(const Color(0x40000000), color);
          final contrast = 1.05 / (shown.computeLuminance() + .05);
          expect(contrast, greaterThan(4.5), reason: '$sky ${look.hour}');
        }
      }
    }
  });

  test('Tag, Nacht und Dämmerung liegen richtig', () {
    SkyLook at(int hour) => SkyLook(DateTime(2026, 1, 1, hour), Sky.clear);
    expect(at(12).light, 1);
    expect(at(2).light, 0);
    expect(at(7).glow, 1);
    expect(at(13).glow, 0);
    expect(at(13).way, closeTo(.5, 1e-6));
    expect(at(1).way, closeTo(.5, 1e-6));
    expect(at(12).moves, isFalse);
    expect(at(2).moves, isTrue);
  });

  test('der Mond hat die richtige Form', () {
    // Full on 3 January 2026, new on 18 January 2026.
    expect(
      SkyLook(DateTime.utc(2026, 1, 3, 10), Sky.clear).moon,
      closeTo(.5, .03),
    );
    final fresh = SkyLook(DateTime.utc(2026, 1, 18, 20), Sky.clear).moon;
    expect(fresh < .03 || fresh > .97, isTrue);
    double lit(double age, double x) {
      final path = moonPath(Offset.zero, 10, age);
      return path.contains(Offset(x, 0)) ? 1 : 0;
    }

    expect((lit(.5, -8), lit(.5, 8)), (1, 1));
    expect((lit(.1, -8), lit(.1, 9.5)), (0, 1));
    expect((lit(.9, -9.5), lit(.9, 8)), (1, 0));
    expect((lit(.4, -5), lit(.4, 5)), (1, 1));
  });
}

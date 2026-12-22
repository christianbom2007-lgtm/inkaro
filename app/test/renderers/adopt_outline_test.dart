import 'package:butterfly/renderers/renderer.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  PenElement stroke(double dx, double dy, {double width = 5}) => PenElement(
    id: 'a',
    property: PenProperty(strokeWidth: width),
    points: [
      for (var i = 0; i < 20; i++)
        PathPoint(i * 3.0 + dx, (i % 5) * 2.0 + dy, .3 + i / 40),
    ],
  );

  test('a moved stroke takes over its outline', () {
    final old = PenRenderer(stroke(0, 0));
    final rect = old.rect;
    final moved = PenRenderer(stroke(120.5, -40))..adoptOutline(old);
    final fresh = PenRenderer(stroke(120.5, -40));
    expect(moved.rect.left, closeTo(fresh.rect.left, 1e-3));
    expect(moved.rect.bottom, closeTo(fresh.rect.bottom, 1e-3));
    expect(old.rect, rect);
  });

  test('a changed stroke gets its own outline', () {
    final old = PenRenderer(stroke(0, 0))..rect;
    final thick = PenRenderer(stroke(0, 0, width: 30))..adoptOutline(old);
    expect(thick.rect, PenRenderer(stroke(0, 0, width: 30)).rect);
    final points = [...stroke(0, 0).points];
    points[10] = const PathPoint(500, 500);
    final bent = stroke(0, 0).copyWith(points: points);
    final renderer = PenRenderer(bent)..adoptOutline(old);
    expect(renderer.rect, PenRenderer(bent).rect);
  });
}

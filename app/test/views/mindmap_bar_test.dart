import 'package:butterfly/views/mindmap.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const screen = Size(1600, 900), bar = Size(252, 48);
  Rect at(double y) => Rect.fromLTWH(500, y, 150, 50);
  Rect place(Rect own, List<Rect> others, int side, [Size size = screen]) =>
      placeMindmapBar(
        own: own,
        others: others,
        bar: bar,
        screen: size,
        side: side,
      ) &
      bar;

  test('the bar of a branch covers no other branch', () {
    final siblings = [at(300), at(364), at(492)];
    for (final side in [1, -1]) {
      final bar = place(at(428), siblings, side);
      expect(siblings.any(bar.overlaps), isFalse);
      expect(bar.overlaps(at(428)), isFalse);
      expect(bar.center.dx > 600, side > 0);
    }
  });

  test('the bar stays on the screen', () {
    const small = Size(700, 600);
    for (final own in [at(-20), at(300), at(570)]) {
      final bar = place(own, const [], 1, small);
      expect((Offset.zero & small).intersect(bar), bar);
    }
  });

  test('the bar of a thought with children goes above or below', () {
    final child = Rect.fromLTWH(700, 300, 150, 50);
    expect(place(at(300), [child], 0).bottom, lessThan(300));
    expect(place(at(300), [child, at(236)], 0).top, greaterThan(350));
  });

  test('near the edge the bar moves aside instead of covering a branch', () {
    const small = Size(1440, 810);
    final own = Rect.fromLTWH(1200, 397, 142, 36);
    final others = [
      const Rect.fromLTWH(1200, 345, 152, 36),
      const Rect.fromLTWH(1004, 448, 170, 46),
    ];
    final bar = place(own, others, 1, small);
    expect(others.any(bar.overlaps), isFalse);
  });
}

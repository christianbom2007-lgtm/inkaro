import 'package:butterfly/helpers/nib.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter_test/flutter_test.dart';

List<double> widths(List<PathPoint> points, {bool pressure = false}) =>
    nibWidths(
      points,
      strokeWidth: 2.8,
      nib: 1,
      thinning: .55,
      pressure: pressure,
    );

List<PathPoint> line(double dx, double dy, [double pressure = .5]) => [
  for (var i = 0; i <= 60; i++) PathPoint(i * dx, i * dy, pressure),
];

void main() {
  test('downwards is wider than to the upper right', () {
    final down = widths(line(.3, 1))[30], up = widths(line(.8, -.7))[30];
    expect(down, greaterThan(up * 1.8));
  });

  test('more pressure makes the line wider', () {
    expect(
      widths(line(.3, 1, .9), pressure: true)[30],
      greaterThan(widths(line(.3, 1, .2), pressure: true)[30] * 1.2),
    );
  });

  test('the ends are thin and every width can be drawn', () {
    final all = widths(line(.3, 1));
    expect(all.first, lessThan(all[30]));
    expect(all.last, lessThan(all[30] * .6));
    expect(all, everyElement(inInclusiveRange(.12, 1.4)));
  });

  test('dots keep their size, single points and doubles do not fail', () {
    expect(widths([PathPoint(1, 1)]), [.9]);
    expect(widths([PathPoint(1, 1), PathPoint(1, 1)]), [.9, .9]);
    expect(widths([]), isEmpty);
    final doubled = [
      for (final p in line(.3, 1)) ...[p, p],
    ];
    expect(widths(doubled), everyElement(predicate((double e) => e.isFinite)));
  });

  test('a straight line of two points is wide in the middle', () {
    final points = fillGaps([PathPoint(0, 0), PathPoint(20, 60)], 1.1);
    expect(points.length, greaterThan(10));
    expect(points.last, PathPoint(20, 60));
    final all = widths(points);
    expect(all[all.length ~/ 2], greaterThan(.7));
  });
}

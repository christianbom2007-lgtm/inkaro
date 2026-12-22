import 'dart:math';

import 'package:butterfly_api/butterfly_api.dart';

/// The nib is held at this angle, like a right hand does.
const _nibAngle = 40 * pi / 180;

double _distance(PathPoint a, PathPoint b) =>
    sqrt(pow(a.x - b.x, 2) + pow(a.y - b.y, 2));

/// Straight lines may have just two points. The width changes along them too, so
/// they get more.
List<PathPoint> fillGaps(List<PathPoint> points, double gap) => [
  for (var i = 0; i < points.length; i++) ...[
    if (i > 0)
      ...() {
        final from = points[i - 1], to = points[i];
        final distance = _distance(from, to);
        // Fast writing leaves small gaps. They tell the speed and stay.
        if (distance < gap * 8) return const <PathPoint>[];
        final parts = min(400, (distance / max(gap, .1)).ceil());
        return [
          for (var part = 1; part < parts; part++)
            PathPoint(
              from.x + (to.x - from.x) * part / parts,
              from.y + (to.y - from.y) * part / parts,
              from.pressure + (to.pressure - from.pressure) * part / parts,
            ),
        ];
      }(),
    points[i],
  ],
];

/// The width of the line at every point, as a share of the stroke width, when
/// it is written with a nib. [pressure] tells whether the points carry the
/// pressure of a pen. Without it, slow writing is wider.
List<double> nibWidths(
  List<PathPoint> points, {
  required double strokeWidth,
  required double nib,
  required double thinning,
  required bool pressure,
}) {
  if (points.isEmpty) return const [];
  final along = List<double>.filled(points.length, 0);
  for (var i = 1; i < points.length; i++) {
    along[i] = along[i - 1] + _distance(points[i], points[i - 1]);
  }
  final length = along.last;
  // A dot of an i or a full stop.
  if (length < strokeWidth * 1.5) {
    return List.filled(points.length, .9);
  }
  final reach = max(strokeWidth, .5);
  final widths = <double>[];
  var before = 0, after = 0;
  for (var i = 0; i < points.length; i++) {
    // The direction over a short way, as single points tremble.
    while (along[i] - along[before] > reach) {
      before++;
    }
    after = max(after, i);
    while (after < points.length - 1 && along[after] - along[i] < reach) {
      after++;
    }
    final from = points[max(0, min(before, i - 1))], to = points[after];
    final angle = atan2(to.y - from.y, to.x - from.x);
    final across = .38 + .78 * sin(angle + _nibAngle).abs();
    final double force;
    if (pressure) {
      force = points[i].pressure.clamp(0.0, 1.0);
    } else {
      final step = along[after] - along[before];
      final speed = step / max(1, after - before) / reach;
      force = 1 - speed.clamp(0.0, 1.0);
    }
    final pressed = 1 + thinning.clamp(0.0, 1.0) * (force * 1.2 - .7);
    widths.add((1 + (across - 1) * nib) * pressed);
  }
  // Ink does not change its width at once. Both ways, so nothing shifts.
  void smooth(Iterable<int> order) {
    double? value;
    var last = 0;
    for (final i in order) {
      if (value != null) {
        final share = 1 - exp(-(along[i] - along[last]).abs() / reach);
        widths[i] = value + (widths[i] - value) * share;
      }
      value = widths[i];
      last = i;
    }
  }

  smooth(Iterable.generate(points.length));
  smooth(Iterable.generate(points.length, (i) => points.length - 1 - i));
  final start = min(strokeWidth * 2, length * .15);
  final end = min(strokeWidth * 4, length * .3);
  double ease(double share) => sin(share.clamp(0.0, 1.0) * pi / 2);
  for (var i = 0; i < points.length; i++) {
    final first = .45 + .55 * ease(along[i] / start);
    final last = .2 + .8 * ease((length - along[i]) / end);
    widths[i] = (widths[i] * (1 + (min(first, last) - 1) * nib)).clamp(
      .12,
      1.4,
    );
  }
  return widths;
}

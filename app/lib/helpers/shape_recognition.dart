import 'dart:math';
import 'dart:ui';

import 'package:one_dollar_unistroke_recognizer/one_dollar_unistroke_recognizer.dart';

export 'package:one_dollar_unistroke_recognizer/one_dollar_unistroke_recognizer.dart'
    show DefaultUnistrokeNames;

/// The shape that was meant with [points], or null if it is just writing. The
/// recognizer always names the closest shape, however far off it is, and needs
/// at least 64 points, which a quick line does not have.
RecognizedUnistroke? recognizeShape(List<Offset> points) {
  if (points.length < 2) return null;
  final way = resample(points, 96);
  // The recognizer takes a line from the first to the last point. If they are
  // the same, there is none and the result is not a number.
  if (way.length > 90 && (way.first - way.last).distance < 1e-3) {
    way.removeLast();
  }
  final found = recognizeUnistroke(way);
  final least = switch (found?.name) {
    .line => .75,
    .circle => .78,
    _ => .7,
  };
  return found != null && found.score >= least ? found : null;
}

/// The end of a line from [start] to [end]. Almost level and almost upright
/// lines are meant to be so, a clear slope stays as it was drawn.
Offset levelEnd(Offset start, Offset end) {
  final way = end - start;
  final limit = tan(4 * pi / 180);
  if (way.dy.abs() <= way.dx.abs() * limit) return Offset(end.dx, start.dy);
  if (way.dx.abs() <= way.dy.abs() * limit) return Offset(start.dx, end.dy);
  return end;
}

/// The same way with [count] points at equal distances, no matter how many
/// points the screen has reported while it was drawn.
List<Offset> resample(List<Offset> points, int count) {
  if (points.length < 2 || count < 2) return points;
  final along = <double>[0];
  for (var i = 1; i < points.length; i++) {
    along.add(along.last + (points[i] - points[i - 1]).distance);
  }
  if (along.last == 0) return points;
  var index = 1;
  return [
    for (var i = 0; i < count; i++)
      () {
        final target = along.last * i / (count - 1);
        while (index < points.length - 1 && along[index] < target) {
          index++;
        }
        final step = along[index] - along[index - 1];
        final share = step == 0 ? 0.0 : (target - along[index - 1]) / step;
        return Offset.lerp(
          points[index - 1],
          points[index],
          share.clamp(0.0, 1.0),
        )!;
      }(),
  ];
}

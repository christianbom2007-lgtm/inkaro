import 'dart:math';
import 'dart:ui';

/// Recognises the gesture "scribbled over to delete".
///
/// Collects the points of one stroke in screen coordinates. The rules are strict
/// on purpose: a scribble that is not recognised costs a second try, but a word
/// that disappears while writing costs trust.
class ScribbleDetector {
  /// Shorter legs than this are part of normal letters.
  static const _minLeg = 14.0;

  /// Two full back-and-forth movements and the start of a third.
  static const _minLegs = 5;

  /// Pixels per second. Shading and writing are slower.
  static const _minSpeed = 450.0;

  final List<Offset> points = [];
  Duration? _start, _end;
  double _length = 0;

  void add(Offset point, Duration time) {
    if (points.isNotEmpty) {
      final distance = (point - points.last).distance;
      if (distance < 1) return;
      _length += distance;
    }
    points.add(point);
    _start ??= time;
    _end = time;
  }

  void clear() {
    points.clear();
    _start = _end = null;
    _length = 0;
  }

  double get _speed {
    final duration = (_end ?? Duration.zero) - (_start ?? Duration.zero);
    if (duration.inMicroseconds <= 0) return 0;
    return _length * 1e6 / duration.inMicroseconds;
  }

  /// The direction in which the pen moves back and forth. Weighs movements by
  /// their direction only, so that forth and back add up.
  double _mainAngle() {
    var x = 0.0, y = 0.0;
    for (var i = 1; i < points.length; i++) {
      final d = points[i] - points[i - 1];
      final angle = 2 * d.direction;
      x += d.distance * cos(angle);
      y += d.distance * sin(angle);
    }
    return atan2(y, x) / 2;
  }

  /// Share of the way that runs along [angle]. Loops and circles, as in joined
  /// writing, turn all the time, a scribble goes straight back and forth.
  double _straightness(double angle) {
    var along = 0.0, total = 0.0;
    var last = points.first;
    for (final point in points) {
      final d = point - last;
      if (d.distance < 6) continue;
      last = point;
      total += d.distance;
      final off = (d.direction - angle).remainder(pi).abs();
      if (min(off, pi - off) < pi / 7) along += d.distance;
    }
    return total == 0 ? 0 : along / total;
  }

  /// Lengths of the movements between two turns along the main direction.
  List<double> _legs() {
    final angle = _mainAngle();
    final axis = Offset(cos(angle), sin(angle));
    double along(Offset p) => p.dx * axis.dx + p.dy * axis.dy;
    final legs = <double>[];
    var turn = along(points.first), extreme = turn, direction = 0;
    for (final point in points.skip(1)) {
      final value = along(point);
      if (direction == 0) {
        if ((value - turn).abs() >= 4) {
          direction = value > turn ? 1 : -1;
          extreme = value;
        }
      } else if ((value - extreme) * direction > 0) {
        extreme = value;
      } else if ((extreme - value).abs() >= 4) {
        legs.add((extreme - turn).abs());
        turn = extreme;
        extreme = value;
        direction = -direction;
      }
    }
    legs.add((extreme - turn).abs());
    return legs;
  }

  bool get isScribble {
    if (points.length < 10 || _speed < _minSpeed) return false;
    if (_straightness(_mainAngle()) < .72) return false;
    final legs = _legs();
    // The first and the last movement are often only partly done.
    final inner = legs.length > 2 ? legs.sublist(1, legs.length - 1) : legs;
    final sorted = [...inner]..sort();
    final median = sorted[sorted.length ~/ 2];
    if (median < _minLeg) return false;
    final full = inner.where((e) => e >= median * .4).length;
    if (full < _minLegs - 2 || legs.length < _minLegs) return false;
    // Lying over itself is what sets a scribble apart from joined writing,
    // which moves on with every letter.
    var bounds = Rect.fromPoints(points.first, points.first);
    for (final point in points) {
      bounds = bounds.expandToInclude(Rect.fromPoints(point, point));
    }
    final diagonal = Offset(bounds.width, bounds.height).distance;
    return _length >= diagonal * 2.6;
  }

  /// Whether [stroke], in the same coordinates, is meant by the scribble: most
  /// of it lies in the scribbled area and the pen went over it.
  bool covers(List<Offset> stroke) => coversIn(stroke, convexHull(points));

  bool coversIn(List<Offset> stroke, List<Offset> hull) {
    if (stroke.isEmpty || hull.length < 3) return false;
    final samples = _resample(stroke, 4);
    var inside = 0;
    for (final sample in samples) {
      if (_isInside(sample, hull)) inside++;
    }
    if (inside < samples.length * .55) return false;
    return samples.any((sample) => _distanceTo(sample, points) <= 6);
  }
}

List<Offset> _resample(List<Offset> points, double step) {
  final result = [points.first];
  for (var i = 1; i < points.length; i++) {
    final distance = (points[i] - points[i - 1]).distance;
    final parts = min(200, max(1, (distance / step).ceil()));
    for (var part = 1; part <= parts; part++) {
      result.add(Offset.lerp(points[i - 1], points[i], part / parts)!);
    }
  }
  return result;
}

double _distanceTo(Offset point, List<Offset> line) {
  var best = double.infinity;
  for (var i = 1; i < line.length; i++) {
    final a = line[i - 1], d = line[i] - a;
    final t = d.distanceSquared == 0
        ? 0.0
        : (((point - a).dx * d.dx + (point - a).dy * d.dy) / d.distanceSquared)
              .clamp(0.0, 1.0);
    best = min(best, (point - (a + d * t)).distanceSquared);
  }
  return sqrt(best);
}

List<Offset> convexHull(List<Offset> points) {
  final sorted = points.toSet().toList()
    ..sort(
      (a, b) => a.dx != b.dx ? a.dx.compareTo(b.dx) : a.dy.compareTo(b.dy),
    );
  if (sorted.length < 3) return sorted;
  List<Offset> half(Iterable<Offset> points) {
    final result = <Offset>[];
    for (final point in points) {
      while (result.length > 1 &&
          _cross(result[result.length - 2], result.last, point) <= 0) {
        result.removeLast();
      }
      result.add(point);
    }
    return result..removeLast();
  }

  return [...half(sorted), ...half(sorted.reversed)];
}

double _cross(Offset a, Offset b, Offset c) =>
    (b.dx - a.dx) * (c.dy - a.dy) - (b.dy - a.dy) * (c.dx - a.dx);

bool _isInside(Offset point, List<Offset> hull) {
  for (var i = 0; i < hull.length; i++) {
    if (_cross(hull[i], hull[(i + 1) % hull.length], point) < 0) return false;
  }
  return true;
}

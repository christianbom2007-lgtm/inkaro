import 'dart:math';
import 'dart:ui';

import 'package:butterfly_api/butterfly_api.dart';

typedef Mapping = Offset Function(Offset point);

bool isSymmetry(GuideKind kind) => switch (kind) {
  .mirror || .flip || .quarters || .mandala => true,
  _ => false,
};

/// Where a stroke is repeated, apart from where it was drawn.
List<Mapping> guideCopies(GuideKind kind, Offset centre, [int parts = 8]) {
  Offset across(Offset e) => Offset(2 * centre.dx - e.dx, e.dy);
  Offset down(Offset e) => Offset(e.dx, 2 * centre.dy - e.dy);
  Mapping turned(double angle, [bool mirrored = false]) {
    final c = cos(angle), s = sin(angle);
    return (point) {
      final e = (mirrored ? across(point) : point) - centre;
      return centre + Offset(e.dx * c - e.dy * s, e.dx * s + e.dy * c);
    };
  }

  return switch (kind) {
    .mirror => [across],
    .flip => [down],
    .quarters => [across, down, (e) => across(down(e))],
    .mandala => [
      for (var i = 0; i < parts; i++) ...[
        if (i > 0) turned(2 * pi * i / parts),
        turned(2 * pi * i / parts, true),
      ],
    ],
    _ => const [],
  };
}

/// The handles a guide begins with, so that they can be seen in [view].
List<Offset> guideHandles(GuideKind kind, Rect view) {
  final c = view.center, w = view.width, h = view.height;
  return switch (kind) {
    .isometric => const [],
    .twoPoints => [
      Offset(view.left + w * .1, c.dy),
      Offset(view.right - w * .1, c.dy),
    ],
    .threePoints => [
      Offset(view.left + w * .1, view.top + h * .25),
      Offset(view.right - w * .1, view.top + h * .25),
      Offset(c.dx, view.bottom - h * .12),
    ],
    .ellipse => [
      c,
      c + Offset(min(w, h) * .3, 0),
      c + Offset(0, min(w, h) * .18),
    ],
    _ => [c],
  };
}

/// The ways a line from [from] may go.
List<Offset> guideDirections(
  GuideKind kind,
  List<Offset> handles,
  Offset from,
) => [
  if (kind == .onePoint || kind == .twoPoints || kind == .threePoints)
    for (final handle in handles)
      if ((handle - from).distance > 1e-6)
        (handle - from) / (handle - from).distance,
  if (kind == .onePoint) const Offset(1, 0),
  if (kind == .onePoint || kind == .twoPoints || kind == .isometric)
    const Offset(0, 1),
  if (kind == .isometric) ...[
    Offset(cos(pi / 6), sin(pi / 6)),
    Offset(cos(pi / 6), -sin(pi / 6)),
  ],
];

double _dot(Offset a, Offset b) => a.dx * b.dx + a.dy * b.dy;

/// The way that comes closest to where the pen went.
Offset? nearestDirection(List<Offset> directions, Offset way) {
  Offset? best;
  var most = -1.0;
  for (final direction in directions) {
    final value = _dot(direction, way).abs();
    if (value > most) (best, most) = (direction, value);
  }
  return best;
}

Offset alongLine(Offset from, Offset direction, Offset point) =>
    from + direction * _dot(point - from, direction);

/// Half the length, half the width and the turn of the ellipse.
(double, double, double) ellipseOf(List<Offset> handles) {
  final long = handles[1] - handles[0], wide = handles[2] - handles[0];
  final length = max(1.0, long.distance);
  final along = long.distance == 0 ? const Offset(1, 0) : long / long.distance;
  return (
    length,
    max(1.0, _dot(wide, Offset(-along.dy, along.dx)).abs()),
    along.direction,
  );
}

Offset nearestOnEllipse(List<Offset> handles, Offset point) {
  final (a, b, turn) = ellipseOf(handles);
  final along = Offset.fromDirection(turn);
  final across = Offset(-along.dy, along.dx);
  Offset at(double t) =>
      handles[0] + along * (a * cos(t)) + across * (b * sin(t));
  double away(double t) => (at(t) - point).distanceSquared;
  const steps = 96;
  var best = 0.0;
  for (var i = 1; i < steps; i++) {
    final t = i * 2 * pi / steps;
    if (away(t) < away(best)) best = t;
  }
  for (var step = pi / steps; step > 1e-5; step /= 2) {
    for (final t in [best - step, best + step]) {
      if (away(t) < away(best)) best = t;
    }
  }
  return at(best);
}

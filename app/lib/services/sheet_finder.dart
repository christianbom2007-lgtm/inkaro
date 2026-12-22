import 'dart:math';
import 'dart:typed_data';
import 'dart:ui';

/// Four corners in pixels, clockwise from the top left, and how sure it is.
typedef FoundSheet = ({List<Offset> corners, double score});

/// Finds the sheet, book, card or screen that somebody holds the camera at.
///
/// Two searches complement each other: areas without edges, whose outline is
/// extended to four sides (that copes with covered corners, spirals and busy
/// tables), and straight lines (that copes with patterns on the sheet). Every
/// proposal is then judged by how well its four sides part inside from outside.
class SheetFinder {
  /// Below this nothing is shown at all.
  static const possible = .62;

  /// Above this it can be cut out without asking.
  static const sure = .80;

  final int w, h;

  /// Brightness and two colour differences, without the noise.
  final List<Float32List> _soft;

  SheetFinder._(this.w, this.h, this._soft);

  /// [rgba] in full size. Averages instead of skipping pixels, otherwise the
  /// grain of a large photo looks like edges.
  factory SheetFinder.rgba(
    Uint8List rgba,
    int width,
    int height, {
    int longest = 320,
  }) {
    final scale = min(1.0, longest / max(width, height));
    final w = max(1, (width * scale).round());
    final h = max(1, (height * scale).round());
    final planes = List.generate(3, (_) => Float32List(w * h));
    final step = max(1, (1 / scale / 4).floor());
    for (var y = 0; y < h; y++) {
      final y0 = y * height ~/ h, y1 = max(y0 + 1, (y + 1) * height ~/ h);
      for (var x = 0; x < w; x++) {
        final x0 = x * width ~/ w, x1 = max(x0 + 1, (x + 1) * width ~/ w);
        var r = 0, g = 0, b = 0, n = 0;
        for (var sy = y0; sy < y1; sy += step) {
          for (var sx = x0; sx < x1; sx += step) {
            final p = (sy * width + sx) * 4;
            r += rgba[p];
            g += rgba[p + 1];
            b += rgba[p + 2];
            n++;
          }
        }
        final i = y * w + x;
        planes[0][i] = (r * .3 + g * .59 + b * .11) / n;
        planes[1][i] = (r - g) / n * .8;
        planes[2][i] = ((r + g) / 2 - b) / n * .6;
      }
    }
    return SheetFinder._(w, h, [
      for (final plane in planes) _blur(_blur(plane, w, h), w, h),
    ]);
  }

  /// Only the brightness, as the camera hands it out while it is running.
  factory SheetFinder.grey(
    Uint8List bytes,
    int width,
    int height,
    int bytesPerRow, {
    int longest = 240,
  }) {
    final scale = min(1.0, longest / max(width, height));
    final w = max(1, (width * scale).round());
    final h = max(1, (height * scale).round());
    final plane = Float32List(w * h);
    for (var y = 0; y < h; y++) {
      final y0 = y * height ~/ h, y1 = max(y0 + 1, (y + 1) * height ~/ h);
      for (var x = 0; x < w; x++) {
        final x0 = x * width ~/ w, x1 = max(x0 + 1, (x + 1) * width ~/ w);
        var sum = 0, n = 0;
        for (var sy = y0; sy < y1; sy++) {
          for (var sx = x0; sx < x1; sx++) {
            sum += bytes[sy * bytesPerRow + sx];
            n++;
          }
        }
        plane[y * w + x] = sum / n;
      }
    }
    return SheetFinder._(w, h, [
      _blur(_blur(plane, w, h), w, h),
      Float32List(w * h),
      Float32List(w * h),
    ]);
  }

  /// Mean brightness from 0 to 255, to tell somebody to turn on the light.
  double get brightness => _soft[0].fold(0.0, (e, v) => e + v) / (w * h);

  late final _raw = _Edges(_soft, w, h);

  FoundSheet? find() {
    if (min(w, h) < 40) return null;
    final proposals = <List<Offset>>[];
    // Writing disappears when the brighter surroundings are drawn over it, and
    // light writing on a dark sheet the other way round.
    for (final bright in [true, false]) {
      final plain = [
        _close(_soft[0], w, h, 4, bright),
        _blur(_soft[1], w, h),
        _blur(_soft[2], w, h),
      ];
      final edges = _Edges(plain, w, h);
      proposals
        ..addAll(_areas(edges))
        ..addAll(_lines(edges));
    }
    FoundSheet? best;
    final good = <FoundSheet>[];
    for (final quad in proposals) {
      final score = _judge(quad);
      if (score < .5) continue;
      good.add((corners: quad, score: score));
      if (score > (best?.score ?? 0)) best = good.last;
    }
    if (best == null) return null;
    // A picture or table on the sheet has sharp sides too. The sheet around it
    // is what somebody wants.
    while (true) {
      final inner = best!;
      FoundSheet? outer;
      for (final each in good) {
        if (each.score > inner.score - .2 &&
            _whole(each.corners) &&
            each.score > (outer?.score ?? 0) &&
            _area(each.corners) > _area(inner.corners) * 1.15 &&
            inner.corners.every((e) => _holds(each.corners, e))) {
          outer = each;
        }
      }
      if (outer == null) break;
      best = outer;
    }
    best = _settle(best);
    return best.score < possible ? null : best;
  }

  static double _area(List<Offset> quad) {
    var area = 0.0;
    for (var i = 0; i < 4; i++) {
      final a = quad[i], b = quad[(i + 1) % 4];
      area += (a.dx * b.dy - b.dx * a.dy) / 2;
    }
    return area;
  }

  static bool _holds(List<Offset> quad, Offset p) {
    for (var i = 0; i < 4; i++) {
      final a = quad[i], u = quad[(i + 1) % 4] - a, v = p - a;
      if (u.dx * v.dy - u.dy * v.dx < -4 * u.distance) return false;
    }
    return true;
  }

  /// Moves each corner a little as long as that fits better.
  FoundSheet _settle(FoundSheet start) {
    var best = start;
    for (final step in [3.0, 1.5]) {
      for (var round = 0; round < 3; round++) {
        final before = best.score;
        for (var i = 0; i < 4; i++) {
          for (final move in [
            Offset(step, 0),
            Offset(-step, 0),
            Offset(0, step),
            Offset(0, -step),
          ]) {
            final quad = [...best.corners];
            quad[i] = Offset(
              (quad[i].dx + move.dx).clamp(0, w - 1),
              (quad[i].dy + move.dy).clamp(0, h - 1),
            );
            final score = _judge(quad);
            if (score > best.score) best = (corners: quad, score: score);
          }
        }
        if (best.score - before < .002) break;
      }
    }
    return best;
  }

  // --- Areas without edges -------------------------------------------------

  Iterable<List<Offset>> _areas(_Edges edges) sync* {
    final sorted = Float32List.fromList(edges.strength)..sort();
    final limits = {
      for (final part in [.6, .72, .82, .9])
        max(5.0, sorted[(sorted.length * part).floor()]).roundToDouble(),
    };
    for (final limit in limits) {
      for (final gap in [1, 3]) {
        final free = Uint8List(w * h);
        for (var i = 0; i < free.length; i++) {
          free[i] = edges.strength[i] < limit ? 1 : 0;
        }
        // Narrow bridges to things beside the sheet break.
        final cores = _shrink(free, w, h, gap);
        yield* _components(cores, gap + 2);
      }
    }
  }

  Iterable<List<Offset>> _components(Uint8List mask, int grow) sync* {
    final seen = Uint8List(mask.length);
    final stack = <int>[];
    for (var start = 0; start < mask.length; start++) {
      if (mask[start] == 0 || seen[start] == 1) continue;
      final left = Int32List(h)..fillRange(0, h, w);
      final right = Int32List(h)..fillRange(0, h, -1);
      var count = 0;
      stack.add(start);
      seen[start] = 1;
      while (stack.isNotEmpty) {
        final i = stack.removeLast();
        final x = i % w, y = i ~/ w;
        count++;
        if (x < left[y]) left[y] = x;
        if (x > right[y]) right[y] = x;
        if (x > 0 && mask[i - 1] == 1 && seen[i - 1] == 0) {
          seen[i - 1] = 1;
          stack.add(i - 1);
        }
        if (x < w - 1 && mask[i + 1] == 1 && seen[i + 1] == 0) {
          seen[i + 1] = 1;
          stack.add(i + 1);
        }
        if (y > 0 && mask[i - w] == 1 && seen[i - w] == 0) {
          seen[i - w] = 1;
          stack.add(i - w);
        }
        if (y < h - 1 && mask[i + w] == 1 && seen[i + w] == 0) {
          seen[i + w] = 1;
          stack.add(i + w);
        }
      }
      if (count < w * h * .035) continue;
      final hull = _hull([
        for (var y = 0; y < h; y++)
          if (right[y] >= 0) ...[
            Offset(left[y].toDouble(), y.toDouble()),
            Offset(right[y].toDouble(), y.toDouble()),
          ],
      ]);
      final quad = _fourSides(hull);
      if (quad == null) continue;
      final ordered = _ordered(_grown(quad, grow.toDouble()));
      if (ordered != null) yield ordered;
    }
  }

  /// Takes sides away and lets their neighbours meet until four are left,
  /// always where that adds the least. Cut and covered corners come back.
  List<Offset>? _fourSides(List<Offset> hull) {
    final p = [...hull];
    while (p.length > 4) {
      var least = double.infinity, at = -1;
      Offset? meet;
      for (var i = 0; i < p.length; i++) {
        final a = p[(i + p.length - 1) % p.length], b = p[i];
        final c = p[(i + 1) % p.length], d = p[(i + 2) % p.length];
        final u = b - a, v = d - c;
        final det = u.dx * v.dy - u.dy * v.dx;
        if (det <= 1e-6) continue;
        final t = ((c.dx - a.dx) * v.dy - (c.dy - a.dy) * v.dx) / det;
        final m = a + u * t;
        final added = ((m - b).dx * (c - b).dy - (m - b).dy * (c - b).dx).abs();
        if (added < least) {
          least = added;
          at = i;
          meet = m;
        }
      }
      if (meet == null) return null;
      final next = (at + 1) % p.length;
      p[at] = meet;
      p.removeAt(next);
    }
    return p.length == 4 ? p : null;
  }

  // --- Straight lines ------------------------------------------------------

  Iterable<List<Offset>> _lines(_Edges edges) sync* {
    final strength = edges.strength;
    final sorted = Float32List.fromList(strength)..sort();
    final limit = max(8.0, sorted[(sorted.length * .82).floor()]);
    const angles = 180;
    final reach = sqrt(w * w + h * h).ceil(), span = 2 * reach + 1;
    final votes = Float32List(angles * span);
    final cosines = [for (var t = 0; t < angles; t++) cos(t * pi / angles)];
    final sines = [for (var t = 0; t < angles; t++) sin(t * pi / angles)];
    for (var y = 1; y < h - 1; y++) {
      for (var x = 1; x < w - 1; x++) {
        final i = y * w + x;
        if (strength[i] < limit) continue;
        final angle = (atan2(edges.dy[i], edges.dx[i]) * angles / pi).round();
        for (var d = -3; d <= 3; d++) {
          final t = (angle + d) % angles;
          votes[t * span + (x * cosines[t] + y * sines[t]).round() + reach] +=
              1;
        }
      }
    }
    List<(double, double)> strongest(bool upright) {
      final found = <(double, int, int)>[];
      for (var t = 0; t < angles; t++) {
        // The normal of an upright line points sideways.
        if ((t < 45 || t >= 135) != upright) continue;
        for (var r = 0; r < span; r++) {
          final value = votes[t * span + r];
          if (value > min(w, h) * .13) found.add((value, t, r));
        }
      }
      found.sort((a, b) => b.$1.compareTo(a.$1));
      final result = <(double, double)>[], taken = <(int, int)>[];
      for (final (_, t, r) in found) {
        final near = taken.any((e) {
          var dt = (e.$1 - t).abs(), other = e.$2;
          if (dt > 90) {
            dt = 180 - dt;
            other = 2 * reach - other;
          }
          return dt < 8 && (other - r).abs() < 7;
        });
        if (near) continue;
        taken.add((t, r));
        result.add((t * pi / angles, (r - reach).toDouble()));
        if (result.length == 10) break;
      }
      return result;
    }

    Offset? cross((double, double) a, (double, double) b) {
      final det = sin(b.$1 - a.$1);
      if (det.abs() < .3) return null;
      return Offset(
        (a.$2 * sin(b.$1) - b.$2 * sin(a.$1)) / det,
        (b.$2 * cos(a.$1) - a.$2 * cos(b.$1)) / det,
      );
    }

    // The sheet may reach beyond the picture.
    final upright = [...strongest(true), (0.0, 0.0), (0.0, w - 1.0)];
    final level = [...strongest(false), (pi / 2, 0.0), (pi / 2, h - 1.0)];
    double at((double, double) l) => (l.$2 - h / 2 * sin(l.$1)) / cos(l.$1);
    double on((double, double) l) => (l.$2 - w / 2 * cos(l.$1)) / sin(l.$1);
    upright.sort((a, b) => at(a).compareTo(at(b)));
    level.sort((a, b) => on(a).compareTo(on(b)));
    for (var i = 0; i < upright.length; i++) {
      for (var j = i + 1; j < upright.length; j++) {
        if (at(upright[j]) - at(upright[i]) < w * .15) continue;
        for (var k = 0; k < level.length; k++) {
          for (var l = k + 1; l < level.length; l++) {
            if (on(level[l]) - on(level[k]) < h * .15) continue;
            final a = cross(level[k], upright[i]);
            final b = cross(level[k], upright[j]);
            final c = cross(level[l], upright[j]);
            final d = cross(level[l], upright[i]);
            if (a != null && b != null && c != null && d != null) {
              yield [a, b, c, d];
            }
          }
        }
      }
    }
  }

  // --- Judging -------------------------------------------------------------

  static final _nowhere = -1.0;

  double _judge(List<Offset> quad) {
    const slack = 5.0;
    for (final p in quad) {
      if (p.dx < -slack ||
          p.dy < -slack ||
          p.dx > w + slack ||
          p.dy > h + slack) {
        return _nowhere;
      }
    }
    var area = 0.0;
    for (var i = 0; i < 4; i++) {
      final a = quad[i], b = quad[(i + 1) % 4], c = quad[(i + 2) % 4];
      final u = b - a, v = c - b;
      final bend = u.dx * v.dy - u.dy * v.dx;
      final lengths = u.distance * v.distance;
      // Angles of a sheet seen from the side stay between 35 and 145 degrees.
      if (lengths < 200 || bend / lengths < .55) return _nowhere;
      area += (a.dx * b.dy - b.dx * a.dy) / 2;
    }
    area /= w * h;
    if (area < .045) return _nowhere;

    // The colour of the sheet along its sides, where pictures seldom reach.
    const count = 40;
    final insides = <List<int>>[], outsides = <List<int>>[];
    for (var s = 0; s < 4; s++) {
      final a = quad[s], b = quad[(s + 1) % 4];
      final along = (b - a) / (b - a).distance;
      final inward = Offset(-along.dy, along.dx) * 4;
      final inside = <int>[], outside = <int>[];
      for (var n = 0; n < count; n++) {
        final p = Offset.lerp(a, b, (n + .5) / count)!;
        inside.add(_index(p + inward));
        outside.add(_index(p - inward));
      }
      insides.add(inside);
      outsides.add(outside);
    }
    List<double> usual(List<int> places) => [
      for (final plane in _soft)
        ([for (final i in places) plane[i]]..sort())[places.length ~/ 2],
    ];
    final overall = usual([for (final side in insides) ...side]);
    double away(int i, List<double> from) =>
        (_soft[0][i] - from[0]).abs() +
        (_soft[1][i] - from[1]).abs() +
        (_soft[2][i] - from[2]).abs();

    var sum = 0.0, weakest = 1.0, parts = 0.0, dull = 1.0, free = 0;
    for (var s = 0; s < 4; s++) {
      final a = quad[s], b = quad[(s + 1) % 4];
      if (_atRim(a, b)) {
        // Nothing can be seen beyond the picture. One side may be cut off.
        if (++free > 1) return _nowhere;
        sum += .5;
        parts += .5;
        continue;
      }
      final along = (b - a) / (b - a).distance;
      final inward = Offset(-along.dy, along.dx);
      final here = usual(insides[s]);
      var hits = 0.0, parted = 0.0;
      for (var n = 0; n < count; n++) {
        final p = Offset.lerp(a, b, (n + .5) / count)!;
        var best = 0.0;
        for (var d = -2; d <= 2; d++) {
          final q = p + inward * d.toDouble();
          final x = q.dx.round(), y = q.dy.round();
          if (x < 1 || y < 1 || x >= w - 1 || y >= h - 1) continue;
          final i = y * w + x;
          final power = _raw.strength[i];
          if (power < 6) continue;
          final facing =
              (_raw.dx[i] * inward.dx + _raw.dy[i] * inward.dy).abs() / power;
          if (facing < .85) continue;
          best = max(best, min(1.0, power / 26) * (1 - d.abs() * .06));
        }
        hits += best;
        final i = insides[s][n], o = outsides[s][n];
        final inside = (away(i, overall) + away(i, here)) / 2;
        final outside = (away(o, overall) + away(o, here)) / 2;
        if (outside > inside + 5) {
          parted += min(1.0, (outside - inside) / 22);
        } else if (inside > outside + 5) {
          parted -= .5;
        }
      }
      final share = hits / count;
      sum += share;
      weakest = min(weakest, share);
      final part = max(0.0, parted / count);
      parts += part;
      dull = min(dull, part);
    }
    _weakest = weakest;
    _parted = dull;
    _cut = free > 0;
    if (weakest < .22 || parts < .88) return _nowhere;
    // People hold the camera so that the sheet is large and in the middle.
    final center = (quad[0] + quad[1] + quad[2] + quad[3]) / 4;
    final aside = (Offset(center.dx / w - .5, center.dy / h - .5)).distance;
    return sum / 4 * .22 +
        weakest * .16 +
        parts / 4 * .22 +
        dull * .24 +
        min(1.0, sqrt(area) / .75) * .16 -
        max(0.0, aside - .1) * .5 -
        free * .1;
  }

  /// Whether all four sides are clearly there.
  bool _whole(List<Offset> quad) {
    _judge(quad);
    return _weakest > .5 && _parted > .4 && !_cut;
  }

  /// What the last judgement was based on.
  double _weakest = 0, _parted = 0;
  bool _cut = false;

  bool _atRim(Offset a, Offset b) =>
      a.dx < 3 && b.dx < 3 ||
      a.dy < 3 && b.dy < 3 ||
      a.dx > w - 4 && b.dx > w - 4 ||
      a.dy > h - 4 && b.dy > h - 4;

  int _index(Offset p) =>
      p.dy.round().clamp(0, h - 1) * w + p.dx.round().clamp(0, w - 1);

  /// Clockwise, beginning at the top left.
  static List<Offset>? _ordered(List<Offset> quad) {
    var first = 0;
    for (var i = 1; i < 4; i++) {
      if (quad[i].dx + quad[i].dy < quad[first].dx + quad[first].dy) first = i;
    }
    return [for (var i = 0; i < 4; i++) quad[(first + i) % 4]];
  }

  static List<Offset> _grown(List<Offset> quad, double by) {
    final lines = [
      for (var i = 0; i < 4; i++)
        () {
          final a = quad[i], b = quad[(i + 1) % 4];
          final along = (b - a) / max(1e-6, (b - a).distance);
          final outward = Offset(along.dy, -along.dx) * by;
          return (a + outward, b + outward);
        }(),
    ];
    return [
      for (var i = 0; i < 4; i++)
        () {
          final (a, b) = lines[(i + 3) % 4];
          final (c, d) = lines[i];
          final u = b - a, v = d - c;
          final det = u.dx * v.dy - u.dy * v.dx;
          if (det.abs() < 1e-6) return quad[i];
          return a + u * (((c.dx - a.dx) * v.dy - (c.dy - a.dy) * v.dx) / det);
        }(),
    ];
  }

  /// Convex outline, clockwise on the screen.
  static List<Offset> _hull(List<Offset> points) {
    points.sort(
      (a, b) => a.dx == b.dx ? a.dy.compareTo(b.dy) : a.dx.compareTo(b.dx),
    );
    List<Offset> half(Iterable<Offset> from) {
      final chain = <Offset>[];
      for (final p in from) {
        while (chain.length > 1) {
          final u = chain.last - chain[chain.length - 2], v = p - chain.last;
          if (u.dx * v.dy - u.dy * v.dx > 0) break;
          chain.removeLast();
        }
        chain.add(p);
      }
      return chain..removeLast();
    }

    return [...half(points), ...half(points.reversed)];
  }
}

/// How much and in which direction the picture changes, in any of its colours.
class _Edges {
  final Float32List dx, dy, strength;

  _Edges(List<Float32List> planes, int w, int h)
    : dx = Float32List(w * h),
      dy = Float32List(w * h),
      strength = Float32List(w * h) {
    for (final p in planes) {
      for (var y = 1; y < h - 1; y++) {
        for (var x = 1; x < w - 1; x++) {
          final i = y * w + x;
          final a = p[i - w - 1], b = p[i - w], c = p[i - w + 1];
          final d = p[i - 1], e = p[i + 1];
          final f = p[i + w - 1], g = p[i + w], k = p[i + w + 1];
          final gx = c + 2 * e + k - a - 2 * d - f;
          final gy = f + 2 * g + k - a - 2 * b - c;
          final power = sqrt(gx * gx + gy * gy);
          if (power <= strength[i]) continue;
          dx[i] = gx;
          dy[i] = gy;
          strength[i] = power;
        }
      }
    }
  }
}

/// Fills dark marks narrower than twice [r] with their surroundings, or bright
/// ones.
Float32List _close(Float32List s, int w, int h, int r, bool dark) =>
    _extreme(_extreme(s, w, h, r, dark), w, h, r, !dark);

Float32List _extreme(Float32List s, int w, int h, int r, bool highest) {
  final rows = Float32List(s.length), out = Float32List(s.length);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      var value = s[y * w + x];
      for (var n = max(0, x - r); n <= min(w - 1, x + r); n++) {
        final other = s[y * w + n];
        if (highest ? other > value : other < value) value = other;
      }
      rows[y * w + x] = value;
    }
  }
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      var value = rows[y * w + x];
      for (var n = max(0, y - r); n <= min(h - 1, y + r); n++) {
        final other = rows[n * w + x];
        if (highest ? other > value : other < value) value = other;
      }
      out[y * w + x] = value;
    }
  }
  return out;
}

Uint8List _shrink(Uint8List mask, int w, int h, int r) {
  final rows = Uint8List(mask.length), out = Uint8List(mask.length);
  for (var y = 0; y < h; y++) {
    var run = 0;
    for (var x = 0; x < w; x++) {
      run = mask[y * w + x] == 1 ? run + 1 : 0;
      if (run > 2 * r) rows[y * w + x - r] = 1;
    }
  }
  for (var x = 0; x < w; x++) {
    var run = 0;
    for (var y = 0; y < h; y++) {
      run = rows[y * w + x] == 1 ? run + 1 : 0;
      if (run > 2 * r) out[(y - r) * w + x] = 1;
    }
  }
  return out;
}

Float32List _blur(Float32List s, int w, int h) {
  final out = Float32List(s.length);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      var sum = 0.0, count = 0;
      for (var b = max(0, y - 1); b <= min(h - 1, y + 1); b++) {
        for (var a = max(0, x - 1); a <= min(w - 1, x + 1); a++) {
          sum += s[b * w + a];
          count++;
        }
      }
      out[y * w + x] = sum / count;
    }
  }
  return out;
}

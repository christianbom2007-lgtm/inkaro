import 'dart:async';
import 'dart:collection';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'dart:ui' show Offset;

/// Finds the area around a pixel whose colour hardly changes.
///
/// Gaps up to twice [gap] pixels do not let it out. [open] tells whether it
/// reaches the edge of the picture.
({Uint8List mask, bool open})? floodArea(
  Uint8List rgba,
  int width,
  int height,
  int x,
  int y, {
  double tolerance = .2,
  int gap = 0,
}) {
  if (x < 0 || y < 0 || x >= width || y >= height) return null;
  final count = width * height;
  final seed = y * width + x;
  final r = rgba[seed * 4],
      g = rgba[seed * 4 + 1],
      b = rgba[seed * 4 + 2],
      a = rgba[seed * 4 + 3];
  final limit = tolerance.clamp(0.0, 1.0) * 255;
  final lines = Uint8List(count);
  for (var i = 0, o = 0; i < count; i++, o += 4) {
    if ((rgba[o] - r).abs() > limit ||
        (rgba[o + 1] - g).abs() > limit ||
        (rgba[o + 2] - b).abs() > limit ||
        (rgba[o + 3] - a).abs() > limit) {
      lines[i] = 1;
    }
  }
  var walls = gap > 0 ? _grow(lines, width, height, gap) : lines;
  // Whoever taps close to a line still means the area beside it.
  if (walls[seed] != 0) (walls, gap) = (lines, 0);
  var mask = Uint8List(count);
  var open = false;
  final queue = Queue<int>()..add(seed);
  mask[seed] = 1;
  while (queue.isNotEmpty) {
    final at = queue.removeLast();
    final row = at ~/ width * width;
    var left = at, right = at;
    while (left > row && walls[left - 1] == 0 && mask[left - 1] == 0) {
      mask[--left] = 1;
    }
    while (right < row + width - 1 &&
        walls[right + 1] == 0 &&
        mask[right + 1] == 0) {
      mask[++right] = 1;
    }
    if (left == row ||
        right == row + width - 1 ||
        row == 0 ||
        row == count - width) {
      open = true;
    }
    for (final step in [-width, width]) {
      if (left + step < 0 || right + step >= count) continue;
      for (var i = left + step; i <= right + step; i++) {
        if (walls[i] != 0 || mask[i] != 0) continue;
        mask[i] = 1;
        queue.add(i);
      }
    }
  }
  if (gap > 0) {
    // Back to the lines that were made thicker for the search.
    mask = _grow(mask, width, height, gap);
    for (var i = 0; i < count; i++) {
      if (lines[i] != 0) mask[i] = 0;
    }
  }
  // The soft edge of a line belongs to both sides.
  return (mask: _grow(mask, width, height, 1), open: open);
}

/// Widens what is set by [by] pixels to all sides.
Uint8List _grow(Uint8List mask, int width, int height, int by) {
  final across = Uint8List(mask.length), result = Uint8List(mask.length);
  for (var y = 0; y < height; y++) {
    var last = -by - 1;
    final row = y * width;
    for (var x = 0; x < width; x++) {
      if (mask[row + x] != 0) last = x;
      if (x - last <= by) across[row + x] = 1;
    }
    last = width + by + 1;
    for (var x = width - 1; x >= 0; x--) {
      if (mask[row + x] != 0) last = x;
      if (last - x <= by) across[row + x] = 1;
    }
  }
  for (var x = 0; x < width; x++) {
    var last = -by - 1;
    for (var y = 0; y < height; y++) {
      if (across[y * width + x] != 0) last = y;
      if (y - last <= by) result[y * width + x] = 1;
    }
    last = height + by + 1;
    for (var y = height - 1; y >= 0; y--) {
      if (across[y * width + x] != 0) last = y;
      if (last - y <= by) result[y * width + x] = 1;
    }
  }
  return result;
}

/// The outline of what is set as one closed line. Holes are reached by a way
/// there and back, which has no width and can not be seen.
List<Offset> outlineOf(Uint8List mask, int width, int height) {
  // Every edge between inside and outside, with the inside to its right.
  final wide = width + 1;
  final next = <int, List<int>>{};
  bool inside(int x, int y) =>
      x >= 0 && y >= 0 && x < width && y < height && mask[y * width + x] != 0;
  void edge(int from, int to) => (next[from] ??= []).add(to);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      if (mask[y * width + x] == 0) continue;
      final at = y * wide + x;
      if (!inside(x, y - 1)) edge(at, at + 1);
      if (!inside(x + 1, y)) edge(at + 1, at + 1 + wide);
      if (!inside(x, y + 1)) edge(at + 1 + wide, at + wide);
      if (!inside(x - 1, y)) edge(at + wide, at);
    }
  }
  final loops = <(double, List<Offset>)>[];
  while (next.isNotEmpty) {
    final start = next.keys.first;
    final loop = <Offset>[];
    var at = start, way = 0;
    var area = 0.0;
    do {
      final ways = next[at]!;
      // Where two corners touch, the one that turns right stays with itself.
      var pick = 0;
      if (ways.length > 1) {
        final right = way == 1
            ? wide
            : way == wide
            ? -1
            : way == -1
            ? -wide
            : 1;
        final index = ways.indexOf(at + right);
        if (index >= 0) pick = index;
      }
      final to = ways.removeAt(pick);
      if (ways.isEmpty) next.remove(at);
      final x = at % wide, y = at ~/ wide;
      area += x * (to ~/ wide) - (to % wide) * y;
      loop.add(Offset(x.toDouble(), y.toDouble()));
      way = to - at;
      at = to;
    } while (at != start);
    if (area.abs() / 2 >= 3) loops.add((area / 2, loop));
  }
  if (loops.isEmpty) return const [];
  loops.sort((a, b) => b.$1.compareTo(a.$1));
  for (var exact = .7; ; exact *= 1.6) {
    final lines = [
      for (final (_, loop) in loops) _simplify(_smooth(loop), exact),
    ];
    final total = lines.fold(0, (sum, e) => sum + e.length + 2);
    if (total > 6000 && exact < 12) continue;
    final result = <Offset>[...lines.first, lines.first.first];
    for (final hole in lines.skip(1)) {
      if (hole.length < 3) continue;
      result
        ..addAll(hole)
        ..add(hole.first)
        ..add(lines.first.first);
    }
    return result;
  }
}

/// Takes the steps of the pixels out of a closed line.
List<Offset> _smooth(List<Offset> loop) {
  if (loop.length < 12) return loop;
  var result = loop;
  for (var pass = 0; pass < 2; pass++) {
    final old = result;
    result = [
      for (var i = 0; i < old.length; i++)
        (old[i == 0 ? old.length - 1 : i - 1] +
                old[i] * 2 +
                old[i == old.length - 1 ? 0 : i + 1]) /
            4,
    ];
  }
  return result;
}

List<Offset> _simplify(List<Offset> line, double exact) {
  if (line.length < 4) return line;
  final keep = Uint8List(line.length);
  final half = line.length ~/ 2;
  keep[0] = keep[half] = keep[line.length - 1] = 1;
  final work = [(0, half), (half, line.length - 1)];
  while (work.isNotEmpty) {
    final (from, to) = work.removeLast();
    if (to - from < 2) continue;
    final a = line[from], way = line[to] - a;
    final length = way.distance;
    var most = exact, index = -1;
    for (var i = from + 1; i < to; i++) {
      final e = line[i] - a;
      final away = length < 1e-9
          ? e.distance
          : (e.dx * way.dy - e.dy * way.dx).abs() / length;
      if (away > most) (most, index) = (away, i);
    }
    if (index < 0) continue;
    keep[index] = 1;
    work
      ..add((from, index))
      ..add((index, to));
  }
  return [
    for (var i = 0; i < line.length; i++)
      if (keep[i] != 0) line[i],
  ];
}

/// Drags the colours of a picture along [path], like a finger does with chalk.
/// The picture has to be premultiplied and is changed itself.
void smudgePixels(
  Uint8List rgba,
  int width,
  int height,
  List<Offset> path, {
  required double radius,
  double strength = .6,
}) {
  if (path.length < 2 || radius < 1) return;
  final reach = radius.ceil(), size = reach * 2 + 1;
  final carried = Float32List(size * size * 4);
  final soft = Float32List(size * size);
  for (var y = 0; y < size; y++) {
    for (var x = 0; x < size; x++) {
      final away = Offset(x - reach + .0, y - reach + .0).distance / radius;
      soft[y * size + x] = away >= 1 ? 0 : pow(1 - away * away, 1.5).toDouble();
    }
  }
  void dab(Offset at, {required bool first}) {
    final left = at.dx.round() - reach, top = at.dy.round() - reach;
    for (var y = 0; y < size; y++) {
      final py = top + y;
      if (py < 0 || py >= height) continue;
      for (var x = 0; x < size; x++) {
        final px = left + x;
        if (px < 0 || px >= width) continue;
        final o = (py * width + px) * 4, c = (y * size + x) * 4;
        final much = soft[y * size + x] * strength;
        for (var k = 0; k < 4; k++) {
          final here = rgba[o + k].toDouble();
          if (first) {
            carried[c + k] = here;
            continue;
          }
          final mixed = here + (carried[c + k] - here) * much;
          rgba[o + k] = mixed.round();
          // The finger takes a little of it along.
          carried[c + k] += (mixed - carried[c + k]) * (1 - strength * .85);
        }
      }
    }
  }

  dab(path.first, first: true);
  final step = max(1.0, radius * .12);
  var rest = step;
  for (var i = 1; i < path.length; i++) {
    final from = path[i - 1], way = path[i] - from;
    final length = way.distance;
    for (; rest <= length; rest += step) {
      dab(from + way * (rest / length), first: false);
    }
    rest -= length;
  }
}

Future<ui.Image> imageOfPixels(Uint8List rgba, int width, int height) {
  final done = Completer<ui.Image>();
  ui.decodeImageFromPixels(
    rgba,
    width,
    height,
    ui.PixelFormat.rgba8888,
    done.complete,
  );
  return done.future;
}

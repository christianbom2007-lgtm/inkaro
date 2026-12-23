import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:butterfly/services/sheet_finder.dart';
import 'package:flutter/painting.dart' show Offset;
import 'package:image/image.dart' as img;

/// How a photographed sheet looks in the end.
enum ScanLook {
  photo('Foto'),
  document('Dokument'),
  blackWhite('Schwarz-weiß'),
  dark('Dunkel');

  final String label;
  const ScanLook(this.label);
}

/// The pixels of a picture as RGBA, which can be handed to another isolate.
class Pixels {
  final int width, height;
  final Uint8List rgba;
  const Pixels(this.width, this.height, this.rgba);

  /// Reads a file and turns it upright. Very large photos are made smaller.
  static Future<Pixels> decode(Uint8List bytes, {int longest = 4096}) async {
    final codec = await ui.instantiateImageCodecWithSize(
      await ui.ImmutableBuffer.fromUint8List(bytes),
      getTargetSize: (width, height) {
        final scale = longest / max(width, height);
        if (scale >= 1) return const ui.TargetImageSize();
        return ui.TargetImageSize(
          width: max(1, (width * scale).round()),
          height: max(1, (height * scale).round()),
        );
      },
    );
    try {
      final image = (await codec.getNextFrame()).image;
      try {
        return await fromImage(image);
      } finally {
        image.dispose();
      }
    } finally {
      codec.dispose();
    }
  }

  static Future<Pixels> fromImage(ui.Image image) async {
    final data = await image.toByteData(
      format: ui.ImageByteFormat.rawStraightRgba,
    );
    return Pixels(image.width, image.height, data!.buffer.asUint8List());
  }

  Future<ui.Image> toImage() async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(rgba);
    final descriptor = ui.ImageDescriptor.raw(
      buffer,
      width: width,
      height: height,
      pixelFormat: ui.PixelFormat.rgba8888,
    );
    final codec = await descriptor.instantiateCodec();
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
      descriptor.dispose();
      buffer.dispose();
    }
  }

  bool get isOpaque {
    for (var i = 3; i < rgba.length; i += 4) {
      if (rgba[i] != 255) return false;
    }
    return true;
  }

  /// A small file: JPEG, or PNG where parts are transparent.
  ({Uint8List bytes, String extension}) encode() {
    final image = img.Image.fromBytes(
      width: width,
      height: height,
      bytes: rgba.buffer,
      bytesOffset: rgba.offsetInBytes,
      numChannels: 4,
    );
    return isOpaque
        ? (bytes: img.encodeJpg(image, quality: 88), extension: 'jpg')
        : (bytes: img.encodePng(image), extension: 'png');
  }
}

/// Four corners, clockwise from the top left, as fractions of the picture.
class Corners {
  final List<Offset> points;
  const Corners(this.points);

  static const full = Corners([
    Offset(0, 0),
    Offset(1, 0),
    Offset(1, 1),
    Offset(0, 1),
  ]);

  Offset get center =>
      points.reduce((a, b) => a + b) / points.length.toDouble();

  Corners replace(int index, Offset point) =>
      Corners([...points]..[index] = point);

  /// Corners in this order never cross each other.
  bool get isConvex {
    for (var i = 0; i < 4; i++) {
      final a = points[i], b = points[(i + 1) % 4], c = points[(i + 2) % 4];
      final cross =
          (b.dx - a.dx) * (c.dy - b.dy) - (b.dy - a.dy) * (c.dx - b.dx);
      if (cross < 1e-4) return false;
    }
    return true;
  }
}

/// Cuts out the area between [corners] and pulls it straight.
Future<Pixels> straighten(
  Pixels source,
  Corners corners, {
  ScanLook look = ScanLook.photo,
  int quarterTurns = 0,
  int longest = 3200,
  bool sheet = false,
}) => Isolate.run(() {
  var result = warp(
    source,
    corners,
    longest: longest,
    ratio: sheet ? sheetRatio(source, corners) : null,
  );
  if (look != ScanLook.photo) result = clean(result, look);
  for (var i = 0; i < quarterTurns % 4; i++) {
    result = _turn(result);
  }
  return result;
});

/// The sheet on a photo, and whether it is safe to cut it out without asking.
typedef SheetOnPhoto = ({Corners corners, bool sure});

Future<SheetOnPhoto?> searchSheet(Pixels source) => Isolate.run(() {
  final rough = _search(source);
  if (rough == null) return null;
  return (
    // What is found from a bad start is a good start for the second time.
    corners: refineSheet(source, refineSheet(source, rough.corners)),
    sure: rough.score >= SheetFinder.sure,
  );
});

Future<Corners?> findSheet(Pixels source) async =>
    (await searchSheet(source))?.corners;

/// Looks for the sheet of paper on a photo. Null if none is clearly visible.
Corners? detectSheet(Pixels source) => _search(source)?.corners;

({Corners corners, double score})? _search(Pixels source) {
  final finder = SheetFinder.rgba(source.rgba, source.width, source.height);
  final found = finder.find();
  if (found == null) return null;
  return (corners: found.within(finder), score: found.score);
}

extension FoundSheetCorners on FoundSheet {
  Corners within(SheetFinder finder) => Corners([
    for (final e in corners)
      Offset((e.dx / finder.w).clamp(0, 1), (e.dy / finder.h).clamp(0, 1)),
  ]);
}

/// Mean brightness from 0 to 255.
double brightnessOf(Pixels source) {
  final step = max(1, source.rgba.length ~/ 4 ~/ 5000) * 4;
  var sum = 0, count = 0;
  for (var i = 0; i + 2 < source.rgba.length; i += step) {
    sum += source.rgba[i] * 3 + source.rgba[i + 1] * 6 + source.rgba[i + 2];
    count++;
  }
  return count == 0 ? 0 : sum / count / 10;
}

/// Measures the four edges again on a larger copy. The rough search is off by
/// a pixel or two of a small picture, which shows as a rim of the table.
Corners refineSheet(Pixels source, Corners rough) {
  final large = warp(source, Corners.full, longest: 1600);
  final w = large.width, h = large.height;
  var grey = Float32List(w * h);
  for (var i = 0; i < grey.length; i++) {
    final p = i * 4;
    grey[i] =
        large.rgba[p] * .3 + large.rgba[p + 1] * .59 + large.rgba[p + 2] * .11;
  }
  grey = _blur(grey, w, h);
  double at(Offset p) {
    final x = p.dx.round(), y = p.dy.round();
    if (x < 0 || y < 0 || x >= w || y >= h) return double.nan;
    return grey[y * w + x];
  }

  final corners = [for (final e in rough.points) Offset(e.dx * w, e.dy * h)];
  final reach = max(w, h) * .018;
  final lines = <(Offset, Offset)>[];
  for (var side = 0; side < 4; side++) {
    final a = corners[side], b = corners[(side + 1) % 4];
    final along = (b - a) / (b - a).distance;
    final inward = Offset(-along.dy, along.dx);
    // Paper is mostly brighter than the table, a screen or a cover darker.
    var turn = 0.0;
    for (var t = .1; t < .95; t += .05) {
      final base = Offset.lerp(a, b, t)!;
      final step =
          at(base + inward * (reach + 4)) - at(base - inward * (reach + 4));
      if (!step.isNaN) turn += step;
    }
    final sign = turn < 0 ? -1 : 1;
    // Where along each cut the picture turns from table to paper.
    var points = <(double, double)>[];
    for (var s = 0; s < 80; s++) {
      final t = .04 + .92 * s / 79;
      final base = Offset.lerp(a, b, t)!;
      var best = 0.0, where = double.nan;
      for (var d = -reach; d <= reach; d++) {
        final jump =
            (at(base + inward * (d + 2)) - at(base + inward * (d - 2))) * sign;
        if (jump > best) {
          best = jump;
          where = d;
        }
      }
      if (best > 10) points.add((t, where));
    }
    (double, double)? fit;
    for (var pass = 0; pass < 4 && points.length >= 12; pass++) {
      final n = points.length;
      final mt = points.fold(0.0, (e, p) => e + p.$1) / n;
      final md = points.fold(0.0, (e, p) => e + p.$2) / n;
      var tt = 0.0, td = 0.0;
      for (final (t, d) in points) {
        tt += (t - mt) * (t - mt);
        td += (t - mt) * (d - md);
      }
      final slope = tt < 1e-9 ? 0.0 : td / tt;
      final start = md - slope * mt;
      fit = (start, slope);
      final off = [for (final (t, d) in points) (d - start - slope * t).abs()];
      final limit = max(1.2, ([...off]..sort())[(n * .7).floor()] * 1.5);
      final kept = [
        for (final (i, p) in points.indexed)
          if (off[i] <= limit) p,
      ];
      if (kept.length == n) break;
      points = kept;
    }
    if (fit == null || points.length < 12) {
      lines.add((a, b));
    } else {
      // Two pixels inside the edge, where the paper is surely plain.
      final (start, slope) = fit;
      lines.add((a + inward * (start + 2), b + inward * (start + slope + 2)));
    }
  }
  final result = <Offset>[];
  for (var i = 0; i < 4; i++) {
    final (a, b) = lines[(i + 3) % 4];
    final (c, d) = lines[i];
    final u = b - a, v = d - c;
    final det = u.dx * v.dy - u.dy * v.dx;
    if (det.abs() < 1e-6) return rough;
    final t = ((c.dx - a.dx) * v.dy - (c.dy - a.dy) * v.dx) / det;
    final p = a + u * t;
    result.add(Offset((p.dx / w).clamp(0, 1), (p.dy / h).clamp(0, 1)));
  }
  final refined = Corners(result);
  return refined.isConvex ? refined : rough;
}

/// Width divided by height of the real sheet. A photo taken at an angle
/// shortens one side, which can be worked out from the vanishing points
/// (Zhang and He, "Whiteboard scanning and image enhancement").
double sheetRatio(Pixels source, Corners corners) {
  final w = source.width, h = source.height;
  List<double> point(int i) => [
    (corners.points[i].dx - .5) * w,
    (corners.points[i].dy - .5) * h,
    1,
  ];
  double triple(List<double> a, List<double> b, List<double> c) =>
      (a[1] * b[2] - a[2] * b[1]) * c[0] +
      (a[2] * b[0] - a[0] * b[2]) * c[1] +
      (a[0] * b[1] - a[1] * b[0]) * c[2];
  final m1 = point(0), m2 = point(1), m4 = point(2), m3 = point(3);
  final k2 = triple(m1, m4, m3) / triple(m2, m4, m3);
  final k3 = triple(m1, m4, m2) / triple(m3, m4, m2);
  final n2 = [for (var i = 0; i < 3; i++) k2 * m2[i] - m1[i]];
  final n3 = [for (var i = 0; i < 3; i++) k3 * m3[i] - m1[i]];
  final size = max(w, h).toDouble();
  var focal = size;
  final both = n2[2] * n3[2];
  if (both.abs() > 1e-4) {
    final squared = -(n2[0] * n3[0] + n2[1] * n3[1]) / both;
    // Anything else than a usual lens means that the corners are inexact.
    if (squared > size * size * .36 && squared < size * size * 6) {
      focal = sqrt(squared);
    }
  }
  double length(List<double> n) =>
      sqrt((n[0] * n[0] + n[1] * n[1]) / (focal * focal) + n[2] * n[2]);
  final ratio = length(n2) / length(n3);
  if (!ratio.isFinite || ratio < .1 || ratio > 10) {
    return (corners.points[1].dx - corners.points[0].dx) *
        w /
        ((corners.points[3].dy - corners.points[0].dy) * h);
  }
  for (final paper in [1 / sqrt2, sqrt2]) {
    if ((ratio / paper - 1).abs() < .09) return paper;
  }
  return ratio;
}

Pixels warp(
  Pixels source,
  Corners corners, {
  int longest = 3200,
  double? ratio,
}) {
  final w = source.width, h = source.height;
  final p = [for (final e in corners.points) Point<double>(e.dx * w, e.dy * h)];
  var width = max(p[0].distanceTo(p[1]), p[3].distanceTo(p[2]));
  var height = max(p[0].distanceTo(p[3]), p[1].distanceTo(p[2]));
  if (ratio != null && ratio > 0) {
    if (width / height > ratio) {
      height = width / ratio;
    } else {
      width = height * ratio;
    }
  }
  final shrink = min(1.0, longest / max(width, height));
  final outW = max(1, (width * shrink).round());
  final outH = max(1, (height * shrink).round());

  // Projection of the unit square onto the four corners.
  final dx1 = p[1].x - p[2].x, dx2 = p[3].x - p[2].x;
  final dy1 = p[1].y - p[2].y, dy2 = p[3].y - p[2].y;
  final sx = p[0].x - p[1].x + p[2].x - p[3].x;
  final sy = p[0].y - p[1].y + p[2].y - p[3].y;
  final det = dx1 * dy2 - dx2 * dy1;
  final g = det == 0 ? 0.0 : (sx * dy2 - dx2 * sy) / det;
  final k = det == 0 ? 0.0 : (dx1 * sy - sx * dy1) / det;
  final a = p[1].x - p[0].x + g * p[1].x, b = p[3].x - p[0].x + k * p[3].x;
  final d = p[1].y - p[0].y + g * p[1].y, e = p[3].y - p[0].y + k * p[3].y;

  final from = source.rgba, to = Uint8List(outW * outH * 4);
  var o = 0;
  for (var y = 0; y < outH; y++) {
    final v = (y + .5) / outH;
    for (var x = 0; x < outW; x++) {
      final u = (x + .5) / outW;
      final q = g * u + k * v + 1;
      final px = ((a * u + b * v + p[0].x) / q - .5).clamp(0.0, w - 1.0);
      final py = ((d * u + e * v + p[0].y) / q - .5).clamp(0.0, h - 1.0);
      final x0 = px.toInt(), y0 = py.toInt();
      final x1 = x0 + 1 < w ? x0 + 1 : x0, y1 = y0 + 1 < h ? y0 + 1 : y0;
      final fx = px - x0, fy = py - y0;
      final i00 = (y0 * w + x0) * 4, i10 = (y0 * w + x1) * 4;
      final i01 = (y1 * w + x0) * 4, i11 = (y1 * w + x1) * 4;
      for (var c = 0; c < 4; c++) {
        final top = from[i00 + c] + (from[i10 + c] - from[i00 + c]) * fx;
        final low = from[i01 + c] + (from[i11 + c] - from[i01 + c]) * fx;
        to[o++] = (top + (low - top) * fy + .5).toInt();
      }
    }
  }
  return Pixels(outW, outH, to);
}

Pixels _turn(Pixels s) {
  final to = Uint8List(s.rgba.length);
  final from = Uint32List.sublistView(s.rgba), out = Uint32List.sublistView(to);
  for (var y = 0; y < s.height; y++) {
    for (var x = 0; x < s.width; x++) {
      out[x * s.height + (s.height - 1 - y)] = from[y * s.width + x];
    }
  }
  return Pixels(s.height, s.width, to);
}

/// Takes out shadows and the tint of the lamp: every part of the sheet is
/// measured against the paper around it.
Pixels clean(Pixels s, ScanLook look) {
  final w = s.width, h = s.height, from = s.rgba;
  final cell = max(8, max(w, h) ~/ 40);
  final cols = (w / cell).ceil(), rows = (h / cell).ceil();
  var paper = List.generate(3, (_) => Float32List(cols * rows));
  final step = max(1, cell ~/ 24);
  final histogram = Uint32List(256);
  for (var r = 0; r < rows; r++) {
    for (var c = 0; c < cols; c++) {
      for (var ch = 0; ch < 3; ch++) {
        histogram.fillRange(0, 256, 0);
        var count = 0;
        for (var y = r * cell; y < min(h, (r + 1) * cell); y += step) {
          for (var x = c * cell; x < min(w, (c + 1) * cell); x += step) {
            histogram[from[(y * w + x) * 4 + ch]]++;
            count++;
          }
        }
        var rest = (count * .15).floor(), value = 255;
        while (value > 0 && (rest -= histogram[value]) >= 0) {
          value--;
        }
        paper[ch][r * cols + c] = value.toDouble();
      }
    }
  }
  // Pictures and thick writing darken single cells, there the paper around
  // counts. First growing and then shrinking the light fills such holes, but
  // leaves the edge of a shadow where it is.
  paper = [for (final m in paper) _beyond(m, cols, rows)];
  final wide = cols + 2 * _rim, high = rows + 2 * _rim;
  for (final pick in <double Function(double, double)>[max, max, min, min]) {
    paper = [for (final m in paper) _around(m, wide, high, pick)];
  }

  final out = Uint8List(from.length);
  final levels = List.filled(3, 0.0);
  for (var y = 0; y < h; y++) {
    final gy = y / cell - .5 + _rim;
    final r0 = gy.toInt(), r1 = r0 + 1, fy = gy - r0;
    for (var x = 0; x < w; x++) {
      final gx = x / cell - .5 + _rim;
      final c0 = gx.toInt(), c1 = c0 + 1, fx = gx - c0;
      final i = (y * w + x) * 4;
      for (var ch = 0; ch < 3; ch++) {
        final m = paper[ch];
        final top =
            m[r0 * wide + c0] + (m[r0 * wide + c1] - m[r0 * wide + c0]) * fx;
        final low =
            m[r1 * wide + c0] + (m[r1 * wide + c1] - m[r1 * wide + c0]) * fx;
        final ground = max(24.0, top + (low - top) * fy);
        levels[ch] = from[i + ch] / ground;
      }
      // Everything close to the paper becomes plain and ink gets darker, while
      // its colour stays as strong as it was.
      final seen = levels[0] * .3 + levels[1] * .59 + levels[2] * .11;
      final wanted = ((seen - .3) / .6).clamp(0.0, 1.0);
      final colour = seen > .9 ? max(0.0, 1 - (seen - .9) * 20) : 1.0;
      for (var ch = 0; ch < 3; ch++) {
        levels[ch] = (wanted + (levels[ch] - seen) * colour).clamp(0.0, 1.0);
      }
      if (look == ScanLook.document) {
        for (var ch = 0; ch < 3; ch++) {
          out[i + ch] = (levels[ch] * 255).round();
        }
      } else {
        final light = levels[0] * .3 + levels[1] * .59 + levels[2] * .11;
        if (look == ScanLook.blackWhite) {
          final value = (((light - .45) / .3).clamp(0.0, 1.0) * 255).round();
          out[i] = out[i + 1] = out[i + 2] = value;
        } else {
          // Swaps light and dark but keeps the colour of the ink.
          const ground = [0x1f, 0x21, 0x26];
          for (var ch = 0; ch < 3; ch++) {
            final flipped = (1 - light + (levels[ch] - light)).clamp(0.0, 1.0);
            out[i + ch] = (ground[ch] + (245 - ground[ch]) * flipped).round();
          }
        }
      }
      out[i + 3] = from[i + 3];
    }
  }
  return Pixels(w, h, out);
}

const _rim = 2;

/// Continues the light beyond the edges of the sheet, as if it went on there.
Float32List _beyond(Float32List m, int cols, int rows) {
  final wide = cols + 2 * _rim, high = rows + 2 * _rim;
  final out = Float32List(wide * high);
  (int, int) mirror(int i, int n) {
    final edge = i.clamp(0, n - 1);
    return (edge, (2 * edge - i).clamp(0, n - 1));
  }

  for (var r = 0; r < high; r++) {
    final (er, mr) = mirror(r - _rim, rows);
    for (var c = 0; c < wide; c++) {
      final (ec, mc) = mirror(c - _rim, cols);
      final edge = m[er * cols + ec];
      out[r * wide + c] = max(0, 2 * edge - m[mr * cols + mc]);
    }
  }
  return out;
}

Float32List _around(
  Float32List m,
  int cols,
  int rows,
  double Function(double, double) pick,
) {
  final out = Float32List(m.length);
  for (var r = 0; r < rows; r++) {
    for (var c = 0; c < cols; c++) {
      var value = m[r * cols + c];
      for (var y = max(0, r - 1); y <= min(rows - 1, r + 1); y++) {
        for (var x = max(0, c - 1); x <= min(cols - 1, c + 1); x++) {
          value = pick(value, m[y * cols + x]);
        }
      }
      out[r * cols + c] = value;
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

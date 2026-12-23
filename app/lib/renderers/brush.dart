import 'dart:async';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'dart:ui';

import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter/animation.dart' show Curves;

/// Draws strokes that look like pencil, charcoal, chalk, watercolour or an
/// airbrush. A stroke is one band of triangles or one batch of soft dots, so
/// that a page full of them stays quick to paint.
class BrushPainter {
  static const _tile = 256;

  /// One tile of paper for each kind and strength. They repeat over the page
  /// and lie still on it, so that crossing strokes catch the same bumps.
  static final _papers = <(BrushKind, int), ui.Image>{};
  static final _loading = <(BrushKind, int), Future<void>>{};
  static ui.Image? _dot;
  static Future<void>? _loadingDot;

  static (BrushKind, int) _paperOf(BrushTip tip) =>
      (tip.kind, (tip.grain.clamp(0.0, 1.0) * 5).round());

  /// Must be done once before the first stroke. Later calls cost nothing.
  static Future<void> load(BrushTip tip) {
    if (tip.kind == BrushKind.airbrush) {
      return _loadingDot ??= _makeDot().then((e) => _dot = e);
    }
    final key = _paperOf(tip);
    return _loading[key] ??= _makePaper(key).then((e) => _papers[key] = e);
  }

  static bool isReady(BrushTip tip) => tip.kind == BrushKind.airbrush
      ? _dot != null
      : _papers.containsKey(_paperOf(tip));

  static Future<ui.Image> _decode(Uint8List pixels, int size) {
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      pixels,
      size,
      size,
      ui.PixelFormat.rgba8888,
      done.complete,
    );
    return done.future;
  }

  static Future<ui.Image> _makeDot() {
    const size = 64;
    final pixels = Uint8List(size * size * 4);
    for (var y = 0; y < size; y++) {
      for (var x = 0; x < size; x++) {
        final away =
            Offset(x + .5 - size / 2, y + .5 - size / 2).distance / (size / 2);
        final value = away >= 1 ? 0 : (pow(1 - away * away, 2) * 255).round();
        pixels.fillRange((y * size + x) * 4, (y * size + x) * 4 + 4, value);
      }
    }
    return _decode(pixels, size);
  }

  /// Bumps of [cell] pixels, the same at both edges of the tile.
  static double _bumps(Uint32List random, double x, double y, int cell) {
    final count = _tile ~/ cell;
    final gx = x / cell, gy = y / cell;
    final x0 = gx.floor(), y0 = gy.floor();
    double at(int x, int y) =>
        random[(y % count) * 251 + (x % count) * 17 + cell * 7919 & 0xFFFF] /
        0xFFFFFFFF;
    double ease(double t) => t * t * (3 - 2 * t);
    final fx = ease(gx - x0), fy = ease(gy - y0);
    return lerpDouble(
      lerpDouble(at(x0, y0), at(x0 + 1, y0), fx),
      lerpDouble(at(x0, y0 + 1), at(x0 + 1, y0 + 1), fx),
      fy,
    )!;
  }

  static Future<ui.Image> _makePaper((BrushKind, int) key) {
    final (kind, level) = key;
    final chance = Random(kind.index + 3);
    final random = Uint32List.fromList([
      for (var i = 0; i < 0x10000; i++) chance.nextInt(0xFFFFFFFF),
    ]);
    final pixels = Uint8List(_tile * _tile * 4);
    final strength = level / 5;
    for (var y = 0; y < _tile; y++) {
      for (var x = 0; x < _tile; x++) {
        double n(int cell) => _bumps(random, x + 0.0, y + 0.0, cell);
        final (height, soft) = switch (kind) {
          BrushKind.pencil => (n(2) * .5 + n(4) * .5, .3),
          BrushKind.charcoal => (n(2) * .3 + n(4) * .35 + n(16) * .35, .36),
          BrushKind.chalk => (n(2) * .45 + n(8) * .55, .24),
          _ => (n(8) * .3 + n(32) * .7, .8),
        };
        // The deeper a dent, the more pressure would be needed to fill it.
        final edge = lerpDouble(.08, .74, strength)!;
        final filled = ((height - edge) / soft + .5).clamp(0.0, 1.0);
        final value = (filled * 255).round();
        pixels.fillRange((y * _tile + x) * 4, (y * _tile + x) * 4 + 4, value);
      }
    }
    return _decode(pixels, _tile);
  }

  /// Size of a pixel of the paper on the page.
  static double _scaleOf(BrushKind kind) => switch (kind) {
    BrushKind.pencil => .45,
    BrushKind.watercolor => 1.2,
    _ => .6,
  };

  static Shader? _paper(BrushTip tip) {
    final image = _papers[_paperOf(tip)];
    if (image == null) {
      unawaited(load(tip));
      return null;
    }
    final scale = _scaleOf(tip.kind);
    return ImageShader(
      image,
      TileMode.repeated,
      TileMode.repeated,
      _scaled(scale),
      filterQuality: FilterQuality.medium,
    );
  }

  final BrushTip tip;
  final Rect bounds;
  final Vertices? _band;
  final Vertices? _fill;
  final Float32List? _places, _pieces;
  final Int32List? _shades;

  BrushPainter._(
    this.tip,
    this.bounds, [
    this._band,
    this._fill,
    this._places,
    this._pieces,
    this._shades,
  ]);

  void dispose() {
    _band?.dispose();
    _fill?.dispose();
  }

  /// Works out a stroke. [outline] are the bounds of its path.
  factory BrushPainter(
    List<PathPoint> points, {
    required BrushTip tip,
    required double width,
    required double thinning,
    required double streamline,
    required double taper,
    required Color color,
    required Rect outline,
  }) {
    if (tip.kind == BrushKind.watercolor) {
      return BrushPainter._(tip, outline.inflate(width * .1));
    }
    final airbrush = tip.kind == BrushKind.airbrush;
    final line = _follow(
      points,
      step: airbrush ? max(width * .09, .5) : max(width * .22, .7),
      streamline: streamline,
    );
    final reach = taperReach(line.length * 1.0, width / _stepOf(line), taper);
    double radius(int i, _Spot e) {
      final tilted = 1 + e.tilt * tip.tilt * (airbrush ? 1.2 : 5);
      final pressed = 1 + thinning * (e.pressure - .5) * 1.4;
      return max(
        .2,
        width / 2 * tilted * pressed * taperAt(i, line.length, reach),
      );
    }

    double strength(_Spot e) {
      // The same lead over a wider area leaves less of it.
      final tilted = 1 - e.tilt * tip.tilt * .45;
      final pressed = lerpDouble(1, min(1, e.pressure * 1.5), tip.flow)!;
      return (pressed * tilted).clamp(0.0, 1.0);
    }

    final rgb = color.toARGB32() & 0xFFFFFF;
    int shade(double alpha) =>
        (alpha * color.a * 255).round().clamp(0, 255) << 24 | rgb;
    if (airbrush) {
      final places = Float32List(line.length * 4),
          pieces = Float32List(line.length * 4),
          shades = Int32List(line.length);
      var bounds = outline;
      for (final (i, e) in line.indexed) {
        final r = radius(i, e) * lerpDouble(1.05, 1.7, tip.softness)!;
        places
          ..[i * 4] = r / 32
          ..[i * 4 + 2] = e.at.dx - r
          ..[i * 4 + 3] = e.at.dy - r;
        pieces
          ..[i * 4 + 2] = 64
          ..[i * 4 + 3] = 64;
        shades[i] = shade(strength(e) * .16);
        bounds = bounds.expandToInclude(
          Rect.fromCircle(center: e.at, radius: r),
        );
      }
      return BrushPainter._(tip, bounds, null, null, places, pieces, shades);
    }

    // Four points across: a soft edge, the full middle, a soft edge.
    final rows = <(Offset, Offset, double, double)>[];
    final chance = Random(points.length);
    final wobble = tip.kind == BrushKind.pencil ? .06 : .14;
    var uneven = .0;
    for (final (i, e) in line.indexed) {
      uneven = uneven * .7 + (chance.nextDouble() - .5) * wobble * .6;
      final r = radius(i, e) * (1 + uneven);
      final alpha = strength(e);
      final along = e.along;
      void end(List<double> turns, double side) {
        for (final turn in turns) {
          rows.add((
            e.at + along * (side * r * sin(turn)),
            along,
            r * cos(turn),
            alpha,
          ));
        }
      }

      if (i == 0) end(const [1.5, 1.1, .6], -1);
      rows.add((e.at, along, r, alpha));
      if (i == line.length - 1) end(const [.6, 1.1, 1.5], 1);
    }
    final count = rows.length;
    final places = Float32List(count * 8), shades = Int32List(count * 4);
    final filled = Int32List(count * 4);
    final corners = Uint16List(max(0, count - 1) * 18);
    var bounds = outline;
    final edge = lerpDouble(.12, .75, tip.softness)!;
    for (final (i, (at, along, r, alpha)) in rows.indexed) {
      final across = Offset(-along.dy, along.dx);
      for (final (j, side) in [-1.0, edge - 1, 1 - edge, 1.0].indexed) {
        final place = at + across * (side * r);
        places
          ..[i * 8 + j * 2] = place.dx
          ..[i * 8 + j * 2 + 1] = place.dy;
        final inside = j == 1 || j == 2;
        shades[i * 4 + j] = shade(inside ? alpha : 0);
        // Pressing hard also fills the dents of the paper.
        filled[i * 4 + j] = shade(inside ? pow(alpha, 5) * .55 : 0);
      }
      bounds = bounds.expandToInclude(Rect.fromCircle(center: at, radius: r));
      if (i == count - 1) break;
      for (var j = 0; j < 3; j++) {
        final a = i * 4 + j, o = i * 18 + j * 6;
        corners
          ..[o] = a
          ..[o + 1] = a + 1
          ..[o + 2] = a + 4
          ..[o + 3] = a + 1
          ..[o + 4] = a + 5
          ..[o + 5] = a + 4;
      }
    }
    Vertices band(Int32List colors) => Vertices.raw(
      VertexMode.triangles,
      places,
      textureCoordinates: places,
      colors: colors,
      indices: corners,
    );
    return BrushPainter._(tip, bounds, band(shades), band(filled));
  }

  void paint(Canvas canvas, Path? path, Color color, double width) {
    switch (tip.kind) {
      case BrushKind.watercolor:
        if (path != null) _wash(canvas, path, color, width);
      case BrushKind.airbrush:
        final dot = _dot;
        if (dot == null) {
          unawaited(load(tip));
          return;
        }
        canvas.drawRawAtlas(
          dot,
          _places!,
          _pieces!,
          _shades,
          BlendMode.modulate,
          null,
          Paint()..filterQuality = FilterQuality.low,
        );
      default:
        final paper = _paper(tip);
        canvas.drawVertices(
          _band!,
          paper == null ? BlendMode.dst : BlendMode.modulate,
          Paint()..shader = paper,
        );
        if (paper != null) {
          canvas.drawVertices(_fill!, BlendMode.dst, Paint());
        }
    }
  }

  /// Water carries the colour to the edge, where it dries darker.
  void _wash(Canvas canvas, Path path, Color color, double width) {
    canvas.saveLayer(
      bounds,
      Paint()
        ..color = Color.fromRGBO(
          0,
          0,
          0,
          color.a * lerpDouble(.85, .4, tip.flow)!,
        ),
    );
    final soft = max(.2, width * .04 * tip.softness);
    canvas
      ..drawPath(
        path,
        Paint()
          ..color = color.withValues(alpha: .95)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, soft),
      )
      // Blurred, the same shape takes away less at the edge than inside.
      ..drawPath(
        path,
        Paint()
          ..color = const Color(0x8C000000)
          ..blendMode = BlendMode.dstOut
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, max(.5, width * .1)),
      );
    if (_paper(tip) case final paper? when tip.grain > 0) {
      canvas.drawPath(
        path,
        Paint()
          ..shader = paper
          ..colorFilter = ColorFilter.mode(
            Color.fromRGBO(0, 0, 0, tip.grain * .5),
            BlendMode.dstIn,
          )
          ..blendMode = BlendMode.dstOut,
      );
    }
    canvas.restore();
  }
}

Float64List _scaled(double value) => Float64List(16)
  ..[0] = value
  ..[5] = value
  ..[10] = 1
  ..[15] = 1;

/// The distance between two spots.
double _stepOf(List<_Spot> line) =>
    line.length < 2 ? 1 : max(1e-6, (line[1].at - line[0].at).distance);

/// Over how much of a stroke of [length] an end gets thin.
double taperReach(double length, double width, double taper) =>
    min(length * .48, taper.clamp(0.0, 1.0) * width * 16);

double taperAt(num at, num length, double reach) => reach <= 0
    ? 1
    : Curves.easeOut.transform(
        (min(at, length - 1 - at) / reach).clamp(0.0, 1.0).toDouble(),
      );

class _Spot(
  final Offset at,
  final Offset along,
  final double pressure,
  final double tilt,
);

/// Goes along a stroke in even steps, without its corners and jumps.
List<_Spot> _follow(
  List<PathPoint> points, {
  required double step,
  required double streamline,
}) {
  final calm = 1 - streamline.clamp(0.0, 1.0) * .75;
  final places = <Offset>[], presses = <double>[], tilts = <double>[];
  var at = Offset(points.first.x, points.first.y);
  var pressure = points.first.pressure, tilt = points.first.tilt ?? 0;
  var length = 0.0;
  for (final (i, e) in points.indexed) {
    final target = Offset(e.x, e.y);
    final next = i == points.length - 1
        ? target
        : Offset.lerp(at, target, calm)!;
    if (i > 0 && (next - at).distance < step * .2 && i < points.length - 1) {
      continue;
    }
    length += (next - at).distance;
    at = next;
    pressure = lerpDouble(pressure, e.pressure, .5)!;
    tilt = lerpDouble(tilt, e.tilt ?? 0, .4)!;
    places.add(at);
    presses.add(pressure);
    tilts.add(tilt);
  }
  if (places.length < 2 || length == 0) {
    return [
      _Spot(places.first, const Offset(1, 0), presses.first, tilts.first),
    ];
  }
  // The corners of the triangles are counted with sixteen bits.
  final even = max(step, length / 12000);
  final result = <_Spot>[];
  var rest = 0.0;
  Offset place(int i) => places[i.clamp(0, places.length - 1)];
  var along = const Offset(1, 0);
  for (var i = 0; i < places.length - 1; i++) {
    final a = place(i - 1), b = place(i), c = place(i + 1), d = place(i + 2);
    final distance = (c - b).distance;
    if (distance == 0) continue;
    for (; rest < distance; rest += even) {
      final t = rest / distance, t2 = t * t, t3 = t2 * t;
      final at =
          (b * 2 +
              (c - a) * t +
              (a * 2 - b * 5 + c * 4 - d) * t2 +
              (b * 3 - a - c * 3 + d) * t3) /
          2;
      final direction =
          ((c - a) +
              (a * 2 - b * 5 + c * 4 - d) * (2 * t) +
              (b * 3 - a - c * 3 + d) * (3 * t2)) /
          2;
      if (direction.distance > 1e-6) along = direction / direction.distance;
      result.add(
        _Spot(
          at,
          along,
          lerpDouble(presses[i], presses[i + 1], t)!,
          lerpDouble(tilts[i], tilts[i + 1], t)!,
        ),
      );
    }
    rest -= distance;
  }
  result.add(_Spot(places.last, along, presses.last, tilts.last));
  return result;
}

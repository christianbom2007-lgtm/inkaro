import 'dart:math';

import 'package:butterfly/models/cover.dart';

/// How a picture on a title page is made. Every picture works in every style.
enum CoverStyle {
  flat('Flächig'),
  chalk('Tafel'),
  blueprint('Blaupause'),
  paper('Scherenschnitt'),
  print('Siebdruck');

  final String label;
  const CoverStyle(this.label);
}

enum Tone { shape, accent, ground }

List<int> _rgb(String hex) => [
  for (var i = 1; i < 7; i += 2) int.parse(hex.substring(i, i + 2), radix: 16),
];

String _mix(String a, String b, double t) {
  final x = _rgb(a), y = _rgb(b);
  return '#${[for (var i = 0; i < 3; i++) (x[i] + (y[i] - x[i]) * t).round().toRadixString(16).padLeft(2, '0')].join()}';
}

double coverLuminance(String hex) {
  final [r, g, b] = [
    for (final v in _rgb(hex))
      v / 255 <= .04045
          ? v / 255 / 12.92
          : pow((v / 255 + .055) / 1.055, 2.4).toDouble(),
  ];
  return .2126 * r + .7152 * g + .0722 * b;
}

/// The colours of [p] as they look in the style [style].
CoverPalette paletteIn(CoverPalette p, CoverStyle style) {
  const white = '#ffffff', black = '#000000';
  String darker(String color, double limit) {
    while (coverLuminance(color) > limit) {
      color = _mix(color, black, .12);
    }
    return color;
  }

  String lighter(String color, double limit) {
    while (coverLuminance(color) < limit) {
      color = _mix(color, white, .12);
    }
    return color;
  }

  // A pale accent is lost on light paper. Then a colour opposite to the shape
  // takes its place.
  String strong(double limit) {
    final [r, g, b] = _rgb(p.accent);
    if (max(r, max(g, b)) - min(r, min(g, b)) > 130 &&
        coverLuminance(p.accent) < .6) {
      return darker(p.accent, limit);
    }
    final shape = _rgb(p.shape);
    return shape[0] > shape[2] + 40 ? '#2b4a94' : '#d9552b';
  }

  return switch (style) {
    .flat => p,
    .chalk => CoverPalette(
      p.name,
      darker(
        _mix(_mix(_mix(p.shape, '#1f3a30', .55), black, .35), p.ground, .12),
        .03,
      ),
      lighter(p.shape, .34),
      lighter(p.accent, .62),
      '#f6f6f0',
    ),
    .blueprint => CoverPalette(
      p.name,
      darker(_mix(p.shape, p.ground, .1), .05),
      lighter(p.shape, .5),
      lighter(p.accent, .75),
      white,
    ),
    .paper => CoverPalette(
      p.name,
      _mix(_mix(p.shape, white, .86), p.ground, .05),
      darker(p.shape, .22),
      strong(.24),
      darker(p.shape, .03),
    ),
    .print => CoverPalette(
      p.name,
      _mix(_mix(p.shape, '#f4ecdc', .93), p.ground, .05),
      darker(p.shape, .2),
      strong(.22),
      '#1d1d24',
    ),
  };
}

/// Draws in the units of the group it is in. [mm] is the size of a millimetre
/// there, so that seams and shadows are the same everywhere.
class CoverArt {
  final CoverPalette p;
  final CoverStyle style;
  final StringBuffer b;
  final double mm;
  const CoverArt(this.p, this.style, this.b, [this.mm = 1]);

  String color(Tone tone) => switch (tone) {
    .shape => p.shape,
    .accent => p.accent,
    .ground => p.ground,
  };

  static String _n(num v) => v.toStringAsFixed(2);

  /// [element] is an open tag without its paint, such as `<path d="…"`.
  void draw(
    String element,
    String color, {
    double opacity = 1,
    double? width,
    String? shadow,
  }) {
    final cut = color == p.ground;
    // On a board nothing can be drawn in the colour of the board.
    if (cut && width != null && (style == .chalk || style == .blueprint)) {
      color = p.accent;
    }
    void put(
      String color,
      double opacity, {
      double? stroke,
      String? outline,
      double dx = 0,
      double dy = 0,
    }) {
      final paint = stroke == null
          ? 'fill="$color" fill-opacity="${_n(opacity)}"'
          : 'fill="none" stroke="$color" stroke-opacity="${_n(opacity)}" '
                'stroke-width="${_n(stroke)}" stroke-linecap="round" '
                'stroke-linejoin="round"';
      final moved = dx != 0 || dy != 0;
      if (moved) {
        b.write('<g transform="translate(${_n(dx * mm)} ${_n(dy * mm)})">');
      }
      b.write('$element $paint/>');
      if (moved) b.write('</g>');
    }

    switch (style) {
      case .flat:
        put(color, opacity, stroke: width);
      case .chalk:
        if (width == null) {
          put(color, cut ? 1 : opacity * .26);
          put(cut ? p.shape : color, .5 + opacity * .45, stroke: 2.3 * mm);
          put(cut ? p.shape : color, .35, stroke: 1 * mm, dx: .9, dy: -.7);
        } else {
          put(color, .5 + opacity * .5, stroke: max(width * .75, 1.5 * mm));
          put(color, .35, stroke: max(width * .3, .5 * mm), dx: .8, dy: .9);
        }
      case .blueprint:
        if (width == null) {
          put(color, cut ? 1 : opacity * .2);
          put(cut ? p.shape : color, .5 + opacity * .5, stroke: 1.6 * mm);
        } else {
          put(
            color,
            .45 + opacity * .5,
            stroke: (width * .6).clamp(1.1 * mm, 3.4 * mm),
          );
        }
      case .paper:
        if (!cut) {
          put('#000000', .07 * opacity, stroke: width, dx: 1.2, dy: 4.6);
          put('#000000', .12 * opacity, stroke: width, dx: .7, dy: 2.2);
        }
        // Light paper instead of see-through paper.
        put(_mix(p.ground, color, .35 + opacity * .65), 1, stroke: width);
      case .print:
        if (!cut) {
          put(
            color == p.accent ? p.shape : p.accent,
            .5 * opacity,
            stroke: width,
            dx: -2,
            dy: 1.7,
          );
        }
        put(color, cut ? 1 : .35 + opacity * .57, stroke: width);
    }
  }

  void fill(String d, [Tone tone = .shape, double opacity = 1]) =>
      draw('<path d="$d"', color(tone), opacity: opacity);

  void line(
    String d, [
    Tone tone = .shape,
    double width = 2,
    double opacity = 1,
  ]) => draw('<path d="$d"', color(tone), width: width, opacity: opacity);

  void dot(num x, num y, num r, [Tone tone = .shape, double opacity = 1]) =>
      draw(
        '<circle cx="${_n(x)}" cy="${_n(y)}" r="${_n(r)}"',
        color(tone),
        opacity: opacity,
      );

  void ring(num x, num y, num r, [Tone tone = .shape, double width = 2]) =>
      draw(
        '<circle cx="${_n(x)}" cy="${_n(y)}" r="${_n(r)}"',
        color(tone),
        width: width,
      );

  void box(
    num x,
    num y,
    num w,
    num h, [
    num radius = 1.5,
    Tone tone = .shape,
    double opacity = 1,
  ]) => draw(
    '<rect x="${_n(x)}" y="${_n(y)}" width="${_n(w)}" height="${_n(h)}" '
    'rx="${_n(radius)}"',
    color(tone),
    opacity: opacity,
  );

  void frame(
    num x,
    num y,
    num w,
    num h, [
    num radius = 1.5,
    Tone tone = .shape,
    double width = 2,
  ]) => draw(
    '<rect x="${_n(x)}" y="${_n(y)}" width="${_n(w)}" height="${_n(h)}" '
    'rx="${_n(radius)}"',
    color(tone),
    width: width,
  );

  void oval(
    num x,
    num y,
    num rx,
    num ry, [
    Tone tone = .shape,
    double? width,
  ]) => draw(
    '<ellipse cx="${_n(x)}" cy="${_n(y)}" rx="${_n(rx)}" ry="${_n(ry)}"',
    color(tone),
    width: width,
  );

  /// What lies behind the picture, on a page of [w] by [h] millimetres.
  void backdrop(double w, double h) {
    b.write('<rect width="${_n(w)}" height="${_n(h)}" fill="${p.ground}"/>');
    switch (style) {
      case .flat:
        break;
      case .chalk:
        // Where the board was wiped.
        for (final (x, y, a) in [(.3, .22, -12), (.72, .5, 9), (.35, .85, 5)]) {
          b.write(
            '<ellipse cx="${_n(w * x)}" cy="${_n(h * y)}" rx="${_n(w * .42)}" '
            'ry="${_n(h * .07)}" fill="#ffffff" fill-opacity=".03" '
            'transform="rotate($a ${_n(w * x)} ${_n(h * y)})"/>',
          );
        }
      case .blueprint:
        for (final (step, width) in [(w / 30, .18), (w / 6, .45)]) {
          final d = StringBuffer();
          for (var x = step; x < w; x += step) {
            d.write('M${_n(x)} 0V${_n(h)}');
          }
          for (var y = step; y < h; y += step) {
            d.write('M0 ${_n(y)}H${_n(w)}');
          }
          b.write(
            '<path d="$d" fill="none" stroke="${p.shape}" '
            'stroke-opacity=".28" stroke-width="$width"/>',
          );
        }
      case .paper:
        final y = h * .52;
        b.write(
          '<path d="M0 ${_n(y)}C${_n(w * .3)} ${_n(y - h * .07)} '
          '${_n(w * .6)} ${_n(y + h * .07)} ${_n(w)} ${_n(y - h * .02)}V0H0Z" '
          'fill="#ffffff" fill-opacity=".45"/>',
        );
      case .print:
        final step = w / 26;
        for (var i = 0; i < 13; i++) {
          for (var k = 0; k + i < 13; k++) {
            b.write(
              '<circle cx="${_n(w - step * (i + .5))}" '
              'cy="${_n(step * (k + .5))}" r="${_n(step * .4 * (1 - (i + k) / 14))}" '
              'fill="${p.shape}" fill-opacity=".3"/>',
            );
          }
        }
    }
  }
}

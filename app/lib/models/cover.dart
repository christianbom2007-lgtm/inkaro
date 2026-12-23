import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:butterfly/models/cover_art.dart';
import 'package:butterfly/models/cover_motifs.dart';
import 'package:butterfly/models/paper.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:butterfly_api/butterfly_text.dart' as text;
import 'package:dart_leap/dart_leap.dart';
import 'package:flutter_svg/flutter_svg.dart';

class CoverPalette {
  final String name, ground, shape, accent, ink;
  const CoverPalette(this.name, this.ground, this.shape, this.accent, this.ink);

  static const maxName = 24;
  static final _hex = RegExp(r'^#[0-9a-f]{6}$');

  /// Own colours. Null if they are not four plain ones, because they end up in
  /// a picture that is read again.
  static CoverPalette? own(String name, List<Color> colors) =>
      parse([name, for (final color in colors) _hexOf(color)]);

  static String _hexOf(Color color) =>
      '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

  static CoverPalette? parse(Object? json) {
    if (json is! List || json.length != 5 || json.any((e) => e is! String)) {
      return null;
    }
    final [name, ...colors] = json.cast<String>();
    if (!colors.every(_hex.hasMatch)) return null;
    final short = String.fromCharCodes(
      name.runes.where((e) => e >= 0x20 && e != 0x7F).take(maxName),
    ).trim();
    return CoverPalette(
      short.isEmpty ? 'Eigene' : short,
      colors[0],
      colors[1],
      colors[2],
      colors[3],
    );
  }

  List<String> get colors => [ground, shape, accent, ink];

  List<String> toJson() => [name, ...colors];

  @override
  bool operator ==(Object other) =>
      other is CoverPalette && listEquals(toJson(), other.toJson());

  @override
  int get hashCode => Object.hashAll(toJson());

  static const inkaro = CoverPalette(
    'Inkaro',
    '#161c2e',
    '#2f5fd0',
    '#ffffff',
    '#ffffff',
  );

  static const all = [
    inkaro,
    CoverPalette('Nacht', '#14161b', '#343d52', '#8fb0ff', '#ffffff'),
    CoverPalette('Tanne', '#10231f', '#1f7a63', '#b8f0d8', '#ffffff'),
    CoverPalette('Beere', '#2a1326', '#a13a7f', '#ffc2e6', '#ffffff'),
    CoverPalette('Glut', '#2b1512', '#c8502f', '#ffd0a6', '#ffffff'),
    CoverPalette('Violett', '#1d1736', '#6a4fd6', '#d5c9ff', '#ffffff'),
    CoverPalette('Marker', '#17181c', '#ffd60a', '#ffffff', '#ffffff'),
    CoverPalette('Himmel', '#dbe5fb', '#2f5fd0', '#161c2e', '#161c2e'),
    CoverPalette('Samt', '#2c2830', '#6b587c', '#f3bf4c', '#ffffff'),
    CoverPalette('Waldrand', '#f3eadb', '#2d493b', '#ff7f50', '#1c2f25'),
    CoverPalette('Hafen', '#1b274a', '#e7d7ba', '#f38c2b', '#ffffff'),
    CoverPalette('Kreide', '#f4f5f7', '#c3cad8', '#2f5fd0', '#161c2e'),
  ];
}

enum CoverGroup {
  patterns('Muster'),
  school('Schulfächer'),
  maths('Mathematik'),
  computing('Informatik'),
  business('Wirtschaft'),
  nature('Natur und Medizin'),
  engineering('Technik'),
  society('Gesellschaft');

  final String label;
  const CoverGroup(this.label);

  List<CoverDesign> get designs => [
    for (final design in CoverDesign.values)
      if (design.group == this || design.also == this) design,
  ];
}

enum CoverDesign {
  diamond('Karo'),
  tiles('Mosaik'),
  circles('Kreise'),
  waves('Wellen'),
  mountains('Berge'),
  triangles('Dreiecke'),
  stripes('Streifen'),
  dots('Punkte'),
  arcs('Bögen'),
  lines('Linien'),
  orbit('Umlauf'),
  scribble('Gekritzel'),
  steps('Stufen'),
  plain('Schlicht'),

  // Pictures for subjects. The names are only seen while choosing.
  curve('Analysis', .maths, .chalk),
  vectors('Lineare Algebra', .maths, .blueprint),
  bell('Statistik', .maths, .print),
  code('Programmieren', .computing, .flat, .school),
  tree('Algorithmen', .computing, .chalk),
  database('Datenbanken', .computing, .flat),
  network('Netzwerke', .computing, .flat),
  chart('Wirtschaft', .business, .flat, .school),
  accounts('Rechnungswesen', .business, .paper),
  plan('Projektplanung', .business, .flat),
  law('Recht', .society, .print),
  speech('Sprachen', .society, .flat, .school),
  physics('Physik', .nature, .chalk, .school),

  geometry('Geometrie', .maths, .blueprint),
  golden('Folgen und Reihen', .maths, .print),
  graphs('Diskrete Mathematik', .maths, .flat),
  logic('Logik', .maths, .blueprint, .computing),
  numbers('Zahlentheorie', .maths, .paper),
  integral('Integralrechnung', .maths, .chalk),

  operating('Betriebssysteme', .computing, .flat),
  packets('Rechnernetze', .computing, .blueprint),
  chip('Rechnerarchitektur', .computing, .blueprint),
  security('IT-Sicherheit', .computing, .flat),
  neurons('Künstliche Intelligenz', .computing, .chalk),
  browser('Webentwicklung', .computing, .paper),
  software('Softwaretechnik', .computing, .blueprint),
  automaton('Theoretische Informatik', .computing, .chalk),
  cloud('Verteilte Systeme', .computing, .paper),

  process('Geschäftsprozesse', .business, .blueprint, .computing),
  marketing('Marketing', .business, .print),
  finance('Finanzen', .business, .flat),
  economics('Volkswirtschaft', .business, .chalk),
  logistics('Logistik', .business, .print),
  strategy('Unternehmensführung', .business, .flat),
  staff('Personal', .business, .paper),

  chemistry('Chemie', .nature, .paper, .school),
  biology('Biologie', .nature, .print, .school),
  medicine('Medizin', .nature, .flat),
  psychology('Psychologie', .nature, .paper),
  pharmacy('Pharmazie', .nature, .print),
  environment('Umwelt', .nature, .paper),
  astronomy('Astronomie', .nature, .flat),

  mechanics('Maschinenbau', .engineering, .blueprint),
  electronics('Elektrotechnik', .engineering, .chalk),
  civil('Bauingenieurwesen', .engineering, .print),
  architecture('Architektur', .engineering, .blueprint),

  philosophy('Philosophie', .society, .paper, .school),
  pedagogy('Pädagogik', .society, .paper),
  sociology('Soziologie', .society, .print),
  politics('Politik', .society, .flat, .school),
  media('Medien', .society, .print),

  maths('Mathematik', .school, .chalk),
  german('Deutsch', .school, .paper),
  english('Englisch', .school, .print),
  french('Französisch', .school, .paper),
  spanish('Spanisch', .school, .print),
  latin('Latein', .school, .chalk),
  history('Geschichte', .school, .print, .society),
  geography('Erdkunde', .school, .paper, .nature),
  art('Kunst', .school, .print),
  music('Musik', .school, .flat),
  sport('Sport', .school, .flat),
  drama('Darstellendes Spiel', .school, .paper),
  religion('Religion', .school, .paper, .society),
  ethics('Ethik', .school, .flat),
  crafts('Technik und Werken', .school, .blueprint, .engineering),
  cooking('Hauswirtschaft', .school, .print),
  science('Sachunterricht', .school, .chalk);

  final String label;
  final CoverGroup group;

  /// The style that suits the picture, if no other is chosen.
  final CoverStyle style;

  /// Where else people look for it.
  final CoverGroup? also;
  const CoverDesign(
    this.label, [
    this.group = .patterns,
    this.style = .flat,
    this.also,
  ]);
}

/// A title page: a picture above, room for the name of the notebook below.
class Cover {
  final CoverDesign design;
  final CoverPalette palette;

  /// The cover has the size of the pages behind it.
  final Paper paper;

  final CoverStyle? _style;

  const Cover(
    this.design,
    this.palette, {
    this.paper = Paper.standardDark,
    this._style,
  });

  CoverStyle get style => _style ?? design.style;

  /// The colours as they are in this style.
  CoverPalette get colors => paletteIn(palette, style);

  static List<Cover> get all => [
    for (final palette in CoverPalette.all)
      for (final design in CoverDesign.values) Cover(design, palette),
  ];

  double get _w => paper.widthMm;
  double get _h => paper.heightMm;

  /// Height of the picture. The rest belongs to the title.
  double get _art => (_h * .64).roundToDouble();

  String toSvg() {
    final b = StringBuffer(
      '<svg xmlns="http://www.w3.org/2000/svg" '
      'width="${_w * unitsPerMm}" height="${_h * unitsPerMm}" '
      'viewBox="0 0 ${_w * unitsPerMm} ${_h * unitsPerMm}">'
      '<g transform="scale($unitsPerMm)">',
    );
    final p = colors, w = _w, h = _art;
    final art = CoverArt(p, style, b);
    String n(num v) => v.toStringAsFixed(2);
    void path(String d, String color, {double opacity = 1, double? stroke}) =>
        art.draw('<path d="$d"', color, opacity: opacity, width: stroke);
    void circle(num x, num y, num r, String color, {double opacity = 1}) =>
        art.draw(
          '<circle cx="${n(x)}" cy="${n(y)}" r="${n(r)}"',
          color,
          opacity: opacity,
        );
    art.backdrop(w, _h);
    final random = Random(design.index * 7 + 3);
    final cx = w / 2, cy = h / 2, unit = w / 6;
    switch (design) {
      case CoverDesign.diamond:
        final grid = StringBuffer();
        for (var x = 0.0; x <= w; x += unit / 2) {
          grid.write('M${n(x)} 0V${n(h)}');
        }
        for (var y = 0.0; y <= h; y += unit / 2) {
          grid.write('M0 ${n(y)}H${n(w)}');
        }
        path('$grid', p.shape, stroke: .5, opacity: .45);
        final r = unit * 1.75;
        path(
          'M${n(cx)} ${n(cy - r)}L${n(cx + r)} ${n(cy)}L${n(cx)} ${n(cy + r)}'
          'L${n(cx - r)} ${n(cy)}Z',
          p.shape,
        );
        final q = r * .5;
        path(
          'M${n(cx)} ${n(cy - q)}L${n(cx + q)} ${n(cy)}L${n(cx)} ${n(cy + q)}'
          'L${n(cx - q)} ${n(cy)}Z',
          p.accent,
        );
      case CoverDesign.tiles:
        for (var y = 0; y * unit < h; y++) {
          final size = min(unit, h - y * unit);
          for (var x = 0; x < 6; x++) {
            final l = x * unit, t = y * unit, kind = random.nextInt(5);
            final color = random.nextInt(4) == 0 ? p.accent : p.shape;
            if (size < unit) continue;
            if (kind == 0) {
              path('M${n(l)} ${n(t)}h${n(unit)}v${n(unit)}z', color);
            }
            if (kind == 1) circle(l + unit / 2, t + unit / 2, unit / 2, color);
            if (kind == 2) {
              path(
                'M${n(l)} ${n(t)}h${n(unit)}a${n(unit)} ${n(unit)} 0 0 1 '
                '${n(-unit)} ${n(unit)}z',
                color,
              );
            }
            if (kind == 3) {
              path(
                'M${n(l)} ${n(t)}h${n(unit)}v${n(unit)}h${n(-unit)}z',
                color,
                opacity: .35,
              );
            }
          }
        }
      case CoverDesign.circles:
        circle(w * .36, h * .42, w * .27, p.shape);
        circle(w * .68, h * .60, w * .21, p.accent, opacity: .88);
        circle(w * .74, h * .20, w * .08, p.shape, opacity: .6);
      case CoverDesign.waves:
        for (var i = 0; i < 7; i++) {
          final y = h * (.22 + i * .115), a = h * .06;
          path(
            'M0 ${n(y)}C${n(w * .25)} ${n(y - a * 2)} ${n(w * .3)} '
            '${n(y + a * 2)} ${n(w * .55)} ${n(y)}S${n(w * .85)} ${n(y - a * 2)} '
            '${n(w)} ${n(y - a * .3)}',
            i == 3 ? p.accent : p.shape,
            stroke: i == 3 ? 5 : 3.2,
          );
        }
      case CoverDesign.mountains:
        circle(w * .70, h * .28, w * .10, p.accent);
        path(
          'M0 ${n(h)}L${n(w * .34)} ${n(h * .38)}L${n(w * .72)} ${n(h)}Z',
          p.shape,
          opacity: .55,
        );
        path(
          'M${n(w * .25)} ${n(h)}L${n(w * .66)} ${n(h * .52)}L${n(w)} '
          '${n(h * .86)}V${n(h)}Z',
          p.shape,
        );
      case CoverDesign.triangles:
        final s = w / 5;
        for (var y = 0; (y + 1) * s <= h; y++) {
          for (var x = 0; x < 5; x++) {
            final l = x * s, t = y * s, up = random.nextBool();
            path(
              up
                  ? 'M${n(l)} ${n(t + s)}L${n(l + s)} ${n(t)}V${n(t + s)}Z'
                  : 'M${n(l)} ${n(t)}H${n(l + s)}L${n(l)} ${n(t + s)}Z',
              random.nextInt(6) == 0 ? p.accent : p.shape,
              opacity: [.35, .6, 1.0][random.nextInt(3)],
            );
          }
        }
      case CoverDesign.stripes:
        for (var i = 0; i < 6; i++) {
          final x = w * (.10 + i * .15);
          path(
            'M${n(x)} ${n(h * .86)}L${n(x + w * .16)} ${n(h * .16)}',
            i == 4 ? p.accent : p.shape,
            stroke: w * .065,
          );
        }
      case CoverDesign.dots:
        for (var y = 0; y < 9; y++) {
          for (var x = 0; x < 9; x++) {
            final px = w * (.1 + x * .1), py = h * (.1 + y * .1);
            final d = sqrt(pow(x - 4, 2) + pow(y - 4, 2));
            circle(
              px,
              py,
              max(1.2, w * .042 - d * 1.7),
              (x == 4 && y == 4) ? p.accent : p.shape,
            );
          }
        }
      case CoverDesign.arcs:
        for (var i = 0; i < 6; i++) {
          final r = w * (.44 - i * .07);
          path(
            'M${n(cx - r)} ${n(h * .86)}V${n(h * .62)}A${n(r)} ${n(r)} 0 0 1 '
            '${n(cx + r)} ${n(h * .62)}V${n(h * .86)}',
            i == 5 ? p.accent : p.shape,
            stroke: w * .032,
          );
        }
      case CoverDesign.lines:
        for (var i = 0; i < 26; i++) {
          final y = h * (.12 + i * .03);
          final l = w * (.12 + .10 * sin(i * .55).abs());
          final r = w * (.88 - .34 * cos(i * .31).abs());
          path(
            'M${n(l)} ${n(y)}H${n(r)}',
            i % 9 == 4 ? p.accent : p.shape,
            stroke: 2.4,
          );
        }
      case CoverDesign.orbit:
        for (var i = 1; i <= 4; i++) {
          final r = w * .095 * i;
          path(
            'M${n(cx - r)} ${n(cy)}a${n(r)} ${n(r)} 0 1 0 ${n(2 * r)} 0'
            'a${n(r)} ${n(r)} 0 1 0 ${n(-2 * r)} 0',
            p.shape,
            stroke: 1.6,
          );
          final a = i * 1.9;
          circle(
            cx + r * cos(a),
            cy + r * sin(a),
            w * .022,
            i == 3 ? p.accent : p.shape,
          );
        }
        circle(cx, cy, w * .05, p.accent);
      case CoverDesign.scribble:
        final d = StringBuffer('M${n(w * .16)} ${n(h * .70)}');
        for (var i = 1; i <= 9; i++) {
          d.write(
            'L${n(w * (.16 + i * .072))} '
            '${n(h * (i.isOdd ? .26 : .72) - (i % 3) * 6)}',
          );
        }
        path('$d', p.shape, stroke: w * .05);
        path('M${n(w * .16)} ${n(h * .86)}H${n(w * .84)}', p.accent, stroke: 4);
      case CoverDesign.steps:
        for (var i = 0; i < 6; i++) {
          final height = h * (.12 + i * .125);
          path(
            'M${n(w * .1 + i * w * .135)} ${n(h * .9)}v${n(-height)}'
            'h${n(w * .125)}v${n(height)}z',
            i == 5 ? p.accent : p.shape,
            opacity: i == 5 ? 1 : .4 + i * .12,
          );
        }
      case CoverDesign.curve:
        double f(double t) =>
            h * (.55 - .24 * sin(t * 5.2 + .4) * (1.1 - t * .5));
        final line = StringBuffer(), area = StringBuffer();
        for (var i = 0; i <= 60; i++) {
          final t = i / 60, x = w * (.08 + t * .84);
          line.write('${i == 0 ? 'M' : 'L'}${n(x)} ${n(f(t))}');
          if (i >= 26 && i <= 50) {
            area.write('${i == 26 ? 'M' : 'L'}${n(x)} ${n(f(t))}');
          }
        }
        final from = w * (.08 + 26 / 60 * .84), to = w * (.08 + 50 / 60 * .84);
        path('${area}L${n(to)} ${n(h * .82)}H${n(from)}Z', p.shape);
        path(
          'M${n(w * .08)} ${n(h * .82)}H${n(w * .92)}'
          'M${n(w * .14)} ${n(h * .90)}V${n(h * .14)}',
          p.shape,
          stroke: 2.2,
        );
        path('$line', p.accent, stroke: 5);
      case CoverDesign.vectors:
        final grid = StringBuffer();
        for (var i = -8; i <= 8; i++) {
          final d = i * w * .11;
          grid
            ..write(
              'M${n(cx + d - h * .2)} ${n(h * .9)}l${n(h * .4)} ${n(-h * .8)}',
            )
            ..write(
              'M${n(w * .06)} ${n(cy + d * .8 + w * .1)}L${n(w * .94)} ${n(cy + d * .8 - w * .1)}',
            );
        }
        b.write(
          '<clipPath id="feld"><rect x="${n(w * .08)}" y="${n(h * .1)}" '
          'width="${n(w * .84)}" height="${n(h * .8)}"/></clipPath>'
          '<g clip-path="url(#feld)">',
        );
        path('$grid', p.shape, stroke: .9, opacity: .6);
        b.write('</g>');
        void arrow(double x, double y, String color) {
          final x0 = w * .3, y0 = h * .72;
          final a = atan2(y - y0, x - x0), s = w * .055;
          path(
            'M${n(x0)} ${n(y0)}L${n(x - s * cos(a))} ${n(y - s * sin(a))}',
            color,
            stroke: 5,
          );
          path(
            'M${n(x)} ${n(y)}L${n(x - s * 1.5 * cos(a - .42))} ${n(y - s * 1.5 * sin(a - .42))}'
            'L${n(x - s * 1.5 * cos(a + .42))} ${n(y - s * 1.5 * sin(a + .42))}Z',
            color,
          );
        }
        arrow(w * .80, h * .62, p.shape);
        arrow(w * .44, h * .22, p.shape);
        arrow(w * .84, h * .20, p.accent);
      case CoverDesign.bell:
        double f(double t) =>
            h * (.80 - .58 * exp(-pow((t - .5) * 5.4, 2) / 2));
        for (var i = 0; i < 15; i++) {
          final t = (i + .5) / 15, top = f(t);
          path(
            'M${n(w * (.08 + i * .056))} ${n(h * .82)}V${n(top)}'
            'h${n(w * .046)}V${n(h * .82)}Z',
            p.shape,
            opacity: (i - 7).abs() <= 2 ? 1 : .45,
          );
        }
        final line = StringBuffer();
        for (var i = 0; i <= 60; i++) {
          line.write(
            '${i == 0 ? 'M' : 'L'}${n(w * (.08 + i / 60 * .84))} ${n(f(i / 60) - 5)}',
          );
        }
        path('$line', p.accent, stroke: 4.5);
      case CoverDesign.code:
        const rows = [
          [(0, 3)],
          [(1, 2), (4, 3)],
          [(1, 4)],
          [(2, 2), (5, 1), (7, 2)],
          [(2, 5)],
          [(3, 3), (7, 1)],
          [(2, 1)],
          [(1, 3), (5, 2)],
          [(0, 1)],
        ];
        for (final (y, row) in rows.indexed) {
          for (final (i, (start, length)) in row.indexed) {
            path(
              'M${n(w * (.16 + start * .072))} ${n(h * (.18 + y * .08))}'
              'h${n(w * (length * .072 - .03))}',
              (y == 3 && i == 0) || (y == 5 && i == 1) ? p.accent : p.shape,
              stroke: w * .032,
              opacity: i.isOdd ? .6 : 1,
            );
          }
        }
      case CoverDesign.tree:
        final nodes = [
          (.5, .18),
          (.28, .42),
          (.72, .42),
          (.16, .68),
          (.40, .68),
          (.60, .68),
          (.84, .68),
        ];
        for (var i = 1; i < nodes.length; i++) {
          final (x, y) = nodes[i];
          final (px, py) = nodes[(i - 1) ~/ 2];
          final found = i == 2 || i == 5;
          path(
            'M${n(w * px)} ${n(h * py)}L${n(w * x)} ${n(h * y)}',
            found ? p.accent : p.shape,
            stroke: found ? 4 : 2.4,
          );
        }
        for (final (i, (x, y)) in nodes.indexed) {
          final found = i == 0 || i == 2 || i == 5;
          circle(w * x, h * y, w * .058, found ? p.accent : p.shape);
        }
      case CoverDesign.database:
        for (var i = 2; i >= 0; i--) {
          final t = h * (.24 + i * .19), r = w * .27, e = h * .055;
          path(
            'M${n(cx - r)} ${n(t)}V${n(t + h * .15)}A${n(r)} ${n(e)} 0 0 0 '
            '${n(cx + r)} ${n(t + h * .15)}V${n(t)}Z',
            p.shape,
            opacity: 1 - i * .22,
          );
          art.draw(
            '<ellipse cx="${n(cx)}" cy="${n(t)}" rx="${n(r)}" ry="${n(e)}"',
            i == 0 ? p.accent : p.shape,
          );
        }
      case CoverDesign.network:
        final nodes = [
          (.50, .48),
          (.20, .24),
          (.52, .15),
          (.82, .28),
          (.86, .62),
          (.60, .82),
          (.24, .74),
          (.12, .50),
        ];
        const links = [
          (0, 1),
          (0, 2),
          (0, 3),
          (0, 4),
          (0, 5),
          (0, 6),
          (1, 2),
          (3, 4),
          (5, 6),
          (6, 7),
          (1, 7),
        ];
        for (final (from, to) in links) {
          path(
            'M${n(w * nodes[from].$1)} ${n(h * nodes[from].$2)}'
            'L${n(w * nodes[to].$1)} ${n(h * nodes[to].$2)}',
            p.shape,
            stroke: 2.2,
            opacity: .7,
          );
        }
        for (final (i, (x, y)) in nodes.indexed) {
          circle(
            w * x,
            h * y,
            w * (i == 0 ? .085 : .038 + i % 3 * .012),
            i == 0 ? p.accent : p.shape,
          );
        }
      case CoverDesign.chart:
        const bars = [.22, .34, .28, .46, .52, .66];
        final line = StringBuffer();
        for (final (i, value) in bars.indexed) {
          final x = w * (.12 + i * .132);
          path(
            'M${n(x)} ${n(h * .86)}V${n(h * (.86 - value * .8))}'
            'h${n(w * .09)}V${n(h * .86)}Z',
            p.shape,
            opacity: .5 + i * .1,
          );
          line.write(
            '${i == 0 ? 'M' : 'L'}${n(x + w * .045)} ${n(h * (.76 - value * .92))}',
          );
        }
        path('$line', p.accent, stroke: 5);
      case CoverDesign.accounts:
        for (final (i, (x, y)) in [
          (.10, .16),
          (.55, .16),
          (.10, .54),
          (.55, .54),
        ].indexed) {
          final l = w * x, t = h * y, s = w * .35;
          path(
            'M${n(l)} ${n(t)}h${n(s)}M${n(l + s / 2)} ${n(t)}v${n(h * .28)}',
            i == 1 ? p.accent : p.shape,
            stroke: 4,
          );
          for (var row = 0; row < 3; row++) {
            for (final side in [0, 1]) {
              if ((row + side + i) % 3 == 0) continue;
              path(
                'M${n(l + side * s * .56 + s * .04)} ${n(t + h * (.07 + row * .07))}'
                'h${n(s * .34)}',
                p.shape,
                stroke: 3,
                opacity: .6,
              );
            }
          }
        }
      case CoverDesign.plan:
        for (final (i, (start, length)) in [
          (.0, .30),
          (.18, .28),
          (.34, .24),
          (.34, .44),
          (.62, .22),
        ].indexed) {
          path(
            'M${n(w * (.14 + start * .86))} ${n(h * (.22 + i * .145))}'
            'h${n(w * length * .8)}',
            i == 3 ? p.accent : p.shape,
            stroke: w * .06,
          );
        }
        path(
          'M${n(w * .60)} ${n(h * .10)}V${n(h * .92)}',
          p.accent,
          stroke: 1.4,
          opacity: .6,
        );
      case CoverDesign.law:
        path(
          'M${n(cx)} ${n(h * .16)}V${n(h * .84)}M${n(w * .32)} ${n(h * .86)}H${n(w * .68)}'
          'M${n(w * .2)} ${n(h * .28)}H${n(w * .8)}',
          p.shape,
          stroke: 6,
        );
        for (final (i, x) in [w * .2, w * .8].indexed) {
          final r = w * .13, y = h * .58;
          path(
            'M${n(x)} ${n(h * .28)}L${n(x - r)} ${n(y)}M${n(x)} ${n(h * .28)}L${n(x + r)} ${n(y)}',
            p.shape,
            stroke: 2,
          );
          path(
            'M${n(x - r)} ${n(y)}A${n(r)} ${n(r)} 0 0 0 ${n(x + r)} ${n(y)}Z',
            i == 1 ? p.accent : p.shape,
          );
        }
        circle(cx, h * .16, w * .035, p.accent);
      case CoverDesign.speech:
        void bubble(double l, double t, double s, String color, bool right) {
          final high = s * .62, r = s * .16;
          path(
            'M${n(l + r)} ${n(t)}h${n(s - 2 * r)}a${n(r)} ${n(r)} 0 0 1 ${n(r)} ${n(r)}'
            'v${n(high - 2 * r)}a${n(r)} ${n(r)} 0 0 1 ${n(-r)} ${n(r)}h${n(-s + 2 * r)}'
            'a${n(r)} ${n(r)} 0 0 1 ${n(-r)} ${n(-r)}v${n(-high + 2 * r)}'
            'a${n(r)} ${n(r)} 0 0 1 ${n(r)} ${n(-r)}z',
            color,
          );
          final x = right ? l + s * .72 : l + s * .16;
          path(
            'M${n(x)} ${n(t + high - 1)}h${n(s * .16)}'
            'L${n(right ? x + s * .16 : x)} ${n(t + high * 1.3)}Z',
            color,
          );
        }
        bubble(w * .10, h * .14, w * .52, p.shape, false);
        bubble(w * .42, h * .48, w * .46, p.accent, true);
      case CoverDesign.physics:
        for (var i = 0; i < 3; i++) {
          b.write('<g transform="rotate(${i * 60} ${n(cx)} ${n(cy)})">');
          art.draw(
            '<ellipse cx="${n(cx)}" cy="${n(cy)}" rx="${n(w * .38)}" '
            'ry="${n(w * .14)}"',
            p.shape,
            width: 4,
          );
          b.write('</g>');
          final a = i * pi / 3, t = 1.0 + i * 2.1;
          final ex = w * .38 * cos(t), ey = w * .14 * sin(t);
          circle(
            cx + ex * cos(a) - ey * sin(a),
            cy + ex * sin(a) + ey * cos(a),
            w * .026,
            p.accent,
          );
        }
        circle(cx, cy, w * .065, p.accent);
      case CoverDesign.plain:
        path('M0 0H${n(w * .09)}V${n(_h)}H0Z', p.shape);
      default:
        // Every subject has the same field, centred with some air around it.
        final scale = min(w * .84 / 100, h * .86 / 90);
        b.write(
          '<g transform="translate(${n(cx - 50 * scale)} '
          '${n(h * .54 - 45 * scale)}) scale(${scale.toStringAsFixed(4)})">',
        );
        drawMotif(design, CoverArt(p, style, b, 1 / scale));
        b.write('</g>');
    }
    if (design != CoverDesign.plain) {
      path('M${n(w * .1)} ${n(_h * .70)}h${n(w * .12)}', p.accent, stroke: 2);
    }
    return (b..write('</g></svg>')).toString();
  }

  SRGBColor _color(String hex) =>
      SRGBColor(0xFF000000 | int.parse(hex.substring(1), radix: 16));

  /// The first page of a notebook called [title]. The title is normal text,
  /// so it can be changed like any other.
  DocumentPage toPage(String title) => DocumentPage(
    backgrounds: [
      Background.svg(
        source: UriData.fromBytes(
          utf8.encode(toSvg()),
          mimeType: 'image/svg+xml',
        ).toString(),
        width: _w * unitsPerMm,
        height: _h * unitsPerMm,
        extra: {
          'papier': 'titelblatt',
          'dunkel': coverLuminance(colors.ground) < .3,
        },
      ),
    ],
    areas: [paper.toArea('Titelblatt')],
    layers: [
      DocumentLayer(
        id: createUniqueId(),
        content: [
          if (title.isNotEmpty)
            PadElement.text(
              id: createUniqueId(),
              position: Point(_w * .1 * unitsPerMm, _h * .73 * unitsPerMm),
              constraint: ElementConstraint(size: _w * .8 * unitsPerMm),
              foreground: _color(colors.ink),
              area: text.TextArea(
                paragraph: text.TextParagraph(
                  textSpans: [
                    text.InlineSpan.text(
                      text: title,
                      property: text.SpanProperty.defined(
                        size: _w * .30,
                        color: _color(colors.ink),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    ],
  );

  static final _images = <String, Future<Uint8List>>{};

  /// A small picture for lists.
  Future<Uint8List> toImage([int width = 360]) => _images.putIfAbsent(
    '${design.name}/${palette.colors.join()}/${style.name}/${paper.landscape}/$width',
    () => renderSvg(toSvg(), width),
  );
}

/// Whether a notebook starts with a title page.
bool hasCover(NoteData data) {
  final first = data.getPages(true).firstOrNull;
  final page = first == null ? null : data.getPage(first);
  return page != null && isCoverPage(page);
}

bool isCoverPage(DocumentPage page) =>
    page.backgrounds.any((e) => e.extra['papier'] == 'titelblatt');

Future<Uint8List> renderSvg(String svg, int width) async {
  final info = await vg.loadPicture(SvgStringLoader(svg), null);
  final scale = width / info.size.width;
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder)
    ..scale(scale)
    ..drawPicture(info.picture);
  final picture = recorder.endRecording();
  final image = await picture.toImage(
    width,
    (info.size.height * scale).round(),
  );
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  info.picture.dispose();
  picture.dispose();
  image.dispose();
  return bytes!.buffer.asUint8List();
}

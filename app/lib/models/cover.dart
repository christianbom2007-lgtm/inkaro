import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:butterfly/models/paper.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:butterfly_api/butterfly_text.dart' as text;
import 'package:dart_leap/dart_leap.dart';
import 'package:flutter_svg/flutter_svg.dart';

class CoverPalette {
  final String name, ground, shape, accent, ink;
  const CoverPalette(this.name, this.ground, this.shape, this.accent, this.ink);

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
    CoverPalette('Kreide', '#f4f5f7', '#c3cad8', '#2f5fd0', '#161c2e'),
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
  plain('Schlicht');

  final String label;
  const CoverDesign(this.label);
}

/// A title page: a picture above, room for the name of the notebook below.
class Cover {
  final CoverDesign design;
  final CoverPalette palette;

  /// The cover has the size of the pages behind it.
  final Paper paper;

  const Cover(this.design, this.palette, [this.paper = Paper.standardDark]);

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
    final p = palette, w = _w, h = _art;
    String n(num v) => v.toStringAsFixed(2);
    void path(String d, String color, {double opacity = 1, double? stroke}) =>
        b.write(
          stroke == null
              ? '<path d="$d" fill="$color" fill-opacity="$opacity"/>'
              : '<path d="$d" fill="none" stroke="$color" '
                    'stroke-opacity="$opacity" stroke-width="$stroke" '
                    'stroke-linecap="round" stroke-linejoin="round"/>',
        );
    void circle(num x, num y, num r, String color, {double opacity = 1}) =>
        b.write(
          '<circle cx="${n(x)}" cy="${n(y)}" r="${n(r)}" fill="$color" '
          'fill-opacity="$opacity"/>',
        );
    b.write('<rect width="${n(w)}" height="${n(_h)}" fill="${p.ground}"/>');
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
      case CoverDesign.plain:
        path('M0 0H${n(w * .09)}V${n(_h)}H0Z', p.shape);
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
        extra: {'papier': 'titelblatt', 'dunkel': palette.ink == '#ffffff'},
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
              foreground: _color(palette.ink),
              area: text.TextArea(
                paragraph: text.TextParagraph(
                  textSpans: [
                    text.InlineSpan.text(
                      text: title,
                      property: text.SpanProperty.defined(
                        size: _w * .30,
                        color: _color(palette.ink),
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
  Future<Uint8List> toImage() => _images.putIfAbsent(
    '${design.name}/${palette.name}/${paper.landscape}',
    () => renderSvg(toSvg(), 360),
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

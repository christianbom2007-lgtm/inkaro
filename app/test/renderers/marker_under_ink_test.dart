import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:butterfly/helpers/brightness.dart';
import 'package:butterfly/models/paper.dart';
import 'package:butterfly/models/viewport.dart';
import 'package:butterfly/renderers/renderer.dart';
import 'package:butterfly/view_painter.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:dart_leap/dart_leap.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';

PenRenderer _stroke(
  String id,
  int color,
  double width,
  List<PathPoint> points,
) => PenRenderer(
  PenElement(
    id: id,
    points: points,
    property: PenProperty(
      strokeWidth: width,
      thinning: 0,
      paint: ElementPaint.solid(color: SRGBColor(color)),
    ),
  ),
);

Future<ImageRenderer> _picture(int ground, int writing) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder)
    ..drawColor(ui.Color(ground), ui.BlendMode.src)
    ..drawRect(
      const ui.Rect.fromLTWH(0, 46, 100, 8),
      ui.Paint()..color = ui.Color(writing),
    );
  final image = await recorder.endRecording().toImage(100, 100);
  await measureBrightness(image);
  return ImageRenderer(
    ImageElement(id: 'bild', source: '', width: 100, height: 100),
    null,
    image,
  );
}

Future<List<int>> _center(
  List<Renderer<PadElement>> all,
  int background, {
  int y = 50,
  DocumentPage page = const DocumentPage(),
}) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder)
    ..drawColor(ui.Color(background), ui.BlendMode.src);
  ViewPainter(
    NoteData(Archive()),
    page,
    const DocumentInfo(),
    renderBackground: false,
    cameraViewport: CameraViewport.unbaked(
      unbakedElements: all,
      visibleElements: all,
      visibleUnbakedElements: all,
    ),
  ).paint(canvas, const ui.Size(100, 100));
  final image = await recorder.endRecording().toImage(100, 100);
  final data = await image.toByteData();
  return data!.buffer.asUint8List().sublist(
    (y * 100 + 50) * 4,
    (y * 100 + 50) * 4 + 3,
  );
}

void main() {
  const line = [
    PathPoint(20, 50),
    PathPoint(40, 50),
    PathPoint(60, 50),
    PathPoint(80, 50),
  ];
  for (final (name, ink, paper) in [
    ('schwarze Schrift auf Weiß', 0xFF000000, 0xFFFFFFFF),
    ('weiße Schrift auf Dunkel', 0xFFFFFFFF, 0xFF1F2126),
    ('hellblaue Schrift auf Dunkel', 0xFF99BBFF, 0xFF1F2126),
    ('blaue Schrift auf Weiß', 0xFF1040C0, 0xFFFFFFFF),
  ]) {
    test('Marker verändert die Schrift nicht: $name', () async {
      final text = _stroke('text', ink, 10, line);
      final marker = _stroke('marker', 0x80FFD60A, 40, line);
      final pixel = await _center(
        [text, marker],
        paper,
        page: DocumentPage(
          backgrounds: [
            if (paper != 0xFFFFFFFF) Paper.standardDark.toBackground(),
          ],
        ),
      );
      expect(pixel, [(ink >> 16) & 255, (ink >> 8) & 255, ink & 255]);
      final marked = await _center([marker], paper);
      expect(marked[2], isNot((paper) & 255), reason: 'Papier ist markiert');
    });
  }

  for (final (name, ground, ink) in [
    ('weiße PDF-Seite oder Foto', 0xFFFFFFFF, 0xFF000000),
    ('dunkle Folie', 0xFF101418, 0xFFFFFFFF),
  ]) {
    test('Marker lässt gedruckte Schrift stehen: $name', () async {
      final picture = await _picture(ground, ink);
      final marker = _stroke('marker', 0x80FFD60A, 40, line);
      final dark = DocumentPage(
        backgrounds: [Paper.standardDark.toBackground()],
      );
      final text = await _center([picture, marker], 0xFF1F2126, page: dark);
      expect(text, [(ink >> 16) & 255, (ink >> 8) & 255, ink & 255]);
      final marked = await _center(
        [picture, marker],
        0xFF1F2126,
        y: 38,
        page: dark,
      );
      final [r, _, b] = marked;
      expect(r - b, greaterThan(70), reason: 'deutlich gelb: $marked');
    });
  }

  test(
    'auf dunklem Papier ist der Marker auch ohne Zwischenbild sichtbar',
    () async {
      final marker = _stroke('marker', 0x80FFD60A, 40, line);
      final [r, _, b] = await _center(
        [marker],
        0xFF1F2126,
        page: DocumentPage(backgrounds: [Paper.standardDark.toBackground()]),
      );
      expect(r - b, greaterThan(70));
    },
  );

  test('Vorlagen sind gültig und haben die echten Maße', () {
    for (final paper in Paper.all) {
      expect(() => XmlDocument.parse(paper.toSvg()), returnsNormally);
    }
    expect(Paper.all.map((e) => e.name).toSet().length, Paper.all.length);
    expect(Paper.standard.widthMm, closeTo(297, .001));
    expect(Paper.standard.heightMm, closeTo(420, .001));
    final svg = Paper.standard.toSvg();
    // Values read from the original PDF, in millimetres.
    expect(svg, contains('M26 17.5L26 402.5'));
    expect(svg, contains('M271 0L271 420'));
  });
}

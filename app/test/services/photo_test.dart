import 'dart:math';
import 'dart:typed_data';
import 'dart:ui';

import 'package:butterfly/services/photo.dart';
import 'package:flutter_test/flutter_test.dart';

/// Draws a sheet with writing, a shadow, a wood-like table and noise.
Future<Pixels> photo(
  List<Offset> quad, {
  Color table = const Color(0xFF6B4A2F),
  double shadow = .5,
  bool sheet = true,
}) async {
  const size = Size(1200, 900);
  final recorder = PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(Offset.zero & size, Paint()..color = table);
  for (var i = 0; i < 30; i++) {
    canvas.drawRect(
      Rect.fromLTWH(0, i * 31, size.width, 3),
      Paint()..color = const Color(0x18000000),
    );
  }
  Offset at(double u, double v) => Offset.lerp(
    Offset.lerp(quad[0], quad[1], u),
    Offset.lerp(quad[3], quad[2], u),
    v,
  )!;
  if (sheet) {
    canvas.drawPath(
      Path()..addPolygon(quad, true),
      Paint()..color = const Color(0xFFF2EFE6),
    );
    for (var row = 0; row < 12; row++) {
      final v = .1 + row * .07;
      for (var word = 0; word < 6; word++) {
        canvas.drawLine(
          at(.1 + word * .13, v),
          at(.19 + word * .13, v),
          Paint()
            ..color = row == 3
                ? const Color(0xFF2040C0)
                : const Color(0xFF202020)
            ..strokeWidth = 5,
        );
      }
    }
  }
  canvas.drawRect(
    Offset.zero & size,
    Paint()
      ..shader = Gradient.linear(Offset.zero, const Offset(1200, 900), [
        const Color(0x00000000),
        Color.fromRGBO(0, 0, 0, shadow),
      ]),
  );
  final image = await recorder.endRecording().toImage(1200, 900);
  final pixels = await Pixels.fromImage(image);
  image.dispose();
  final random = Random(1);
  for (var i = 0; i < pixels.rgba.length; i++) {
    if (i % 4 == 3) continue;
    pixels.rgba[i] = (pixels.rgba[i] + random.nextInt(17) - 8).clamp(0, 255);
  }
  return pixels;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final cases = <String, (List<Offset>, Color, double)>{
    'gerade': (
      const [
        Offset(200, 80),
        Offset(1000, 80),
        Offset(1000, 820),
        Offset(200, 820),
      ],
      const Color(0xFF6B4A2F),
      .3,
    ),
    'schräg und perspektivisch': (
      const [
        Offset(320, 90),
        Offset(930, 150),
        Offset(1080, 820),
        Offset(130, 740),
      ],
      const Color(0xFF6B4A2F),
      .5,
    ),
    'gedreht': (
      const [
        Offset(420, 60),
        Offset(1040, 260),
        Offset(800, 850),
        Offset(190, 640),
      ],
      const Color(0xFF30343A),
      .4,
    ),
    'heller Tisch': (
      const [
        Offset(260, 100),
        Offset(960, 130),
        Offset(1010, 800),
        Offset(210, 780),
      ],
      const Color(0xFFB9B2A4),
      .3,
    ),
  };
  for (final MapEntry(key: name, value: (quad, table, shadow))
      in cases.entries) {
    test('findet das Blatt: $name', () async {
      final found = await findSheet(
        await photo(quad, table: table, shadow: shadow),
      );
      expect(found, isNotNull);
      for (var i = 0; i < 4; i++) {
        final point = Offset(
          found!.points[i].dx * 1200,
          found.points[i].dy * 900,
        );
        expect((point - quad[i]).distance, lessThan(5), reason: 'Ecke $i');
      }
    });
  }

  /// Draws over a photographed sheet.
  Future<Pixels> covered(void Function(Canvas) draw, {Color? table}) async {
    final under = await (await photo(
      cases['gerade']!.$1,
      table: table ?? const Color(0xFF6B4A2F),
    )).toImage();
    final recorder = PictureRecorder();
    final canvas = Canvas(recorder)..drawImage(under, Offset.zero, Paint());
    draw(canvas);
    return Pixels.fromImage(await recorder.endRecording().toImage(1200, 900));
  }

  void expectSheet(Corners? found, List<Offset> quad, double within) {
    expect(found, isNotNull);
    for (var i = 0; i < 4; i++) {
      final e = found!.points[i];
      expect(
        (Offset(e.dx * 1200, e.dy * 900) - quad[i]).distance,
        lessThan(within),
        reason: 'Ecke $i',
      );
    }
  }

  test('findet ein Blatt mit verdeckter Ecke', () async {
    final source = await covered(
      (canvas) => canvas.drawOval(
        const Rect.fromLTWH(870, 20, 260, 130),
        Paint()..color = const Color(0xFFC08A6A),
      ),
    );
    expectSheet(await findSheet(source), cases['gerade']!.$1, 14);
  });

  test('nimmt das Blatt und nicht das Bild darauf', () async {
    final source = await covered(
      (canvas) => canvas.drawRect(
        const Rect.fromLTWH(270, 420, 650, 330),
        Paint()..color = const Color(0xFF2F6FA8),
      ),
    );
    expectSheet(await findSheet(source), cases['gerade']!.$1, 10);
  });

  test('findet auch Dunkles auf hellem Tisch', () async {
    final recorder = PictureRecorder();
    Canvas(recorder)
      ..drawColor(const Color(0xFFD9D2C4), BlendMode.src)
      ..drawPath(
        Path()..addPolygon(cases['gedreht']!.$1, true),
        Paint()..color = const Color(0xFF23262C),
      );
    final source = await Pixels.fromImage(
      await recorder.endRecording().toImage(1200, 900),
    );
    final found = await searchSheet(source);
    expectSheet(found?.corners, cases['gedreht']!.$1, 8);
    expect(found!.sure, isTrue);
  });

  test('erfindet kein Blatt, wo keines liegt', () async {
    final quad = cases['gerade']!.$1;
    expect(detectSheet(await photo(quad, sheet: false)), isNull);
  });

  test('entzerrt und gleicht den Schatten aus', () async {
    final quad = cases['schräg und perspektivisch']!.$1;
    final source = await photo(quad);
    final corners = Corners([
      for (final e in quad) Offset(e.dx / 1200, e.dy / 900),
    ]);
    int light(Pixels p, double x, double y) {
      final i = ((y * p.height).floor() * p.width + (x * p.width).floor()) * 4;
      return (p.rgba[i] + p.rgba[i + 1] + p.rgba[i + 2]) ~/ 3;
    }

    final photoLook = await straighten(source, corners);
    expect(light(photoLook, .05, .03) - light(photoLook, .95, .97), isPositive);
    final paper = await straighten(source, corners, look: ScanLook.document);
    for (final (x, y) in [(.05, .03), (.95, .03), (.95, .97), (.05, .97)]) {
      expect(light(paper, x, y), greaterThan(235), reason: '$x $y');
    }
    // Nothing of the table is left along the edges.
    final found = (await findSheet(source))!;
    final whole = await straighten(source, found, look: ScanLook.document);
    for (var i = .003; i < 1; i += .02) {
      for (final (x, y) in [(i, .001), (i, .999), (.001, i), (.999, i)]) {
        expect(light(whole, x, y), greaterThan(225), reason: 'Rand $x $y');
      }
    }
    final dark = await straighten(source, corners, look: ScanLook.dark);
    expect(light(dark, .95, .97), lessThan(60));
    int darkest(Pixels p) =>
        [for (var y = .05; y < .25; y += .002) light(p, .16, y)].reduce(min);
    expect(darkest(paper), lessThan(90));
  });

  test('ein schräg fotografiertes A4-Blatt behält seine Form', () {
    final source = Pixels(1200, 900, Uint8List(0));
    for (final (width, height, wanted) in [
      (210.0, 297.0, 1 / sqrt2),
      (297.0, 210.0, sqrt2),
      (200.0, 200.0, 1.0),
    ]) {
      for (final (tilt, turn) in [(0.0, 0.0), (.5, .1), (.35, -.4), (.7, .3)]) {
        // A camera with a usual lens, 600 mm above the table.
        Offset project(double x, double y) {
          final x1 = x * cos(turn) - y * sin(turn);
          final y1 = x * sin(turn) + y * cos(turn);
          final depth = 600 - y1 * sin(tilt);
          return Offset(
            .5 + x1 / depth * 1000 / 1200,
            .5 + y1 * cos(tilt) / depth * 1000 / 900,
          );
        }

        final w = width / 2, h = height / 2;
        final corners = Corners([
          project(-w, -h),
          project(w, -h),
          project(w, h),
          project(-w, h),
        ]);
        expect(
          sheetRatio(source, corners),
          closeTo(wanted, .02),
          reason: '$width x $height, $tilt, $turn',
        );
      }
    }
  });

  test('schneidet genau zu, dreht und behält Durchsichtiges', () async {
    final rgba = Uint8List(40 * 20 * 4);
    for (var y = 0; y < 20; y++) {
      for (var x = 0; x < 40; x++) {
        final i = (y * 40 + x) * 4;
        rgba[i] = x * 5;
        rgba[i + 1] = y * 10;
        rgba[i + 3] = 255;
      }
    }
    final source = Pixels(40, 20, rgba);
    const part = Corners([
      Offset(.25, .5),
      Offset(.75, .5),
      Offset(.75, 1),
      Offset(.25, 1),
    ]);
    final cut = await straighten(source, part);
    expect((cut.width, cut.height), (20, 10));
    expect(cut.rgba[0], 50);
    expect(cut.rgba[1], 100);
    final turned = await straighten(source, part, quarterTurns: 1);
    expect((turned.width, turned.height), (10, 20));
    expect(turned.rgba[9 * 4], 50, reason: 'links oben liegt rechts oben');
    expect(cut.encode().extension, 'jpg');
    rgba[(15 * 40 + 20) * 4 + 3] = 0;
    expect((await straighten(source, part)).encode().extension, 'png');
  });

  test('the shadow of a hand leaves no grey behind', () {
    const w = 400, h = 560;
    final rgba = Uint8List(w * h * 4);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        // Light falls to less than half within a fifth of the width.
        final shade = 1 - .6 * ((x - 240) / 80).clamp(0.0, 1.0);
        final ink = y % 80 > 74 && x > 30 && x < 370;
        final i = (y * w + x) * 4;
        rgba[i] = ((ink ? 40 : 240) * shade).round();
        rgba[i + 1] = ((ink ? 50 : 225) * shade).round();
        rgba[i + 2] = ((ink ? 120 : 190) * shade).round();
        rgba[i + 3] = 255;
      }
    }
    final out = clean(Pixels(w, h, rgba), ScanLook.document);
    var darkest = 255;
    for (var y = 0; y < h; y++) {
      if (y % 80 > 71 || y % 80 < 3) continue;
      for (var x = 0; x < w; x++) {
        darkest = min(darkest, out.rgba[(y * w + x) * 4]);
      }
    }
    expect(darkest, greaterThan(245));
    // The ink is still there, also in the middle of the shadow.
    expect(out.rgba[(77 * w + 350) * 4], lessThan(90));
  });
}

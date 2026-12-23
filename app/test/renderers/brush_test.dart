import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:butterfly/renderers/brush.dart';
import 'package:butterfly/renderers/renderer.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:dart_leap/dart_leap.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

/// A wave that gets firmer towards its end.
List<PathPoint> _wave(Offset from, double length, {double tilt = 0}) => [
  for (var i = 0; i <= 60; i++)
    PathPoint(
      from.dx + length * i / 60,
      from.dy + sin(i / 60 * pi * 3) * 26,
      .15 + .8 * i / 60,
      tilt,
    ),
];

PenRenderer _stroke(
  BrushTip? tip,
  List<PathPoint> points, {
  double width = 14,
  double taper = 0,
  int color = 0xFFE9EDF5,
}) => PenRenderer(
  PenElement(
    points: points,
    zoom: 1,
    property: PenProperty(
      strokeWidth: width,
      thinning: .5,
      tip: tip,
      taper: taper,
      paint: ElementPaint.solid(color: SRGBColor(color)),
    ),
  ),
);

Future<ByteData> _pixels(
  Size size,
  Color ground,
  Iterable<PenRenderer> strokes, [
  String? name,
]) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..drawColor(ground, BlendMode.src);
  for (final stroke in strokes) {
    stroke.draw(canvas);
  }
  final image = await recorder.endRecording().toImage(
    size.width.toInt(),
    size.height.toInt(),
  );
  if (Platform.environment['BILDER'] case final folder? when name != null) {
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    await File('$folder/$name.png').writeAsBytes(png!.buffer.asUint8List());
  }
  return (await image.toByteData())!;
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    for (final kind in BrushKind.values) {
      await BrushPainter.load(BrushTip(kind: kind));
    }
  });

  for (final kind in BrushKind.values) {
    test('${kind.name} zeichnet nur innerhalb seines Rahmens', () async {
      final stroke = _stroke(
        BrushTip(kind: kind, tilt: 1),
        _wave(const Offset(80, 100), 200, tilt: .8),
      );
      final rect = stroke.rect.inflate(2);
      final data = await _pixels(
        const Size(360, 200),
        const Color(0xFF000000),
        [stroke],
      );
      var inside = 0;
      for (var y = 0; y < 200; y++) {
        for (var x = 0; x < 360; x++) {
          final value = data.getUint8((y * 360 + x) * 4);
          if (value < 8) continue;
          if (rect.contains(Offset(x + .5, y + .5))) {
            inside++;
          } else {
            fail('Farbe bei $x|$y, der Rahmen ist $rect');
          }
        }
      }
      expect(inside, greaterThan(400));
    });
  }

  test('fester Druck deckt mehr als leichter', () async {
    for (final kind in BrushKind.values) {
      if (kind == .watercolor) continue;
      Future<int> sum(double pressure) async {
        final data = await _pixels(
          const Size(200, 40),
          const Color(0xFF000000),
          [
            _stroke(BrushTip(kind: kind), [
              for (var x = 20; x <= 180; x += 4)
                PathPoint(x + 0.0, 20, pressure),
            ]),
          ],
        );
        var sum = 0;
        for (var i = 0; i < data.lengthInBytes; i += 4) {
          sum += data.getUint8(i).toInt();
        }
        return sum;
      }

      expect(await sum(.9), greaterThan(await sum(.2) * 2), reason: kind.name);
    }
  });

  test('seltsame Striche stören nicht', () async {
    for (final kind in [null, ...BrushKind.values]) {
      final tip = kind == null ? null : BrushTip(kind: kind);
      for (final points in [
        const [PathPoint(5, 5)],
        const [PathPoint(5, 5), PathPoint(5, 5), PathPoint(5, 5)],
        const [PathPoint(5, 5), PathPoint(5.001, 5)],
        const [PathPoint(0, 0), PathPoint(200000, 0)],
        [
          for (var i = 0; i < 4000; i++)
            PathPoint(sin(i * .7) * 80 + 100, cos(i * 1.3) * 80 + 100, .5),
        ],
      ]) {
        for (final taper in [0.0, 1.0]) {
          final stroke = _stroke(tip, points, width: 2, taper: taper);
          expect(stroke.rect.isFinite, isTrue);
          await _pixels(const Size(50, 50), Colors.black, [stroke]);
        }
      }
    }
  });

  test('gespeichert wird nur, was es gibt', () {
    final plain = PenElement(points: const [PathPoint(1, 2, .5)]);
    final json = '${plain.toJson()}';
    for (final key in ['tip', 'taper', 'tilt']) {
      expect(json, isNot(contains(key)));
    }
    const property = PenProperty(
      taper: .4,
      tip: BrushTip(kind: BrushKind.chalk),
    );
    expect(Property.fromJson(property.toJson()), property);
    // A brush of a later version is drawn as a pencil here.
    expect(
      BrushTip.fromJson({...const BrushTip().toJson(), 'kind': 'neu'}).kind,
      BrushKind.pencil,
    );
  });

  test('viele Striche bleiben schnell', () async {
    final watch = Stopwatch()..start();
    for (var i = 0; i < 300; i++) {
      _stroke(
        const BrushTip(),
        _wave(Offset(20, 20.0 + i), 300),
        width: 3,
      ).draw(Canvas(ui.PictureRecorder()));
    }
    // ignore: avoid_print
    print('300 Bleistiftstriche: ${watch.elapsedMilliseconds} ms');
    expect(watch.elapsedMilliseconds, lessThan(3000));
  });

  test('Bilder', () async {
    for (final (name, ground, colors) in [
      ('pinsel_dunkel', const Color(0xFF202126), [0xFFE9EDF5, 0xFF8FB0FF]),
      ('pinsel_hell', const Color(0xFFFBFAF6), [0xFF2A2D35, 0xFF2F5FD0]),
    ]) {
      final tips = <(BrushTip?, double, double)>[
        (const BrushTip(), 3, 0),
        (const BrushTip(), 8, 0),
        (const BrushTip(kind: .charcoal, grain: .6), 20, 0),
        (const BrushTip(kind: .chalk, grain: .6), 16, 0),
        (null, 14, .8),
        (const BrushTip(kind: .watercolor), 30, 0),
        (const BrushTip(kind: .airbrush), 34, 0),
      ];
      await _pixels(const Size(1100, 760), ground, [
        for (final (i, (tip, width, taper)) in tips.indexed)
          for (final (j, color) in colors.indexed)
            _stroke(
              tip,
              _wave(
                Offset(60 + j * 520, 70 + i * 100),
                460,
                tilt: j == 1 ? .8 : 0,
              ),
              width: width,
              taper: taper,
              color: color,
            ),
      ], name);
    }
  });
}

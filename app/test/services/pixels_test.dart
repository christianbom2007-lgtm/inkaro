import 'dart:math';
import 'dart:typed_data';
import 'dart:ui';

import 'package:butterfly/services/pixels.dart';
import 'package:flutter_test/flutter_test.dart';

/// White with black lines wherever [ink] says so.
Uint8List _paper(int size, bool Function(int x, int y) ink) {
  final result = Uint8List(size * size * 4)..fillRange(0, size * size * 4, 255);
  for (var y = 0; y < size; y++) {
    for (var x = 0; x < size; x++) {
      if (ink(x, y)) {
        final o = (y * size + x) * 4;
        result.fillRange(o, o + 3, 0);
      }
    }
  }
  return result;
}

bool _circle(int x, int y, double radius) =>
    ((Offset(x - 100, y - 100)).distance - radius).abs() < 1.6;

int _count(Uint8List mask) => mask.where((e) => e != 0).length;

void main() {
  test('füllt bis zur Linie', () {
    final paper = _paper(200, (x, y) => _circle(x, y, 60));
    final inside = floodArea(paper, 200, 200, 100, 100)!;
    expect(inside.open, isFalse);
    expect(_count(inside.mask), closeTo(pi * 59.5 * 59.5, 150));
    final outside = floodArea(paper, 200, 200, 5, 5)!;
    expect(outside.open, isTrue);
    expect(floodArea(paper, 200, 200, 200, 5), isNull);
  });

  test('kleine Lücken lassen nichts hinaus', () {
    final paper = _paper(
      200,
      (x, y) => _circle(x, y, 60) && !(x > 100 && (y - 100).abs() < 4),
    );
    expect(floodArea(paper, 200, 200, 100, 100)!.open, isTrue);
    final closed = floodArea(paper, 200, 200, 100, 100, gap: 5)!;
    expect(closed.open, isFalse);
    expect(_count(closed.mask), closeTo(pi * 59.5 * 59.5, 300));
    // Right beside a line there is no room for the wide search.
    expect(floodArea(paper, 200, 200, 100, 44, gap: 5), isNotNull);
  });

  test('der Umriss hat Löcher und wenige Punkte', () {
    final paper = _paper(200, (x, y) => _circle(x, y, 60) || _circle(x, y, 20));
    final area = floodArea(paper, 200, 200, 140, 100)!;
    final outline = outlineOf(area.mask, 200, 200);
    expect(outline.length, lessThan(160));
    expect(outline.first, outline.last);
    final path = Path()..addPolygon(outline, true);
    expect(path.contains(const Offset(100, 100)), isFalse);
    expect(path.contains(const Offset(140, 100)), isTrue);
    expect(path.contains(const Offset(170, 100)), isFalse);
    expect(outlineOf(Uint8List(100), 10, 10), isEmpty);
  });

  test('Ecken, die sich nur berühren', () {
    final mask = Uint8List(400);
    for (var i = 0; i < 5; i++) {
      for (var y = 0; y < 4; y++) {
        for (var x = 0; x < 4; x++) {
          mask[(i * 4 + y) * 20 + i * 4 + x] = 1;
        }
      }
    }
    expect(outlineOf(mask, 20, 20), isNotEmpty);
    // Every second pixel is the worst there is.
    final noise = Uint8List(200 * 200);
    for (var i = 0; i < noise.length; i++) {
      noise[i] = (i ~/ 200 + i) % 2;
    }
    outlineOf(noise, 200, 200);
  });

  test('ein großes Blatt ist schnell gefüllt', () {
    const size = 1700;
    final random = Random(4);
    final dots = {for (var i = 0; i < 4000; i++) random.nextInt(size * size)};
    final paper = _paper(size, (x, y) => dots.contains(y * size + x));
    final watch = Stopwatch()..start();
    final area = floodArea(paper, size, size, 800, 800, gap: 4)!;
    outlineOf(area.mask, size, size);
    // ignore: avoid_print
    print('Blatt gefüllt in ${watch.elapsedMilliseconds} ms');
    expect(watch.elapsedMilliseconds, lessThan(4000));
  });

  test('Verwischen zieht Farbe mit und lässt den Rest', () {
    final picture = Uint8List(200 * 200 * 4);
    for (var y = 0; y < 200; y++) {
      for (var x = 40; x < 60; x++) {
        picture.fillRange((y * 200 + x) * 4, (y * 200 + x) * 4 + 4, 255);
      }
    }
    int at(int x, int y) => picture[(y * 200 + x) * 4 + 3];
    smudgePixels(picture, 200, 200, const [
      Offset(50, 100),
      Offset(90, 100),
      Offset(90, 100),
      Offset(400, 100),
    ], radius: 14);
    expect(at(66, 100), greaterThan(20));
    expect(at(66, 100), greaterThan(at(90, 100)));
    expect(at(66, 130), 0);
    expect(at(50, 130), 255);
  });
}

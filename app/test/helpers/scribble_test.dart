import 'dart:math';

import 'package:butterfly/helpers/scribble.dart';
import 'package:flutter_test/flutter_test.dart';

/// Plays a path at [speed] pixels per second with a 120 Hz pen and some tremor.
ScribbleDetector play(List<Offset> path, {double speed = 1200, int seed = 1}) {
  final random = Random(seed);
  final detector = ScribbleDetector();
  var time = 0.0;
  for (var i = 0; i < path.length; i++) {
    final from = i == 0 ? path.first : path[i - 1];
    final distance = (path[i] - from).distance;
    final count = max(1, (distance / speed * 120).round());
    for (var step = 1; step <= count; step++) {
      time += distance / speed / count;
      detector.add(
        Offset.lerp(from, path[i], step / count)! +
            Offset(random.nextDouble() - .5, random.nextDouble() - .5) * 1.5,
        Duration(microseconds: (time * 1e6).round()),
      );
    }
  }
  return detector;
}

List<Offset> zigzag(int legs, double width, double drift, {double angle = 0}) =>
    [
      for (var i = 0; i <= legs; i++)
        Offset.fromDirection(angle, i.isOdd ? width : 0) +
            Offset.fromDirection(angle + pi / 2, i * drift),
    ];

void main() {
  group('erkennt Kritzeln', () {
    for (final (name, path) in [
      ('waagerecht über ein Wort', zigzag(7, 90, 3)),
      ('schräg', zigzag(8, 60, 2, angle: -.7)),
      ('senkrecht mit Vorschub', zigzag(12, 40, 6, angle: pi / 2)),
      ('klein über einen Buchstaben', zigzag(8, 24, 2)),
      ('groß über eine Zeile', zigzag(8, 600, 8)),
      (
        'rund an den Enden',
        [
          for (var i = 0; i <= 400; i++)
            Offset(45 * sin(i / 400 * pi * 8), i / 400 * 22),
        ],
      ),
    ]) {
      test(name, () {
        for (var seed = 0; seed < 50; seed++) {
          expect(play(path, seed: seed).isScribble, isTrue, reason: '$seed');
        }
      });
    }
  });

  group('verwechselt nichts mit Kritzeln', () {
    List<Offset> curve(int n, Offset Function(double t) f) => [
      for (var i = 0; i <= n; i++) f(i / n),
    ];
    for (final (name, path, speed) in [
      ('Strich', [Offset.zero, const Offset(300, 0)], 1500.0),
      ('Buchstabe W', zigzag(4, 25, 10, angle: pi / 2), 700.0),
      ('Buchstabe M', zigzag(4, 20, 9, angle: pi / 2), 700.0),
      ('Buchstabe Z', zigzag(3, 20, 10), 700.0),
      (
        'geschriebenes „mmmm“',
        curve(300, (t) => Offset(t * 160, -(sin(t * pi * 12).abs()) * 12)),
        700.0,
      ),
      (
        'geschriebenes „llll“',
        curve(
          300,
          (t) => Offset(t * 120 + 6 * sin(t * pi * 8), 18 * cos(t * pi * 8)),
        ),
        600.0,
      ),
      (
        'Kreis, zweimal herum',
        curve(200, (t) => Offset.fromDirection(t * 4 * pi, 40)),
        900.0,
      ),
      (
        'Rechteck',
        const [
          Offset.zero,
          Offset(100, 0),
          Offset(100, 60),
          Offset(0, 60),
          Offset.zero,
        ],
        900.0,
      ),
      (
        'Sinuskurve',
        curve(400, (t) => Offset(t * 400, 30 * sin(t * pi * 8))),
        900.0,
      ),
      ('langsames Schraffieren', zigzag(14, 40, 3, angle: -.8), 250.0),
      (
        'doppelt unterstrichen',
        const [Offset.zero, Offset(200, 0), Offset(0, 6), Offset(200, 8)],
        1500.0,
      ),
    ]) {
      test(name, () {
        for (var seed = 0; seed < 50; seed++) {
          expect(
            play(path, speed: speed, seed: seed).isScribble,
            isFalse,
            reason: '$seed',
          );
        }
      });
    }
  });

  test('trifft das Wort, aber nicht Nachbarn, Linien und Rahmen', () {
    final detector = play(zigzag(9, 100, 3));
    expect(
      detector.covers(const [Offset(20, 5), Offset(50, 20), Offset(80, 8)]),
      isTrue,
    );
    expect(detector.covers(const [Offset(130, 5), Offset(170, 20)]), isFalse);
    expect(
      detector.covers(const [Offset(-400, 14), Offset(600, 14)]),
      isFalse,
      reason: 'eine lange Linie, die nur gestreift wird',
    );
    expect(
      detector.covers(const [
        Offset(-20, -20),
        Offset(130, -20),
        Offset(130, 50),
        Offset(-20, 50),
        Offset(-20, -20),
      ]),
      isFalse,
      reason: 'der Rahmen um das Gekritzel',
    );
  });
}

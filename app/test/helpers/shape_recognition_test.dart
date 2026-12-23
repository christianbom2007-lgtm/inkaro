import 'dart:math';

import 'package:butterfly/helpers/shape_recognition.dart';
import 'package:flutter_test/flutter_test.dart';

List<Offset> _path(List<double> values) => [
  for (var i = 0; i < values.length; i += 2) Offset(values[i], values[i + 1]),
];

/// Like a hand: few or many points, a little tilted and trembling.
List<Offset> _drawn(List<Offset> path, int count, Random random) {
  final angle = random.nextDouble() * .2 - .1;
  return [
    for (final p in resample(path, count))
      Offset(
        p.dx * cos(angle) - p.dy * sin(angle) + random.nextDouble() * 3,
        p.dx * sin(angle) + p.dy * cos(angle) + random.nextDouble() * 3,
      ),
  ];
}

void main() {
  final circle = [
    for (var i = 0; i <= 40; i++)
      Offset(100 * cos(i * pi / 20), 100 * sin(i * pi / 20)),
  ];
  for (final count in [12, 30, 64, 900]) {
    test('shapes are found with $count points', () {
      final random = Random(count);
      for (final (path, name) in [
        (_path([0, 0, 200, 0]), DefaultUnistrokeNames.line),
        (_path([0, 0, 150, 160]), DefaultUnistrokeNames.line),
        if (count > 12) ...[
          (circle, DefaultUnistrokeNames.circle),
          (
            _path([0, 0, 200, 0, 200, 120, 0, 120, 0, 0]),
            DefaultUnistrokeNames.rectangle,
          ),
          (
            _path([100, 0, 200, 170, 0, 170, 100, 0]),
            DefaultUnistrokeNames.triangle,
          ),
        ],
      ]) {
        // Far more reports than way make the trembling longer than the shape.
        final drawn = count > 200
            ? resample(path, count)
            : _drawn(path, count, random);
        expect(recognizeShape(drawn)?.name, name);
      }
    });
  }

  test('almost level and upright lines become exact, slopes stay', () {
    const start = Offset(10, 10);
    for (final (end, wanted) in const [
      (Offset(210, 20), Offset(210, 10)),
      (Offset(-190, 2), Offset(-190, 10)),
      (Offset(4, 210), Offset(10, 210)),
      (Offset(210, 40), Offset(210, 40)),
      (Offset(40, -190), Offset(40, -190)),
      (Offset(10, 10), Offset(10, 10)),
    ]) {
      expect(levelEnd(start, end), wanted);
    }
  });

  test('writing does not turn into shapes', () {
    final random = Random(1);
    for (final path in [
      _path([0, 0, 0, 100, 60, 100]),
      _path([0, 0, 80, 0, 0, 100, 80, 100]),
      _path([0, 0, 40, 100, 80, 0]),
      _path([0, 100, 20, 0, 50, 70, 80, 0, 100, 100]),
      [for (var i = -20; i <= 20; i++) Offset(i * 8, -i * i * .7)],
      [for (var i = 0; i <= 60; i++) Offset(i * 4, 18 * sin(i * .6))],
      [
        for (var i = 4; i <= 36; i++)
          Offset(50 * cos(i * pi / 20), 60 * sin(i * pi / 20)),
      ],
    ]) {
      expect(recognizeShape(_drawn(path, 40, random)), isNull);
    }
  });

  test('a tap is no shape', () {
    expect(recognizeShape([]), isNull);
    expect(recognizeShape([Offset.zero]), isNull);
    expect(recognizeShape([Offset.zero, Offset.zero]), isNull);
  });
}

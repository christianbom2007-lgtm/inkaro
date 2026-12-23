import 'dart:math';
import 'dart:ui';

import 'package:archive/archive.dart';
import 'package:butterfly/handlers/handler.dart';
import 'package:butterfly/models/paper.dart';
import 'package:butterfly/renderers/renderer.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:dart_leap/dart_leap.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';

List<PathPoint> _line(double length) => [
  for (var x = 0.0; x <= length; x += 5) PathPoint(x, 0, .5),
];

void main() {
  test('a line is cut into dashes of the same length', () {
    final dashes = splitIntoDashes(_line(100), dash: 10, gap: 10);
    expect(dashes, hasLength(5));
    for (final (i, dash) in dashes.indexed) {
      expect(dash.first.x, closeTo(i * 20, 1e-6));
      expect(dash.last.x, closeTo(i * 20 + 10, 1e-6));
    }
  });

  test('dots are single points', () {
    final dots = splitIntoDashes(_line(100), dash: 0, gap: 25);
    expect(dots.every((e) => e.length == 1), isTrue);
    expect(dots.map((e) => e.single.x), [0, 25, 50, 75]);
  });

  test('a dashed stroke covers the same ground, but not the gaps', () {
    PenElement pen(StrokeStyle style) => PenElement(
      points: _line(200),
      property: PenProperty(strokeWidth: 4, strokeStyle: style),
    );
    final solid = PenRenderer(pen(.solid)), dashed = PenRenderer(pen(.dashed));
    expect(dashed.rect.width, closeTo(solid.rect.width, 25));
    final xml = XmlDocument.parse('<svg/>');
    dashed.buildSvg(
      xml,
      NoteData(Archive()),
      const DocumentPage(),
      dashed.rect,
    );
    final path = xml.rootElement.getElement('path')!.getAttribute('d')!;
    expect('M'.allMatches(path).length, greaterThan(5));
    expect('M'.allMatches(path).length, 'Z'.allMatches(path).length);
  });

  test('older documents have solid strokes', () {
    expect(
      PenProperty.fromJson(const {'type': 'pen'}).strokeStyle,
      StrokeStyle.solid,
    );
  });

  group('set square', () {
    final tool = RulerTool(shape: RulerShape.setSquare);

    test('is 16 cm long on the paper', () {
      final rect = RulerHandler(tool).getRect(const Size(800, 600));
      expect(rect.width / unitsPerMm, closeTo(160, 1e-6));
      expect(rect.center, const Offset(400, 300));
    });

    test('leads the pen along the nearest edge', () {
      final handler = RulerHandler(tool);
      const size = Size(800, 600);
      final rect = handler.getRect(size);
      final low = handler.getPointerPosition(
        Offset(420, rect.bottom - 4),
        size,
      );
      expect(low.dx, closeTo(420, 1e-6));
      // The line runs beside the edge, not hidden below it.
      expect(low.dy, closeTo(rect.bottom + 2.5, 1e-6));
      final slope = handler.getPointerPosition(
        Offset(rect.center.dx + 60, rect.top + 66),
        size,
      );
      expect(
        slope.dy - rect.top,
        closeTo(slope.dx - rect.center.dx - 2.5 * sqrt2, 1e-6),
      );
      const outside = Offset(10, 10);
      expect(handler.getPointerPosition(outside, size), outside);
      final corner = Offset(rect.left + 5, rect.top + 5);
      expect(handler.getPointerPosition(corner, size), corner);
    });
  });

  for (final shape in RulerShape.values) {
    test('a shaky hand stays on the edge of the ${shape.name}', () {
      final handler = RulerHandler(RulerTool(shape: shape));
      const size = Size(800, 600);
      final edge = handler.getRect(size).bottom;
      Offset at(double y, bool goesOn) {
        handler.follow(goesOn);
        return handler.getPointerPosition(Offset(420, y), size);
      }

      expect(at(edge + 20, false).dy, edge + 20);
      expect(at(edge + 5, false).dy, closeTo(edge + 2.5, 1e-6));
      expect(at(edge + 30, true).dy, closeTo(edge + 2.5, 1e-6));
      // Who wants to leave can leave, and the ruler does not pull back.
      expect(at(edge + 60, true).dy, edge + 60);
      expect(at(edge + 30, true).dy, edge + 30);
    });
  }

  group('tape', () {
    test('nearly level strips become level', () {
      final tape = createTape(
        Offset.zero,
        const Offset(200, 12),
        width: 30,
        color: const SRGBColor(0xFFFFC857),
      )!;
      expect(tape.rotation, closeTo(0, 1e-6));
      expect(isTape(tape), isTrue);
    });

    test('slanted strips keep their direction', () {
      final tape = createTape(
        Offset.zero,
        const Offset(200, 200),
        width: 30,
        color: const SRGBColor(0xFFFFC857),
      )!;
      expect(tape.rotation, closeTo(45, 1e-6));
      final center = ShapeRenderer(tape).rect.center;
      expect(center.dx, closeTo(100, 1e-6));
      expect(center.dy, closeTo(100, 1e-6));
      expect(ShapeRenderer(tape).rect.width, closeTo(200 * sqrt2, 1e-6));
    });

    test('lifting and covering keeps the color and survives saving', () {
      final tape = createTape(
        Offset.zero,
        const Offset(200, 0),
        width: 30,
        color: const SRGBColor(0xFF22A861),
      )!;
      final open = setTapeOpen(tape, true);
      expect(isTapeOpen(open), isTrue);
      final loaded = PadElement.fromJson(open.toJson()) as ShapeElement;
      expect(isTapeOpen(loaded), isTrue);
      final closed = setTapeOpen(loaded, false);
      expect(closed.property, tape.property);
    });
  });
}

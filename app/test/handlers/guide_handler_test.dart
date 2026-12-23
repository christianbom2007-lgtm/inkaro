import 'dart:math';

import 'package:butterfly/cubits/transform.dart';
import 'package:butterfly/handlers/handler.dart';
import 'package:butterfly/helpers/guide.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

Matcher _near(Offset e) => within<Offset>(
  distance: 1e-6,
  from: e,
  distanceFunction: (a, b) => (a - b).distance,
);

void main() {
  const view = Rect.fromLTWH(0, 0, 800, 600);

  test('Striche werden gespiegelt', () {
    const centre = Offset(100, 50), point = Offset(110, 70);
    List<Offset> at(GuideKind kind, [int parts = 8]) => [
      for (final copy in guideCopies(kind, centre, parts)) copy(point),
    ];
    expect(at(.mirror), [const Offset(90, 70)]);
    expect(at(.flip), [const Offset(110, 30)]);
    expect(at(.quarters), [
      const Offset(90, 70),
      const Offset(110, 30),
      const Offset(90, 30),
    ]);
    expect(at(.isometric), isEmpty);
    final mandala = at(.mandala, 6);
    expect(mandala, hasLength(11));
    for (final (i, a) in mandala.indexed) {
      expect((a - centre).distance, closeTo((point - centre).distance, 1e-9));
      for (final b in [point, ...mandala.skip(i + 1)]) {
        expect((a - b).distance, greaterThan(.1));
      }
    }
  });

  test('die nächste Stelle der Ellipse liegt auf ihr', () {
    final handles = [
      const Offset(200, 200),
      const Offset(300, 250),
      const Offset(180, 260),
    ];
    final (a, b, turn) = ellipseOf(handles);
    final random = Random(1);
    for (var i = 0; i < 50; i++) {
      final point = Offset(
        random.nextDouble() * 400,
        random.nextDouble() * 400,
      );
      final edge = nearestOnEllipse(handles, point) - handles[0];
      final flat = Offset(
        edge.dx * cos(-turn) - edge.dy * sin(-turn),
        edge.dx * sin(-turn) + edge.dy * cos(-turn),
      );
      expect(pow(flat.dx / a, 2) + pow(flat.dy / b, 2), closeTo(1, 1e-6));
    }
    // A handle on the middle does not divide by zero.
    expect(
      nearestOnEllipse(List.filled(3, Offset.zero), Offset.zero).isFinite,
      isTrue,
    );
  });

  for (final kind in GuideKind.values) {
    test('${kind.name} führt den Stift', () {
      final tool = Tool.guide(kind: kind) as GuideTool;
      final handler = GuideHandler(tool)..handles = guideHandles(kind, view);
      for (final transform in [
        const CameraTransform(1),
        const CameraTransform(1, Offset(30, 60), 2.5, .4),
      ]) {
        final start = transform.globalToLocal(const Offset(250, 180));
        handler.follow(false);
        expect(
          handler.getPointerPosition(start, view.size, transform),
          _near(start),
        );
        final places = <Offset>[];
        for (var i = 1; i < 30; i++) {
          handler.follow(true);
          final pen = start + Offset(i * 7, i * 5 + sin(i) * 3);
          final place = handler.getPointerPosition(pen, view.size, transform);
          expect(place.isFinite, isTrue);
          if (isSymmetry(kind)) expect(place, pen);
          if (i > 3) places.add(place);
        }
        if (isSymmetry(kind) || kind == .ellipse) continue;
        final way = places.last - start;
        for (final place in places) {
          final e = place - start;
          expect(
            (e.dx * way.dy - e.dy * way.dx).abs() / way.distance,
            lessThan(1e-6),
          );
        }
      }
      // Tools that do not draw strokes are left alone.
      handler.follow(null);
      expect(
        handler.getPointerPosition(const Offset(3, 4), view.size),
        const Offset(3, 4),
      );
    });
  }

  test('ein Werkzeug von später wird zur Spiegelung', () {
    final json = Tool.guide(kind: .mandala, parts: 12).toJson();
    expect((Tool.fromJson(json) as GuideTool).parts, 12);
    expect(
      (Tool.fromJson({...json, 'kind': 'neu'}) as GuideTool).kind,
      GuideKind.mirror,
    );
  });
}

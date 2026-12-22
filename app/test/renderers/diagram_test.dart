import 'dart:math';

import 'package:butterfly/renderers/diagram_layout.dart';
import 'package:butterfly/renderers/renderer.dart';
import 'package:butterfly/views/diagram.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

const _ink = Color(0xFF000000);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final shape in DiagramShape.values) {
    test('lines end at the edge of ${shape.name}', () {
      final plan = DiagramPlan(
        DiagramContent(
          nodes: [DiagramNode(id: 'a', shape: shape)],
        ),
        _ink,
      );
      final box = plan.boxes['a']!;
      final outline = diagramOutline(shape, box.rect);
      for (final target in const [
        Offset(500, 0),
        Offset(-500, 30),
        Offset(20, 500),
        Offset(-40, -500),
        Offset(300, 200),
        Offset(-300, -170),
      ]) {
        final arm = target - box.center;
        final end = box.border(target) - box.center;
        final step = arm / arm.distance;
        expect(outline.contains(box.center + end - step), isTrue);
        expect(outline.contains(box.center + end + step), isFalse);
      }
    });
  }

  test('new symbols never cover others', () {
    var content = const DiagramContent(nodes: [DiagramNode(id: '0')]);
    for (var i = 1; i < 14; i++) {
      final place = DiagramPlan(content, _ink).freePlace('0');
      content = content.add(
        DiagramNode(
          id: '$i',
          shape: DiagramShape.attribute,
          center: Point(place.dx, place.dy),
        ),
        to: '0',
      );
    }
    final boxes = DiagramPlan(content, _ink).boxes.values.toList();
    for (final (i, box) in boxes.indexed) {
      for (final other in boxes.skip(i + 1)) {
        expect(box.rect.overlaps(other.rect), isFalse);
      }
    }
  });

  test('a point finds its way back on a turned diagram', () {
    final diagram = DiagramRenderer(
      PadElement.diagram(
        position: const Point(300, 200),
        scale: 1.5,
        rotation: 40,
        content: const DiagramContent(
          nodes: [
            DiagramNode(id: 'a'),
            DiagramNode(id: 'b', center: Point(300, 90)),
          ],
        ),
      ) as DiagramElement,
    );
    const local = Offset(300, 90);
    final page = diagram.transformPoint(diagram.toPage(local));
    expect((diagramPoint(diagram, page) - local).distance, lessThan(.001));
  });
}

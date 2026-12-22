import 'dart:math';

import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter/painting.dart';
import 'package:butterfly/helpers/point.dart';

const diagramFontSize = 17.0;
const _maxTextWidth = 200.0;

/// A calm color for each kind of symbol. They work on white and dark paper.
Color diagramColor(DiagramShape shape) => switch (shape) {
  .entity || .weakEntity => const Color(0xFF3B82F6),
  .relationship || .weakRelationship => const Color(0xFFF59E0B),
  .generalization => const Color(0xFF8B5CF6),
  _ => const Color(0xFF22A861),
};

String diagramShapeName(DiagramShape shape) => switch (shape) {
  .entity => 'Entität',
  .weakEntity => 'Schwache Entität',
  .relationship => 'Beziehung',
  .weakRelationship => 'Identifizierende Beziehung',
  .attribute => 'Attribut',
  .keyAttribute => 'Schlüssel',
  .multiAttribute => 'Mehrwertiges Attribut',
  .derivedAttribute => 'Abgeleitetes Attribut',
  .generalization => 'Generalisierung',
};

/// The outline of a symbol that fills [rect].
Path diagramOutline(DiagramShape shape, Rect rect) => switch (shape) {
  .entity || .weakEntity => Path()..addRect(rect),
  .relationship || .weakRelationship =>
    Path()..addPolygon([
      rect.topCenter,
      rect.centerRight,
      rect.bottomCenter,
      rect.centerLeft,
    ], true),
  .generalization =>
    Path()
      ..addPolygon([rect.topCenter, rect.bottomRight, rect.bottomLeft], true),
  _ => Path()..addOval(rect),
};

bool _isDouble(DiagramShape shape) =>
    shape == .weakEntity ||
    shape == .weakRelationship ||
    shape == .multiAttribute;

Path _dashed(Path path) {
  final result = Path();
  for (final metric in path.computeMetrics()) {
    for (var at = 0.0; at < metric.length; at += 10) {
      result.addPath(metric.extractPath(at, at + 6), Offset.zero);
    }
  }
  return result;
}

/// Draws a symbol without its text, on the page as well as in the palette.
void paintDiagramShape(
  Canvas canvas,
  DiagramShape shape,
  Rect rect,
  Color line, {
  double width = 1.8,
}) {
  final outline = diagramOutline(shape, rect);
  final stroke = Paint()
    ..color = line
    ..style = PaintingStyle.stroke
    ..strokeJoin = StrokeJoin.round
    ..strokeWidth = width;
  canvas
    ..drawPath(
      outline,
      Paint()..color = diagramColor(shape).withValues(alpha: .2),
    )
    ..drawPath(shape == .derivedAttribute ? _dashed(outline) : outline, stroke);
  if (_isDouble(shape)) {
    final gap = width * 2.4;
    canvas.drawPath(
      diagramOutline(
        shape,
        shape == .weakRelationship
            ? Rect.fromCenter(
                center: rect.center,
                width: rect.width - gap * 4,
                height: rect.height - gap * 4 * rect.height / rect.width,
              )
            : rect.deflate(gap),
      ),
      stroke,
    );
  }
}

class DiagramBox {
  final DiagramNode node;
  final TextPainter text;
  final Rect rect;

  const DiagramBox(this.node, this.text, this.rect);

  Offset get center => rect.center;

  Offset get textOrigin =>
      center -
      Offset(text.width / 2, text.height / 2) +
      // The triangle has its room below the middle.
      (node.shape == .generalization
          ? Offset(0, rect.height * .16)
          : Offset.zero);

  /// Where a line from the center towards [target] leaves the symbol.
  Offset border(Offset target) {
    final arm = target - center;
    if (arm.distance < .01) return center;
    final x = arm.dx.abs() / (rect.width / 2);
    final y = arm.dy.abs() / (rect.height / 2);
    final shape = node.shape;
    if (shape == .generalization) {
      final down = arm.dy > 0 ? arm.dy / (rect.height / 2) : 0.0;
      // Side of the triangle: half the width at the height of the center.
      final side = x * 2 - arm.dy / (rect.height / 2);
      return center + arm / max(down, side);
    }
    return center +
        arm /
            (shape.isEntity
                ? max(x, y)
                : shape.isRelationship
                ? x + y
                : sqrt(x * x + y * y));
  }
}

class DiagramLine {
  final DiagramEdge edge;
  final Offset from, to;
  final TextPainter? text;
  final Offset label;

  const DiagramLine(this.edge, this.from, this.to, this.text, this.label);

  Offset get middle => (from + to) / 2;
}

/// Works out the size of all symbols and the ends of all lines.
class DiagramPlan {
  final Color foreground;
  final Map<String, DiagramBox> boxes = {};
  final List<DiagramLine> lines = [];
  late final Rect bounds;

  DiagramPlan(DiagramContent content, this.foreground) {
    for (final node in content.nodes) {
      boxes[node.id] = _createBox(node);
    }
    for (final edge in content.edges) {
      final from = boxes[edge.from], to = boxes[edge.to];
      if (from == null || to == null) continue;
      lines.add(_createLine(edge, from, to));
    }
    var area = boxes.isEmpty
        ? Rect.zero
        : boxes.values
              .map((e) => e.rect)
              .reduce((a, b) => a.expandToInclude(b));
    for (final line in lines) {
      if (line.text case final text?) {
        area = area.expandToInclude(
          Rect.fromCenter(
            center: line.label,
            width: text.width,
            height: text.height,
          ),
        );
      }
    }
    bounds = area.inflate(3);
  }

  TextPainter _createText(String text, {bool underline = false}) => TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        color: foreground,
        fontSize: diagramFontSize,
        height: 1.2,
        decoration: underline ? TextDecoration.underline : null,
        decorationColor: foreground,
      ),
    ),
    textAlign: TextAlign.center,
    textDirection: TextDirection.ltr,
  )..layout(maxWidth: _maxTextWidth);

  DiagramBox _createBox(DiagramNode node) {
    final shape = node.shape;
    final typed = node.text.trim();
    final text = _createText(
      typed.isEmpty ? (shape == .generalization ? 'ist' : ' ') : typed,
      underline: shape == .keyAttribute && typed.isNotEmpty,
    );
    final size = switch (shape) {
      .entity ||
      .weakEntity => Size(max(110, text.width + 36), max(48, text.height + 24)),
      .relationship || .weakRelationship => Size(
        max(120, text.width * 1.35 + 60),
        max(68, text.height * 1.7 + 34),
      ),
      .generalization => Size(
        max(72, text.width * 1.6 + 32),
        max(58, text.height * 1.6 + 28),
      ),
      _ => Size(
        max(96, text.width * 1.2 + 34),
        max(44, text.height * 1.2 + 18),
      ),
    };
    return DiagramBox(
      node,
      text,
      Rect.fromCenter(
        center: node.center.toOffset(),
        width: size.width,
        height: size.height,
      ),
    );
  }

  DiagramLine _createLine(DiagramEdge edge, DiagramBox from, DiagramBox to) {
    final start = from.border(to.center), end = to.border(from.center);
    final text = edge.text.trim().isEmpty
        ? null
        : _createText(edge.text.trim());
    // A cardinality stands closer to the entity it belongs to.
    final at = from.node.shape.isEntity == to.node.shape.isEntity
        ? .5
        : from.node.shape.isEntity
        ? .35
        : .65;
    final arm = end - start;
    final length = arm.distance;
    var normal = length < .01
        ? const Offset(0, -1)
        : Offset(arm.dy, -arm.dx) / length;
    // Above the line, or to the right of an upright one.
    if (normal.dy > .001 || normal.dy.abs() <= .001 && normal.dx < 0) {
      normal = -normal;
    }
    final label = text == null
        ? Offset.zero
        : start +
              arm * at +
              normal *
                  (5 +
                      normal.dx.abs() * text.width / 2 +
                      normal.dy.abs() * text.height / 2);
    return DiagramLine(edge, start, end, text, label);
  }

  /// Both strokes of a double line, or the only one.
  List<(Offset, Offset)> strokes(DiagramLine line) {
    if (!line.edge.total) return [(line.from, line.to)];
    final arm = line.to - line.from;
    if (arm.distance < .01) return const [];
    final aside = Offset(arm.dy, -arm.dx) / arm.distance * 2.4;
    return [
      (line.from + aside, line.to + aside),
      (line.from - aside, line.to - aside),
    ];
  }

  DiagramLine? lineAt(Offset point, double tolerance) {
    for (final line in lines) {
      final arm = line.to - line.from;
      final length = arm.distanceSquared;
      final rel = point - line.from;
      final at = length < .01
          ? 0.0
          : ((rel.dx * arm.dx + rel.dy * arm.dy) / length).clamp(0.0, 1.0);
      if ((rel - arm * at).distance <= tolerance ||
          line.text != null &&
              (point - line.label).distance <= tolerance * 1.5) {
        return line;
      }
    }
    return null;
  }

  /// A free place for a symbol next to [id], close to it and clear of others.
  Offset freePlace(String id) {
    final box = boxes[id];
    if (box == null) return Offset.zero;
    for (var distance = 1.0; distance < 6; distance += .5) {
      for (final angle in const [0.0, .5, 1.5, 1.0, .25, 1.75, .75, 1.25]) {
        final place =
            box.center +
            Offset(
              cos(angle * pi) * 200 * distance,
              sin(angle * pi) * 110 * distance,
            );
        final room = Rect.fromCenter(center: place, width: 140, height: 76);
        if (boxes.values.every((e) => !e.rect.overlaps(room))) return place;
      }
    }
    return box.center + const Offset(0, 120);
  }

  void paint(Canvas canvas) {
    final stroke = Paint()
      ..color = foreground
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.8;
    for (final line in lines) {
      for (final (from, to) in strokes(line)) {
        canvas.drawLine(from, to, stroke);
      }
      if (line.text case final text?) {
        text.paint(
          canvas,
          line.label - Offset(text.width / 2, text.height / 2),
        );
      }
    }
    for (final box in boxes.values) {
      paintDiagramShape(canvas, box.node.shape, box.rect, foreground);
      box.text.paint(canvas, box.textOrigin);
    }
  }

  void dispose() {
    for (final box in boxes.values) {
      box.text.dispose();
    }
    for (final line in lines) {
      line.text?.dispose();
    }
  }
}

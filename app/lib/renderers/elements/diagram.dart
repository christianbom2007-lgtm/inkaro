part of '../renderer.dart';

class DiagramRenderer extends Renderer<DiagramElement> {
  DiagramRenderer(super.element, [super.layer]);

  DiagramPlan? _plan;

  DiagramPlan get plan =>
      _plan ??= DiagramPlan(element.content, element.foreground.toColor());

  Offset toPage(Offset local) =>
      element.position.toOffset() + local * element.scale;

  Rect boxRect(DiagramBox box) =>
      Rect.fromPoints(toPage(box.rect.topLeft), toPage(box.rect.bottomRight));

  @override
  Rect get rect => Rect.fromPoints(
    toPage(plan.bounds.topLeft),
    toPage(plan.bounds.bottomRight),
  );

  @override
  void dispose() {
    _plan?.dispose();
    _plan = null;
    super.dispose();
  }

  @override
  void build(
    Canvas canvas,
    Size size,
    NoteData document,
    DocumentPage page,
    DocumentInfo info,
    CameraTransform transform, [
    ColorScheme? colorScheme,
    bool foreground = false,
  ]) {
    canvas
      ..save()
      ..translate(element.position.x, element.position.y)
      ..scale(element.scale);
    plan.paint(canvas);
    canvas.restore();
  }

  @override
  void buildSvg(
    XmlDocument xml,
    NoteData document,
    DocumentPage page,
    Rect viewportRect,
  ) {
    if (!rect.overlaps(viewportRect)) return;
    final svg = xml.getElement('svg');
    if (svg == null) return;
    final group = svg.createElement(
      'g',
      attributes: {
        'transform':
            'translate(${element.position.x} ${element.position.y}) '
            'scale(${element.scale})',
      },
    );
    String hex(Color color) =>
        SRGBColor(color.toARGB32()).toHexString(alpha: false);
    final ink = hex(plan.foreground);
    void write(TextPainter text, Offset origin, {bool underline = false}) {
      for (final line in text.computeLineMetrics()) {
        final range = text.getLineBoundary(
          text.getPositionForOffset(
            Offset(line.left + 1, line.baseline - line.ascent / 2),
          ),
        );
        group
            .createElement(
              'text',
              attributes: {
                'x': '${origin.dx + text.width / 2}',
                'y': '${origin.dy + line.baseline}',
                'text-anchor': 'middle',
                'font-family': 'sans-serif',
                'font-size': '$diagramFontSize',
                'fill': ink,
                if (underline) 'text-decoration': 'underline',
              },
            )
            .innerText = range
            .textInside(text.plainText)
            .trimRight();
      }
    }

    for (final line in plan.lines) {
      for (final (from, to) in plan.strokes(line)) {
        group.createElement(
          'line',
          attributes: {
            'x1': '${from.dx}',
            'y1': '${from.dy}',
            'x2': '${to.dx}',
            'y2': '${to.dy}',
            'stroke': ink,
            'stroke-width': '1.8',
          },
        );
      }
      if (line.text case final text?) {
        write(text, line.label - Offset(text.width / 2, text.height / 2));
      }
    }
    for (final box in plan.boxes.values) {
      final shape = box.node.shape;
      void outline(Rect rect, {bool filled = false}) {
        String points(List<Offset> list) =>
            list.map((e) => '${e.dx},${e.dy}').join(' ');
        group.createElement(
          shape.isEntity
              ? 'rect'
              : shape.isAttribute
              ? 'ellipse'
              : 'polygon',
          attributes: {
            if (shape.isEntity) ...{
              'x': '${rect.left}',
              'y': '${rect.top}',
              'width': '${rect.width}',
              'height': '${rect.height}',
            } else if (shape.isAttribute) ...{
              'cx': '${rect.center.dx}',
              'cy': '${rect.center.dy}',
              'rx': '${rect.width / 2}',
              'ry': '${rect.height / 2}',
            } else
              'points': points(
                shape == .generalization
                    ? [rect.topCenter, rect.bottomRight, rect.bottomLeft]
                    : [
                        rect.topCenter,
                        rect.centerRight,
                        rect.bottomCenter,
                        rect.centerLeft,
                      ],
              ),
            'fill': filled ? hex(diagramColor(shape)) : 'none',
            if (filled) 'fill-opacity': '0.2',
            'stroke': ink,
            'stroke-width': '1.8',
            if (shape == .derivedAttribute) 'stroke-dasharray': '6 4',
          },
        );
      }

      outline(box.rect, filled: true);
      if (shape == .weakEntity || shape == .multiAttribute) {
        outline(box.rect.deflate(4.3));
      } else if (shape == .weakRelationship) {
        outline(
          Rect.fromCenter(
            center: box.center,
            width: box.rect.width - 17.3,
            height: box.rect.height * (1 - 17.3 / box.rect.width),
          ),
        );
      }
      write(box.text, box.textOrigin, underline: shape == .keyAttribute);
    }
  }

  @override
  DiagramRenderer _transform({
    required Offset position,
    required double rotation,
    required double shear,
    double scaleX = 1,
    double scaleY = 1,
    double strokeWidthFactor = 1,
  }) {
    // The symbols keep their shape, so both directions share one scale.
    final factor = sqrt((scaleX * scaleY).abs());
    final arm = element.position.toOffset() - rect.topLeft;
    return DiagramRenderer(
      element.copyWith(
        position: (position + arm * factor).toPoint(),
        scale: element.scale * factor,
        rotation: rotation,
        shear: shear,
      ),
      layer,
    );
  }
}

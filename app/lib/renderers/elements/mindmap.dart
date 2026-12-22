part of '../renderer.dart';

class MindmapRenderer extends Renderer<MindmapElement> {
  MindmapRenderer(super.element, [super.layer]);

  MindmapPlan? _plan;

  MindmapPlan get plan => _plan ??= MindmapPlan(
    element.root,
    element.layout,
    element.foreground.toColor(),
  );

  Offset toPage(Offset local) =>
      element.position.toOffset() + local * element.scale;

  Rect boxRect(MindmapBox box) =>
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
    for (final box in plan.boxes.values) {
      if (box.parent == null) continue;
      final (from, first, second, to) = plan.connection(box);
      group.createElement(
        'path',
        attributes: {
          'd':
              'M ${from.dx} ${from.dy} C ${first.dx} ${first.dy} '
              '${second.dx} ${second.dy} ${to.dx} ${to.dy}',
          'fill': 'none',
          'stroke': hex(box.color),
          'stroke-width': box.depth == 1 ? '3' : '2',
          'stroke-linecap': 'round',
        },
      );
    }
    for (final box in plan.boxes.values) {
      final filled = box.depth < 2;
      final bounds = filled ? box.rect : box.rect.deflate(.75);
      group.createElement(
        'rect',
        attributes: {
          'x': '${bounds.left}',
          'y': '${bounds.top}',
          'width': '${bounds.width}',
          'height': '${bounds.height}',
          'rx': '${plan.radius(box).x}',
          'fill': hex(box.color),
          if (!filled) ...{
            'fill-opacity': '0.1',
            'stroke': hex(box.color),
            'stroke-width': '1.5',
          },
        },
      );
      final style = box.text.text!.style!;
      final origin =
          box.center - Offset(box.text.width / 2, box.text.height / 2);
      for (final line in box.text.computeLineMetrics()) {
        final range = box.text.getLineBoundary(
          box.text.getPositionForOffset(
            Offset(line.left + 1, line.baseline - line.ascent / 2),
          ),
        );
        group
            .createElement(
              'text',
              attributes: {
                'x': '${box.center.dx}',
                'y': '${origin.dy + line.baseline}',
                'text-anchor': 'middle',
                'font-family': 'sans-serif',
                'font-size': '${style.fontSize}',
                'font-weight': box.depth < 2 ? '600' : '400',
                'fill': hex(style.color!),
              },
            )
            .innerText = range
            .textInside(box.text.plainText)
            .trimRight();
      }
    }
  }

  @override
  MindmapRenderer _transform({
    required Offset position,
    required double rotation,
    required double shear,
    double scaleX = 1,
    double scaleY = 1,
    double strokeWidthFactor = 1,
  }) {
    // A map keeps its shape, so both directions share one scale.
    final factor = sqrt((scaleX * scaleY).abs());
    final arm = element.position.toOffset() - rect.topLeft;
    return MindmapRenderer(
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

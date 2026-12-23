part of 'texture.dart';

/// Dotted paper is stored as thin lines of which wide ones in the colour of
/// the paper leave only small squares. Real dots are round.
({double left, double top, double radius})? _dots(PatternTexture texture) {
  final gap = texture.boxHeight - texture.boxYStroke;
  if (texture.boxWidth <= 0 ||
      texture.boxHeight <= 0 ||
      texture.boxXCount <= 0 ||
      texture.boxYCount <= 0 ||
      texture.boxXSpace != 0 ||
      texture.boxYSpace != 0 ||
      texture.boxYColor != texture.boxColor ||
      gap <= 0 ||
      gap > texture.boxHeight / 3) {
    return null;
  }
  return (
    left: texture.boxWidth,
    top: texture.boxHeight,
    radius: min(gap, texture.boxXStroke) * .42,
  );
}

void drawPatternTextureOnCanvas(
  PatternTexture texture,
  Canvas canvas,
  double scale,
  Offset offset,
  Size size, [
  Offset translation = .zero,
  bool extraLines = false,
]) {
  canvas.drawRect(
    Rect.fromLTWH(translation.dx, translation.dy, size.width, size.height),
    Paint()
      ..color = texture.boxColor.toColor()
      ..style = PaintingStyle.fill,
  );
  if (scale <= 0) return;
  if (_dots(texture) case final dots?) {
    final radius = dots.radius * scale;
    // From far away they would only be noise.
    if (dots.left * scale < 5) return;
    final paint = Paint()
      ..strokeWidth = radius * 2
      ..strokeCap = StrokeCap.round
      ..color = texture.boxXColor.toColor();
    final extra = extraLines ? 1 : 0;
    final fromX = (offset.dx / dots.left).floor() - extra;
    final fromY = (offset.dy / dots.top - .5).floor() - extra;
    final points = <Offset>[];
    final right = size.width + radius + extra * dots.left * scale;
    final bottom = size.height + radius + extra * dots.top * scale;
    for (var i = fromX; ; i++) {
      final x = (i * dots.left - offset.dx) * scale;
      if (x > right) break;
      for (var j = fromY; ; j++) {
        final y = ((j + .5) * dots.top - offset.dy) * scale;
        if (y > bottom) break;
        points.add(Offset(x + translation.dx, y + translation.dy));
      }
    }
    canvas.drawPoints(PointMode.points, points, paint);
    return;
  }
  if (texture.boxWidth > 0 && texture.boxXCount > 0) {
    var relativeWidth = texture.boxWidth * scale;
    var relativeSpace = texture.boxXSpace * scale;
    final part = texture.boxWidth * texture.boxXCount + texture.boxXSpace;
    final relativePart = relativeWidth * texture.boxXCount + relativeSpace;
    int xCount = (offset.dx / part).floor();
    if (extraLines) xCount--;
    double x = xCount * part - offset.dx;
    x *= scale;
    final xLimit = size.width + (extraLines ? relativePart : 0);

    int count = 0;
    final line = Paint()
      ..strokeWidth = texture.boxXStroke * scale
      ..color = texture.boxXColor.toColor();
    while (x < xLimit) {
      canvas.drawLine(
        Offset(x + translation.dx, 0 + translation.dy),
        Offset(x + translation.dx, size.height + translation.dy),
        line,
      );
      count++;
      if (count >= texture.boxXCount) {
        count = 0;
        x += relativeSpace;
      }
      x += relativeWidth;
    }
  }
  if (texture.boxHeight > 0 && texture.boxYCount > 0) {
    var relativeHeight = texture.boxHeight * scale;
    var relativeSpace = texture.boxYSpace * scale;
    final part = texture.boxHeight * texture.boxYCount + texture.boxYSpace;
    final relativePart = relativeHeight * texture.boxYCount + relativeSpace;
    int yCount = (offset.dy / part).floor();
    if (extraLines) yCount--;
    double y = yCount * part + -offset.dy;
    y *= scale;
    final yLimit = size.height + (extraLines ? relativePart : 0);
    int count = 0;
    final line = Paint()
      ..strokeWidth = texture.boxYStroke * scale
      ..color = texture.boxYColor.toColor();
    while (y < yLimit) {
      canvas.drawLine(
        Offset(0 + translation.dx, y + translation.dy),
        Offset(size.width + translation.dx, y + translation.dy),
        line,
      );
      count++;
      if (count >= texture.boxYCount) {
        count = 0;
        y += relativeSpace;
      }
      y += relativeHeight;
    }
  }
}

void drawPatternTextureOnSvg(
  PatternTexture texture,
  XmlDocument xml,
  Offset offset,
  Size size, [
  Offset translation = .zero,
  bool extraLines = false,
]) {
  final id = createUniqueId();
  var g = xml
      .getOrCreateElement('svg')
      .createElement('g', id: 'pattern-texture-$id');

  g.createElement(
    'rect',
    attributes: {
      'x': '${translation.dx}px',
      'y': '${translation.dy}px',
      'width': '${size.width}px',
      'height': '${size.height}px',
      'fill': texture.boxColor.toHexString(alpha: false),
      'fill-opacity': '${texture.boxColor.a / 255}',
    },
  );
  if (_dots(texture) case final dots?) {
    final fromX = (offset.dx / dots.left).floor();
    final fromY = (offset.dy / dots.top - .5).floor();
    for (var i = fromX; ; i++) {
      final x = i * dots.left - offset.dx;
      if (x > size.width + dots.radius) break;
      for (var j = fromY; ; j++) {
        final y = (j + .5) * dots.top - offset.dy;
        if (y > size.height + dots.radius) break;
        g.createElement(
          'circle',
          attributes: {
            'cx': '${translation.dx + x}px',
            'cy': '${translation.dy + y}px',
            'r': '${dots.radius}',
            'fill': texture.boxXColor.toHexString(alpha: false),
            'fill-opacity': '${texture.boxXColor.a / 255}',
          },
        );
      }
    }
    return;
  }
  if (texture.boxWidth > 0 && texture.boxXCount > 0) {
    final part = texture.boxWidth * texture.boxXCount + texture.boxXSpace;
    final xLimit = size.width + (extraLines ? part : 0);
    int xCount = (offset.dx / part).floor();
    if (extraLines) xCount--;
    double x = xCount * part - offset.dx;

    int count = 0;
    while (x < xLimit) {
      final currentX = translation.dx + x;
      g.createElement(
        'line',
        attributes: {
          'x1': '${currentX}px',
          'y1': '${translation.dy}px',
          'x2': '${currentX}px',
          'y2': '${translation.dy + size.height}px',
          'stroke': texture.boxXColor.toHexString(alpha: false),
          'stroke-opacity': '${texture.boxXColor.a / 255}',
          'stroke-width': '${texture.boxXStroke}',
        },
      );
      count++;
      if (count >= texture.boxXCount) {
        count = 0;
        x += texture.boxXSpace;
      }
      x += texture.boxWidth;
    }
  }
  if (texture.boxHeight > 0 && texture.boxYCount > 0) {
    final part = texture.boxHeight * texture.boxYCount + texture.boxYSpace;
    final yLimit = size.height + (extraLines ? part : 0);
    int yCount = (offset.dy / part).floor();
    if (extraLines) yCount--;
    double y = yCount * part - offset.dy;

    int count = 0;
    while (y < yLimit) {
      final currentY = translation.dy + y;
      g.createElement(
        'line',
        attributes: {
          'x1': '${translation.dx}px',
          'y1': '${currentY}px',
          'x2': '${translation.dx + size.width}px',
          'y2': '${currentY}px',
          'stroke': texture.boxYColor.toHexString(alpha: false),
          'stroke-opacity': '${texture.boxYColor.a / 255}',
          'stroke-width': '${texture.boxYStroke}',
        },
      );
      count++;
      if (count >= texture.boxYCount) {
        count = 0;
        y += texture.boxYSpace;
      }
      y += texture.boxHeight;
    }
  }
}

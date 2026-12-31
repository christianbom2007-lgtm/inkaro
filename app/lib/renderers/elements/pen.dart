part of '../renderer.dart';

/// Marks a stroke that is only seen after rubbing over it.
const secretInk = 'geheim';

class PenRenderer extends Renderer<PenElement> {
  PenRenderer(super.element, [super.layer]);

  late final Rect _pointRect = _calculateRect(element.points);

  @override
  Rect get rect => _paintBounds ?? _computePaths();

  @override
  Rect get expandedRect =>
      Renderer._expandedAabbFor(rect, rotation * pi / 180, shear);

  bool get hasStrokeAndFill =>
      element.property.paint.previewColor.a > 0 &&
      element.property.fillPaint.previewColor.a > 0;

  /// Translucent strokes mark something. They belong between the page and the
  /// ink, so that writing and printed text stay fully readable.
  bool get isHighlighter =>
      element.property.tip == null &&
      _marks(element.property.paint, element.property.fillPaint);

  static bool _marks(ElementPaint paint, ElementPaint fill) =>
      paint is SolidElementPaint &&
      paint.blur == 0 &&
      paint.color.a > 0 &&
      paint.color.a < 0xE0 &&
      fill.previewColor.a == 0;

  /// Whether [renderer] is something drawn with a marker. Holding the pen still
  /// turns the stroke of a marker into a straight line, which is a shape.
  static bool isMarker(Renderer renderer) => switch (renderer) {
    PenRenderer() => renderer.isHighlighter,
    ShapeRenderer(:final element) => _marks(
      element.property.paint,
      switch (element.property.shape) {
        CircleShape(:final fillPaint) ||
        RectangleShape(:final fillPaint) ||
        TriangleShape(:final fillPaint) => fillPaint,
        LineShape() => const .solid(color: SRGBColor.transparent),
      },
    ),
    _ => false,
  };

  /// Set right before painting. On a dark ground a highlighter only replaces
  /// what is darker than itself, so that light writing keeps its exact colour.
  /// On a light ground it darkens.
  bool onDarkGround = false;

  BlendMode get highlighterBlend =>
      onDarkGround ? BlendMode.lighten : BlendMode.multiply;

  /// The same hue, but deep enough for light writing to stand out from it, as
  /// if the paper itself had this colour.
  static Color deepened(Color color) {
    double linear(double v) =>
        v <= .04045 ? v / 12.92 : pow((v + .055) / 1.055, 2.4).toDouble();
    double curved(double v) =>
        v <= .0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - .055;
    final light = color.withValues(alpha: 1).computeLuminance();
    // A stronger marker is brighter, but white on it always stays readable.
    final wanted = (color.a * .26).clamp(.07, .17);
    final scale = light <= wanted ? 1.0 : wanted / light;
    return Color.from(
      alpha: 1,
      red: curved(linear(color.r) * scale),
      green: curved(linear(color.g) * scale),
      blue: curved(linear(color.b) * scale),
    );
  }

  /// Whether highlighters shine on a dark ground, as they do under black light.
  static bool glows = true;

  /// Secret strokes are only hidden while that effect is on. Without it they
  /// are ordinary ink, so nothing written with it is ever lost.
  static bool hidesSecrets = false;

  bool get isSecret => element.extra[secretInk] == true;
  bool get isHidden => hidesSecrets && isSecret;

  bool get isGlowing => glows && onDarkGround && isHighlighter;

  /// The shape that is filled with ink.
  Path? get outline {
    if (element.points.isEmpty) return null;
    _ensurePaths();
    return _cachedStrokePath;
  }

  BrushPainter? _brush;

  Path? _cachedFillPath;
  Path? _cachedStrokePath;
  Rect? _paintBounds;
  PathHitCalculator? _cachedHitCalculator;
  final _strokePaint = ElementPaintRenderer();
  final _fillPaint = ElementPaintRenderer();

  void _ensurePaths() {
    if (_cachedFillPath == null && _cachedStrokePath == null) {
      _computePaths();
    }
  }

  static Rect _calculateRect(List<PathPoint> points) {
    if (points.isEmpty) return Rect.zero;
    var left = points.first.x;
    var top = points.first.y;
    var right = left;
    var bottom = top;
    for (final point in points.skip(1)) {
      left = min(left, point.x);
      top = min(top, point.y);
      right = max(right, point.x);
      bottom = max(bottom, point.y);
    }
    return Rect.fromLTRB(left, top, right, bottom);
  }

  void _clearCachedPaths() {
    _brush?.dispose();
    _brush = null;
    _cachedFillPath = null;
    _cachedStrokePath = null;
    _cachedHitCalculator = null;
  }

  /// Takes over the outline of [other] if this is the same stroke at another
  /// place. Working out the outline is the most expensive part of a stroke.
  void adoptOutline(PenRenderer other) {
    final bounds = other._paintBounds;
    final points = element.points, old = other.element.points;
    if (bounds == null ||
        points.isEmpty ||
        points.length != old.length ||
        other._cachedFillPath == null && other._cachedStrokePath == null ||
        element.zoom != other.element.zoom ||
        element.property != other.element.property ||
        element.property.tip != null) {
      return;
    }
    final offset = points.first.toOffset() - old.first.toOffset();
    for (var i = 0; i < points.length; i++) {
      if (points[i].pressure != old[i].pressure ||
          (points[i].x - old[i].x - offset.dx).abs() > 1e-6 ||
          (points[i].y - old[i].y - offset.dy).abs() > 1e-6) {
        return;
      }
    }
    _cachedFillPath = other._cachedFillPath?.shift(offset);
    _cachedStrokePath = other._cachedStrokePath?.shift(offset);
    _paintBounds = bounds.shift(offset);
  }

  Rect _computePaths() {
    final points = element.points;
    if (points.isEmpty) return Rect.zero;
    final property = element.property;
    final origin = _pointRect.center;
    Path? fillPath, strokePath;

    if (property.fillPaint.previewColor.a > 0) {
      fillPath = Path();
      final first = points.first.toOffset() - origin;
      fillPath.moveTo(first.dx, first.dy);
      for (var i = 1; i < points.length; i++) {
        final point = points[i].toOffset() - origin;
        fillPath.lineTo(point.dx, point.dy);
      }
    }

    if (property.paint.previewColor.a > 0) {
      for (final outlinePoints in _getOutlines()) {
        if (outlinePoints.isEmpty) continue;
        strokePath ??= Path();
        if (outlinePoints.length < 2) {
          strokePath.addOval(
            Rect.fromCircle(center: outlinePoints[0], radius: 1),
          );
        } else {
          strokePath.moveTo(outlinePoints[0].dx, outlinePoints[0].dy);
          for (final (control, end) in _outlineCurves(outlinePoints)) {
            strokePath.quadraticBezierTo(
              control.dx,
              control.dy,
              end.dx,
              end.dy,
            );
          }
        }
      }
    }
    // Flutter paths store coordinates at single precision. Measure near the
    // origin so moving a stroke does not change its bounds relative to its points.
    final fill = fillPath?.getBounds();
    final stroke = strokePath?.getBounds();
    final bounds = fill == null
        ? stroke
        : stroke?.expandToInclude(fill) ?? fill;
    _cachedFillPath = fillPath?.shift(origin);
    _cachedStrokePath = strokePath?.shift(origin);
    final all = bounds?.shift(origin) ?? _pointRect;
    if (property.tip case final tip? when property.paint.previewColor.a > 0) {
      _brush?.dispose();
      _brush = BrushPainter(
        points,
        tip: tip,
        width: max(.1, property.strokeWidth),
        thinning: property.thinning.clamp(0, 1),
        streamline: property.streamline,
        taper: property.taper ?? 0,
        color: property.paint.previewColor.toColor(),
        outline: all,
      );
      return _paintBounds = _brush!.bounds;
    }
    return _paintBounds = all;
  }

  bool shouldSimulatePressure() {
    final points = element.points;
    if (points.length < 2) return true;
    final pressure = points[1].pressure;
    for (var i = 2; i < points.length; i++) {
      if (points[i].pressure != pressure) return false;
    }
    return true;
  }

  @override
  Future<void> setup(
    TransformCubit transformCubit,
    NoteData document,
    AssetService assetService,
    DocumentPage page,
  ) async {
    final points = element.points;
    if (points.isEmpty) return;
    final property = element.property;
    await Future.wait([
      _strokePaint.setup(property.paint, document, assetService),
      _fillPaint.setup(property.fillPaint, document, assetService),
      if (property.tip case final tip?) BrushPainter.load(tip),
    ]);
    await super.setup(transformCubit, document, assetService, page);
  }

  @override
  void dispose() {
    _strokePaint.dispose();
    _fillPaint.dispose();
    _clearCachedPaths();
    super.dispose();
  }

  @override
  bool onAssetUpdate(
    NoteData document,
    AssetService assetService,
    DocumentPage page,
    String path,
  ) => _strokePaint.uses(path) || _fillPaint.uses(path);

  @override
  void onHidden(
    EditorController editorController,
    DocumentLoaded blocState,
    CameraTransform renderTransform,
    ui.Size size,
  ) {
    _clearCachedPaths();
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
    _build(canvas);
  }

  /// Without a page, for samples.
  void draw(Canvas canvas) => _build(canvas);

  void buildCombined(Canvas canvas) {
    _build(canvas, combined: true);
  }

  void _build(Canvas canvas, {bool combined = false}) {
    final points = element.points;
    if (points.isEmpty) return;
    final property = element.property;

    _ensurePaths();

    if (property.fillPaint.previewColor.a > 0 && _cachedFillPath != null) {
      final paint = _fillPaint.build(property.fillPaint, rect, style: .fill)
        ..strokeCap = StrokeCap.round;
      _drawPath(canvas, _cachedFillPath!, paint, combined: combined);
    }
    if (_brush case final brush? when !isHidden) {
      brush.paint(
        canvas,
        _cachedStrokePath,
        property.paint.previewColor.toColor(),
        property.strokeWidth,
      );
    } else if (property.paint.previewColor.a > 0 && _cachedStrokePath != null) {
      final paint = _strokePaint.build(property.paint, rect, style: .fill)
        ..strokeCap = StrokeCap.round;
      // A trace is left, or nobody would find it again.
      if (isHidden) paint.color = paint.color.withValues(alpha: .07);
      _drawPath(canvas, _cachedStrokePath!, paint, combined: combined);
    }
  }

  void _drawPath(
    Canvas canvas,
    Path path,
    Paint paint, {
    required bool combined,
  }) {
    if (isHighlighter && onDarkGround) {
      final deep = deepened(paint.color);
      // What is hidden stays a faint trace.
      paint.color = isHidden ? deep.withValues(alpha: paint.color.a) : deep;
    }
    if (isGlowing) {
      canvas.drawPath(
        path,
        Paint()
          ..color = paint.color.withValues(alpha: paint.color.a * .45)
          ..blendMode = combined ? BlendMode.srcOver : BlendMode.lighten
          ..maskFilter = MaskFilter.blur(
            BlurStyle.outer,
            max(.5, element.property.strokeWidth * .3),
          ),
      );
    }
    if (combined) {
      final blur = paint.maskFilter;
      if (blur == null) {
        paint.blendMode = BlendMode.src;
      } else {
        // Impeller draws the blurred mask as a rectangle, so src would also
        // replace pixels with zero coverage. Remove the destination by the
        // mask's coverage, then add the blurred source at its original opacity.
        canvas.drawPath(
          path,
          Paint()
            ..maskFilter = blur
            ..blendMode = BlendMode.dstOut,
        );
        paint.blendMode = BlendMode.plus;
      }
    } else if (isHighlighter) {
      paint.blendMode = highlighterBlend;
    }
    canvas.drawPath(path, paint);
  }

  /// The outline of the stroke, or of each dash and dot. Relative to the
  /// center of the points.
  List<List<Offset>> _getOutlines() {
    final property = element.property;
    final width = max(.1, property.strokeWidth);
    // A tap has no direction to work out a line from.
    if (_pointRect.longestSide == 0) return [_dot(Offset.zero, width)];
    if (property.strokeStyle == .solid) {
      final outline = _getOutlinePoints(element.points);
      // Nothing is left of tiny loops that end where they began, like the dot
      // of an i. They have to be seen all the same.
      if (_pointRect.longestSide < width * 2 && _extent(outline) < width * .5) {
        return [_dot(Offset.zero, width + _pointRect.longestSide / 2)];
      }
      return [outline];
    }
    final (dash, gap) = strokePattern(property.strokeStyle);
    // The round ends stick out on both sides, so they are taken off here.
    final dashes = splitIntoDashes(
      element.points,
      dash: (dash - 1) * width,
      gap: (gap + 1) * width,
    );
    return [
      for (final points in dashes)
        if (points.length == 1)
          _dot(points.single.toOffset() - _pointRect.center, width)
        else
          _getOutlinePoints(points, even: true),
    ];
  }

  static List<Offset> _dot(Offset center, double width) => [
    for (var i = 0; i <= 13; i++)
      center + Offset.fromDirection(i * pi / 6, width / 2),
  ];

  /// The larger side of the box around [points].
  static double _extent(List<Offset> points) {
    if (points.isEmpty) return 0;
    var bounds = Rect.fromPoints(points.first, points.first);
    for (final point in points) {
      bounds = bounds.expandToInclude(Rect.fromPoints(point, point));
    }
    return bounds.longestSide;
  }

  /// How much larger an outline of [width] is computed. The package takes the
  /// bends of a wide line for corners, from 128 on even a straight one, and
  /// puts a cap of 26 points with a notch on every one of them.
  double _outlineScale(double width) =>
      min(element.zoom ?? kMaxZoom, 32 / max(width, .01));

  List<Offset> _getOutlinePoints(List<PathPoint> source, {bool even = false}) {
    final property = element.property;
    final center = _pointRect.center;
    final nib = even ? 0.0 : (property.nib ?? 0).clamp(0.0, 1.0);
    if (nib > 0 && source.length > 1) {
      final currentZoom = _outlineScale(property.strokeWidth * 1.4);
      final points = fillGaps(source, property.strokeWidth * .4);
      final widths = nibWidths(
        points,
        strokeWidth: property.strokeWidth,
        nib: nib,
        thinning: property.thinning,
        pressure: !shouldSimulatePressure(),
      );
      // The widest line is 1.4 times as wide as the pen. With full thinning the
      // pressure is the radius as a share of the size.
      final outline = freehand.getStroke(
        [
          for (final (i, point) in points.indexed)
            PathPoint.fromPoint(
              ((point.toOffset() - center) * currentZoom).toPoint(),
              widths[i] / 2.8,
            ).toFreehandPoint(),
        ],
        options: freehand.StrokeOptions(
          size: property.strokeWidth * currentZoom * 1.4,
          thinning: 1,
          smoothing: property.smoothing.clamp(0, 1),
          streamline: property.streamline.clamp(.1, 1),
          simulatePressure: false,
          start: _end(even, currentZoom),
          end: _end(even, currentZoom),
        ),
      );
      return [for (final point in outline) point / currentZoom];
    }
    final currentZoom = _outlineScale(property.strokeWidth);
    var outlinePoints = freehand.getStroke(
      [
        for (final point in source)
          PathPoint.fromPoint(
            ((point.toOffset() - center) * currentZoom).toPoint(),
            point.pressure,
          ).toFreehandPoint(),
      ],
      options: freehand.StrokeOptions(
        size: property.strokeWidth * currentZoom,
        thinning: even ? 0 : property.thinning.clamp(0, 1),
        smoothing: property.smoothing.clamp(0, 1),
        streamline: property.streamline.clamp(.1, 1),
        simulatePressure: !even && shouldSimulatePressure(),
        start: _end(even, currentZoom),
        end: _end(even, currentZoom),
      ),
    );

    return [for (final point in outlinePoints) point / currentZoom];
  }

  freehand.StrokeEndOptions? _end(bool even, double scale) {
    final taper = element.property.taper ?? 0;
    if (even || taper <= 0) return null;
    var length = 0.0;
    for (var i = 1; i < element.points.length; i++) {
      length +=
          (element.points[i].toOffset() - element.points[i - 1].toOffset())
              .distance;
    }
    return freehand.StrokeEndOptions.start(
      taperEnabled: true,
      customTaper:
          taperReach(length, element.property.strokeWidth, taper) * scale,
    );
  }

  Iterable<(Offset, Offset)> _outlineCurves(List<Offset> points) sync* {
    for (var i = 1; i < points.length - 1; i++) {
      yield (points[i], Offset.lerp(points[i], points[i + 1], 0.5)!);
    }
  }

  @override
  void buildSvg(
    XmlDocument xml,
    NoteData document,
    DocumentPage page,
    Rect viewportRect,
  ) {
    final points = element.points;
    final property = element.property;
    if (points.isEmpty) return;
    final svg = xml.getElement('svg');
    if (svg == null) return;

    if (property.fillPaint.previewColor.a > 0) {
      final first = points.first;
      final path = StringBuffer('M ${first.x} ${first.y}');
      for (var i = 1; i < points.length; i++) {
        final point = points[i];
        path.write(' L ${point.x} ${point.y}');
      }
      svg.createElement(
        'path',
        attributes: {
          'd': path.toString(),
          ..._fillPaint._svgAttributes(
            svg,
            'fill',
            property.fillPaint,
            rect,
            document,
          ),
          'stroke': 'none',
          'stroke-linecap': 'round',
          'stroke-linejoin': 'round',
        },
      );
    }
    if (property.paint.previewColor.a > 0) {
      final center = _pointRect.center;
      final outlines = _getOutlines().where((e) => e.isNotEmpty).toList();
      if (outlines.isEmpty) return;
      final attributes = _strokePaint._svgAttributes(
        svg,
        'fill',
        // A file of lines has no paper to show through. Lighter comes closest.
        property.tip == null
            ? property.paint
            : property.paint.withAlpha(
                (property.paint.previewColor.a *
                        switch (property.tip!.kind) {
                          BrushKind.airbrush => .35,
                          BrushKind.watercolor => .5,
                          _ => .75,
                        })
                    .round(),
              ),
        rect,
        document,
      );
      final first = outlines.first.first + center;
      if (outlines.length == 1 && outlines.first.length == 1) {
        svg.createElement(
          'circle',
          attributes: {
            'cx': '${first.dx}',
            'cy': '${first.dy}',
            'r': '1',
            ...attributes,
          },
        );
        return;
      }

      final path = StringBuffer();
      for (final outline in outlines) {
        final start = outline.first + center;
        if (path.isNotEmpty) path.write(' ');
        path.write('M ${start.dx} ${start.dy}');
        for (final (control, end) in _outlineCurves(outline)) {
          final c = control + center;
          final p = end + center;
          path.write(' Q ${c.dx} ${c.dy} ${p.dx} ${p.dy}');
        }
        path.write(' Z');
      }

      svg.createElement(
        'path',
        attributes: {
          'd': path.toString(),
          ...attributes,
          'stroke': 'none',
          'stroke-linecap': 'round',
          'stroke-linejoin': 'round',
        },
      );
    }
  }

  List<PathPoint> movePoints(Offset position, double scaleX, double scaleY) {
    final origin = rect.topLeft;
    return [
      for (final point in element.points)
        point.copyWith(
          x: (point.x - origin.dx) * scaleX + position.dx,
          y: (point.y - origin.dy) * scaleY + position.dy,
        ),
    ];
  }

  @override
  PenRenderer _transform({
    required Offset position,
    required double rotation,
    required double shear,
    double scaleX = 1,
    double scaleY = 1,
    double strokeWidthFactor = 1,
  }) {
    final moved = PenRenderer(
      element.copyWith(
        rotation: rotation,
        shear: shear,
        points: movePoints(position, scaleX, scaleY),
        property: element.property.copyWith(
          strokeWidth: element.property.strokeWidth * strokeWidthFactor,
        ),
      ),
      layer,
    );
    if (scaleX == 1 && scaleY == 1) moved.adoptOutline(this);
    return moved;
  }

  @override
  PathHitCalculator createHitCalculator() {
    _cachedHitCalculator ??= PathHitCalculator(rect, element.points, 0);
    return _cachedHitCalculator!;
  }
}

/// Cuts a drawn line into pieces of the length [dash] with [gap] between
/// them, measured along the line. Pieces without a length are single points.
List<List<PathPoint>> splitIntoDashes(
  List<PathPoint> points, {
  required double dash,
  required double gap,
}) {
  if (points.isEmpty || dash + gap <= 0) return [points];
  final result = <List<PathPoint>>[
    [points.first],
  ];
  var drawing = true;
  var rest = dash;
  void next() {
    drawing = !drawing;
    rest = drawing ? dash : gap;
  }

  if (rest <= 0) next();
  for (var i = 1; i < points.length; i++) {
    final from = points[i - 1], to = points[i];
    final length = (to.toOffset() - from.toOffset()).distance;
    if (length == 0) continue;
    var done = 0.0;
    while (length - done > rest) {
      done += rest;
      final t = done / length;
      final cut = PathPoint(
        from.x + (to.x - from.x) * t,
        from.y + (to.y - from.y) * t,
        from.pressure,
      );
      if (drawing) {
        result.last.add(cut);
      } else {
        result.add([cut]);
      }
      next();
      if (drawing && rest <= 0) next();
    }
    rest -= length - done;
    if (drawing) result.last.add(to);
  }
  return result;
}

class PathHitCalculator extends HitCalculator {
  final Rect elementRect;
  final List<PathPoint> points;
  final double rotation;
  final double _cos;
  final double _sin;

  PathHitCalculator(this.elementRect, this.points, this.rotation)
    : _cos = rotation == 0 ? 1 : cos(rotation),
      _sin = rotation == 0 ? 0 : sin(rotation);

  Offset _rotatePoint(PathPoint point) {
    if (rotation == 0) return point.toOffset();
    final center = elementRect.center;
    final dx = point.x - center.dx;
    final dy = point.y - center.dy;
    return Offset(
      center.dx + dx * _cos - dy * _sin,
      center.dy + dx * _sin + dy * _cos,
    );
  }

  @override
  bool hitPolygon(
    List<ui.Offset> polygon, {
    HitElementMode hitElementMode = .touchAnywhere,
  }) {
    if (points.isEmpty || polygon.isEmpty || hitElementMode == .none) {
      return false;
    }
    final path = points.map(_rotatePoint).toList();
    if (hitElementMode == .full) {
      return path.every((point) => isPointInPolygon(polygon, point));
    }
    if (path.length == 1) return isPointInPolygon(polygon, path.first);
    // A pen path is open: test each segment without closing the last point
    // back to the first, and include crossings between sparse samples.
    for (var i = 1; i < path.length; i++) {
      if (isPolygonInPolygon(polygon, [path[i - 1], path[i]])) return true;
    }
    return false;
  }
}

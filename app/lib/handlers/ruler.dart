part of 'handler.dart';

const _rulerRotationSnapAngle = 90.0;
const _rulerRotationSnapThreshold = 5.0;

/// The long edge of a set square, in millimetres on the paper.
const _setSquareLength = 160.0;

Rect _getRulerRect(
  RulerTool ruler,
  Size size,
  Offset position, [
  CameraTransform transform = const .new(),
  double zoom = 1,
]) {
  if (ruler.shape == .setSquare) {
    final length = _setSquareLength * unitsPerMm * zoom * ruler.size / 100;
    return transform.localToGlobalRect(
      Rect.fromCenter(
        center: size.center(position),
        width: length,
        height: length / 2,
      ),
    );
  }
  return transform.localToGlobalRect(
    Rect.fromLTWH(
      position.dx - size.width / 2,
      size.height / 2 - ruler.size / 2 + position.dy,
      size.width * 2,
      ruler.size.toDouble(),
    ),
  );
}

/// The corners of a set square: the long edge below, the right angle above.
List<Offset> setSquareCorners(Rect rect) => [
  rect.bottomLeft,
  rect.topCenter,
  rect.bottomRight,
];

/// The set square with [distance] more on each of its sides.
Rect besideSetSquare(Rect rect, double distance) => Rect.fromLTRB(
  rect.left - distance * (1 + sqrt2),
  rect.top - distance * sqrt2,
  rect.right + distance * (1 + sqrt2),
  rect.bottom + distance,
);

/// The next point on the outline of a set square.
Offset snapToSetSquare(Offset point, Rect rect) {
  final corners = setSquareCorners(rect);
  var nearest = point;
  var distance = double.infinity;
  for (var i = 0; i < corners.length; i++) {
    final from = corners[i], to = corners[(i + 1) % corners.length];
    final edge = to - from;
    if (edge.distanceSquared == 0) continue;
    final arm = point - from;
    final t = ((arm.dx * edge.dx + arm.dy * edge.dy) / edge.distanceSquared)
        .clamp(0.0, 1.0);
    final candidate = from + edge * t;
    final current = (candidate - point).distance;
    if (current < distance) {
      distance = current;
      nearest = candidate;
    }
  }
  return nearest;
}

double snapRulerRotation(double rotation) {
  final normalized = (rotation % 360 + 360) % 360;
  // Common angles like 30, 45 and 60 degrees hold a little, too.
  final common = (normalized / 15).round() * 15.0;
  if (common % 90 != 0 && (normalized - common).abs() <= 1.5) return common;
  final nearestSnap =
      (normalized / _rulerRotationSnapAngle).round() * _rulerRotationSnapAngle;
  final distance = (normalized - nearestSnap).abs();
  if (distance <= _rulerRotationSnapThreshold ||
      360 - distance <= _rulerRotationSnapThreshold) {
    return nearestSnap % 360;
  }
  return normalized;
}

Color resolveRulerForegroundColor(RulerTool ruler, Color background) {
  final configured = ruler.foreground?.toColor();
  if (configured != null) return configured;
  final luminance = background.computeLuminance();
  final blackContrast = (luminance + 0.05) / 0.05;
  final whiteContrast = 1.05 / (luminance + 0.05);
  return blackContrast >= whiteContrast ? Colors.black : Colors.white;
}

class RulerHandler extends Handler<RulerTool>
    with PointerManipulationHandler
    implements PushableHandler {
  Offset _position = .zero;
  double _rotation = 0;
  bool _snapRotation = false;
  double _previousGestureRotation = 0;
  Offset _transformStartPosition = .zero;
  Offset _transformStartPointer = .zero;

  Offset get position => _position;
  double get rotation => _snapRotation
      ? snapRulerRotation(_rotation)
      : (_rotation % 360 + 360) % 360;

  RulerHandler(super.data);

  TransformCubit? _camera;

  /// How large one unit of the paper is on the screen right now.
  double get _zoom => _camera?.state.size ?? 1;

  void setPosition(Offset position) {
    _position = position;
  }

  void setRotation(double rotation) {
    _rotation = (rotation % 360 + 360) % 360;
    _snapRotation = false;
  }

  @override
  List<Widget> getRuntimeProperties(BuildContext context) => [
    ExactSlider(
      header: Text(AppLocalizations.of(context).angle),
      value: rotation,
      min: 0,
      max: 360,
      sliderStep: 1,
      defaultValue: 0,
      fractionDigits: 1,
      onChangeEnd: (value) async {
        setRotation(value);
        await context.read<DocumentBloc>().refresh(allowBake: false);
      },
    ),
  ];

  @override
  List<Renderer> createForegrounds(
    EditorController editorController,
    NoteData document,
    DocumentPage page,
    DocumentInfo info, [
    Area? currentArea,
  ]) {
    _camera = editorController.transformCubit;
    return [RulerRenderer(data, position: _position, rulerRotation: rotation)];
  }

  @override
  SelectState onSelected(BuildContext context, [bool wasAdded = true]) {
    return SelectState.toggle;
  }

  void transform(EventContext context, {Offset? position, double? rotation}) {
    if (position != null) {
      _position += position;
    }
    if (rotation != null) {
      _rotation += rotation;
      _snapRotation = true;
    }
    context.refresh();
  }

  @override
  void beginTransform(Offset pointer) {
    _previousGestureRotation = 0;
    _transformStartPosition = _position;
    _transformStartPointer = pointer;
  }

  @override
  void endTransform() {
    _previousGestureRotation = 0;
  }

  Offset _getDragPosition(Offset pointer) =>
      _transformStartPosition + pointer - _transformStartPointer;

  @override
  void transformWithScaleUpdate(
    EventContext context,
    ScaleUpdateDetails details,
  ) {
    final deltaRotation =
        (details.rotation - _previousGestureRotation) * 180 / pi;
    _previousGestureRotation = details.rotation;
    _position = _getDragPosition(details.localFocalPoint);
    transform(context, rotation: deltaRotation);
  }

  @override
  void transformWithPointerMove(EventContext context, PointerMoveEvent event) {
    if ((event.buttons & kSecondaryMouseButton) != 0) {
      final rulerCenter = getRect(context.viewportSize).center;
      final previousPosition = event.localPosition - event.delta;
      transform(
        context,
        rotation:
            (event.localPosition - rulerCenter).direction * 180 / pi -
            (previousPosition - rulerCenter).direction * 180 / pi,
      );
    } else {
      _position = _getDragPosition(event.localPosition);
      transform(context);
    }
  }

  Rect getRect(Size size, [CameraTransform transform = const .new()]) {
    return _getRulerRect(data, size, _position, transform, _zoom);
  }

  bool isPointerInside(
    Offset position,
    Size viewportSize, {
    double tolerance = 0,
  }) {
    final rect = getRect(viewportSize);
    // Check if the position is inside the ruler rect, consider rotation
    final rotatedPosition = position.rotate(rect.center, -rotation * pi / 180);
    if (data.shape == .setSquare) {
      // Half as high as wide, so both short edges fall by 45 degrees.
      return rotatedPosition.dy <= rect.bottom + tolerance &&
          rotatedPosition.dy - rect.top >=
              (rotatedPosition.dx - rect.center.dx).abs() - tolerance * sqrt2;
    }
    return rect.inflate(tolerance).contains(rotatedPosition);
  }

  @override
  Offset getPointerPosition(
    Offset position,
    Size viewportSize, [
    CameraTransform transform = const .new(),
  ]) {
    final rect = getRect(viewportSize);
    final pivot = rect.center;
    final angle = rotation * pi / 180;
    final point = position.rotate(pivot, -angle);
    final Offset edge;
    var alongside = true;
    if (data.shape == .setSquare) {
      final beside = besideSetSquare(rect, _beside);
      edge = snapToSetSquare(point, beside);
      alongside = setSquareCorners(beside)
          .every((corner) => (corner - edge).distanceSquared > 1);
    } else {
      edge = Offset(
        point.dx,
        point.dy <= pivot.dy ? rect.top - _beside : rect.bottom + _beside,
      );
    }
    // A pen that is led along an edge touches the paper just beside it. Once
    // it follows the edge, a shaky hand does not make it leave.
    final reach = _leads && alongside ? _leadReach : 10.0;
    final leads =
        isPointerInside(position, viewportSize, tolerance: 10) ||
        (_leads && (point - edge).distance <= reach);
    if (_goesOn != null) _leads = leads;
    return leads ? edge.rotate(pivot, angle) : position;
  }

  /// The tip runs next to the edge, so that the line is not hidden below it.
  static const _beside = 2.5;

  /// How far the pen may stray from the edge it follows.
  static const _leadReach = 40.0;
  bool _leads = false;
  bool? _goesOn;

  /// Tells whether the next position begins a stroke or goes on with one.
  /// Null if it belongs to none.
  void follow(bool? goesOn) {
    _goesOn = goesOn;
    if (goesOn != true) _leads = false;
  }

  static RulerHandler? getFirstRuler(
    ToolRuntimeState index,
    Offset position,
    Size viewportSize,
  ) {
    return index.toggleableHandlers.values
        .whereType<RulerHandler>()
        .firstWhereOrNull((e) => e.isPointerInside(position, viewportSize));
  }

  static PushableHandler? getInteractiveRuler(
    ToolRuntimeState index,
    Handler handler,
    Offset position,
    Size viewportSize, {
    bool finger = false,
  }) {
    // The handles of a guide are small and only there to be dragged.
    if (GuideHandler.touched(index, position) case final guide?) return guide;
    // While the pen writes, fingers move the ruler.
    if (!finger &&
        handler is! SelectHandler &&
        handler is! GeneralHandHandler) {
      return null;
    }
    return getFirstRuler(index, position, viewportSize);
  }
}

class RulerRenderer extends Renderer<RulerTool> {
  final Offset position;
  final double rulerRotation;

  RulerRenderer(super.element, {this.position = .zero, this.rulerRotation = 0});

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
    canvas.save();
    canvas.translate(transform.position.dx, transform.position.dy);
    canvas.scale(1 / transform.size, 1 / transform.size);
    canvas.rotate(-transform.rotation);
    var rect = _getRulerRect(
      element,
      size,
      position,
      const .new(),
      transform.size,
    );
    final center = rect.center;
    canvas.translate(center.dx, center.dy);
    canvas.rotate(rulerRotation * pi / 180);
    rect = rect.translate(-center.dx, -center.dy);
    // Clear acrylic: the paper stays readable below it.
    final onDark = isDarkGround(page.backgrounds);
    final accent = colorScheme?.primary ?? Colors.grey;
    final own = element.color?.toColor();
    final background = own ?? (onDark ? Colors.black : Colors.white);
    final foregroundColor = resolveRulerForegroundColor(element, background);
    final outline = Paint()
      ..color = accent.withValues(alpha: .85)
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint();
    if (own != null) {
      fill.color = own;
    } else {
      fill.shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color.alphaBlend(
            Colors.white.withValues(alpha: .10),
            accent.withValues(alpha: .26),
          ),
          accent.withValues(alpha: .13),
          accent.withValues(alpha: .20),
        ],
        stops: const [0, .55, 1],
      ).createShader(rect);
    }
    final marks = Paint()
      ..color = foregroundColor
      ..strokeWidth = 1;
    // One millimetre of the paper in pixels of the screen.
    final millimetre = unitsPerMm * transform.size;
    if (element.shape == .setSquare) {
      _paintSetSquare(canvas, rect, fill, outline, marks, millimetre);
    } else {
      _paintBody(canvas, Path()..addRect(rect), rect, fill, outline);
      _paintScale(
        canvas,
        zero: Offset(-size.width * .35, rect.top),
        from: rect.left,
        to: rect.right,
        limit: rect.height * .6,
        marks: marks,
        millimetre: millimetre,
      );
      _paintText(canvas, _angleLabel, Offset.zero, foregroundColor, 14);
    }
    canvas.restore();
  }

  /// The plate with its shadow on the paper and the light in its edge.
  void _paintBody(
    Canvas canvas,
    Path shape,
    Rect rect,
    Paint fill,
    Paint outline,
  ) {
    canvas
      ..save()
      // Only around it, or the shadow would darken what lies below.
      ..clipPath(
        Path.combine(
          PathOperation.difference,
          Path()..addRect(rect.inflate(40)),
          shape,
        ),
      )
      ..drawPath(
        shape.shift(const Offset(0, 5)),
        Paint()
          ..color = Colors.black.withValues(alpha: .35)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
      )
      ..restore()
      ..drawPath(shape, fill)
      ..save()
      ..clipPath(shape)
      ..drawPath(
        shape,
        Paint()
          ..color = Colors.white.withValues(alpha: .16)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5,
      )
      ..restore()
      ..drawPath(shape, outline);
  }

  /// Counted like in class: from the right, against the clock.
  String get _angleLabel {
    final angle = (360 - rulerRotation) % 180;
    return '${angle.toStringAsFixed(angle % 1 < .05 || angle % 1 > .95 ? 0 : 1).replaceAll('.', ',')}°';
  }

  void _paintText(
    Canvas canvas,
    String text,
    Offset center,
    Color color,
    double size, [
    double rotation = 0,
  ]) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(color: color, fontSize: size, height: 1),
      ),
      textDirection: .ltr,
    )..layout();
    canvas
      ..save()
      ..translate(center.dx, center.dy)
      ..rotate(rotation);
    painter.paint(canvas, Offset(-painter.width / 2, -painter.height / 2));
    canvas.restore();
    painter.dispose();
  }

  /// Millimetres and centimetres from [zero] to both sides. Marks that would
  /// touch each other are left out. [down] is the direction they point to.
  void _paintScale(
    Canvas canvas, {
    required Offset zero,
    required double from,
    required double to,
    required double limit,
    required Paint marks,
    required double millimetre,
    double down = 1,

    /// Where the protractor meets the scale, a number would be unreadable.
    double? without,
  }) {
    if (millimetre <= 0) return;
    const steps = [1, 5, 10, 50, 100, 500, 1000, 5000];
    final step = steps.firstWhere(
      (e) => e * millimetre >= 4,
      orElse: () => steps.last,
    );
    // Numbers need more room than marks.
    final labelled = const [
      10,
      20,
      50,
      100,
      200,
      500,
      1000,
      5000,
      10000,
    ].firstWhere((e) => e * millimetre >= 26, orElse: () => 10000);
    final first = ((from - zero.dx) / (step * millimetre)).ceil();
    final last = ((to - zero.dx) / (step * millimetre)).floor();
    for (var i = first; i <= last; i++) {
      final value = (i * step).abs();
      final x = zero.dx + i * step * millimetre;
      final length = min(
        limit,
        value % 10 == 0
            ? 16.0
            : value % 5 == 0
            ? 11.0
            : 7.0,
      );
      canvas.drawLine(
        Offset(x, zero.dy),
        Offset(x, zero.dy + down * length),
        marks,
      );
      if (value % labelled == 0 &&
          limit >= 30 &&
          (without == null || ((x - zero.dx).abs() - without).abs() > 9)) {
        _paintText(
          canvas,
          '${value ~/ 10}',
          Offset(x, zero.dy + down * 24),
          marks.color,
          11,
        );
      }
    }
  }

  void _paintSetSquare(
    Canvas canvas,
    Rect rect,
    Paint fill,
    Paint outline,
    Paint marks,
    double millimetre,
  ) {
    final path = Path()..addPolygon(setSquareCorners(rect), true);
    _paintBody(canvas, path, rect, fill, outline);
    final middle = rect.bottomCenter;
    final radius = rect.height * .62;
    _paintScale(
      canvas,
      zero: middle,
      from: rect.left + 20,
      to: rect.right - 20,
      limit: rect.height * .3,
      marks: marks,
      millimetre: millimetre,
      down: -1,
      without: radius,
    );
    // The protractor stands on the zero of the scale.
    final arc = Paint()
      ..color = marks.color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawArc(
      Rect.fromCircle(center: middle, radius: radius),
      pi,
      pi,
      false,
      arc,
    );
    final fine = radius * pi / 180 >= 3 ? 1 : 5;
    for (var degree = 0; degree <= 180; degree += fine) {
      final direction = Offset.fromDirection(-degree * pi / 180);
      final length = degree % 10 == 0
          ? 12.0
          : degree % 5 == 0
          ? 8.0
          : 5.0;
      canvas.drawLine(
        middle + direction * radius,
        middle + direction * (radius - min(length, radius / 5)),
        marks,
      );
      final labels = radius >= 150 ? 10 : 30;
      if (radius >= 60 &&
          degree % labels == 0 &&
          degree != 0 &&
          degree != 180) {
        _paintText(
          canvas,
          '$degree',
          middle + direction * (radius + 9),
          marks.color,
          10,
          pi / 2 - degree * pi / 180,
        );
      }
    }
    canvas.drawLine(
      middle,
      Offset(0, middle.dy - radius),
      Paint()
        ..color = marks.color.withValues(alpha: .4)
        ..strokeWidth = 1,
    );
    if (radius >= 60) {
      _paintText(
        canvas,
        _angleLabel,
        Offset(0, middle.dy - radius * .5),
        marks.color,
        14,
      );
    }
  }
}

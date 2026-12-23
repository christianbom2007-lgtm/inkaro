part of 'handler.dart';

/// What lies on the page and can be pushed around while drawing.
abstract interface class PushableHandler {
  void beginTransform(Offset pointer);
  void endTransform();
  void transformWithScaleUpdate(
    EventContext context,
    ScaleUpdateDetails details,
  );
  void transformWithPointerMove(EventContext context, PointerMoveEvent event);
}

/// Repeats strokes or leads the pen to vanishing points and along an ellipse.
class GuideHandler extends Handler<GuideTool>
    with PointerManipulationHandler
    implements PushableHandler {
  GuideHandler(super.data);

  List<Offset> _handles = const [];
  GuideKind? _handlesFor;
  int? _dragged;
  TransformCubit? _camera;

  /// Where the handles are on the page.
  List<Offset> get handles => _handles;
  set handles(List<Offset> value) {
    _handles = value;
    _handlesFor = data.kind;
  }

  @override
  List<Renderer> createForegrounds(
    EditorController editorController,
    NoteData document,
    DocumentPage page,
    DocumentInfo info, [
    Area? currentArea,
  ]) {
    _camera = editorController.transformCubit;
    final viewport = editorController.rendererCubit.state.cameraViewport;
    final view = editorController.transformCubit.state.localToGlobalRect(
      Offset.zero & (viewport.viewportSize ?? viewport.toRealSize()),
    );
    // Switched on somewhere else, it comes along.
    final isLost =
        _wasOff && _handles.isNotEmpty && !_handles.any(view.contains);
    _wasOff = false;
    if (_handlesFor != data.kind || isLost) {
      // On a sheet, its middle is meant and not that of the screen.
      final sheet = page.areas
          .map((e) => e.rect)
          .firstWhereOrNull((e) => e.contains(view.center));
      handles = guideHandles(
        data.kind,
        sheet != null && isSymmetry(data.kind) && view.contains(sheet.center)
            ? sheet
            : sheet != null && data.kind == .mirror
            ? Rect.fromCenter(
                center: Offset(sheet.center.dx, view.center.dy),
                width: view.width,
                height: view.height,
              )
            : view,
      );
    }
    return [GuideRenderer(data, _handles, _dragged)];
  }

  bool _wasOff = false;

  @override
  SelectState onSelected(BuildContext context, [bool wasAdded = true]) {
    _wasOff = true;
    return SelectState.toggle;
  }

  List<Mapping> get copies => _handles.isEmpty
      ? const []
      : guideCopies(data.kind, _handles.first, data.parts);

  static GuideHandler? of(ToolRuntimeState state) =>
      state.toggleableHandlers.values.whereType<GuideHandler>().firstOrNull;

  static GuideHandler? touched(ToolRuntimeState state, Offset position) {
    for (final guide
        in state.toggleableHandlers.values.whereType<GuideHandler>()) {
      if (guide._handleAt(position) != null) return guide;
    }
    return null;
  }

  int? _handleAt(Offset position) {
    final camera = _camera?.state;
    if (camera == null) return null;
    int? best;
    var distance = 24.0;
    for (final (i, handle) in _handles.indexed) {
      final away = (camera.globalToLocal(handle) - position).distance;
      if (away < distance) (best, distance) = (i, away);
    }
    return best;
  }

  @override
  void beginTransform(Offset pointer) => _dragged = _handleAt(pointer);

  @override
  void endTransform() => _dragged = null;

  void _drag(EventContext context, Offset position) {
    final index = _dragged;
    if (index == null || index >= _handles.length) return;
    final place = context.getCameraTransform().localToGlobal(position);
    final way = place - _handles[index];
    _handles = [
      for (final (i, handle) in _handles.indexed)
        // An ellipse is carried by its middle.
        i == index || data.kind == .ellipse && index == 0
            ? handle + way
            : handle,
    ];
    context.refreshForegrounds();
  }

  @override
  void transformWithScaleUpdate(
    EventContext context,
    ScaleUpdateDetails details,
  ) => _drag(context, details.localFocalPoint);

  @override
  void transformWithPointerMove(EventContext context, PointerMoveEvent event) =>
      _drag(context, event.localPosition);

  Offset? _from, _along;
  bool _onEllipse = false;
  bool? _goesOn;

  /// Tells whether the next position begins a stroke or goes on with one.
  void follow(bool? goesOn) {
    _goesOn = goesOn;
    if (goesOn != true) {
      _from = _along = null;
      _onEllipse = false;
    }
  }

  /// Whether the pen is led, so that nothing else may straighten its line.
  bool get leads =>
      data.snap && !isSymmetry(data.kind) && (_from != null || _onEllipse);

  @override
  Offset getPointerPosition(
    Offset position,
    Size viewportSize, [
    CameraTransform transform = const .new(),
  ]) {
    if (!data.snap || isSymmetry(data.kind) || _goesOn == null) return position;
    final point = transform.localToGlobal(position);
    if (data.kind == .ellipse) {
      if (_handles.length < 3) return position;
      final edge = nearestOnEllipse(_handles, point);
      final reach = _onEllipse ? 60 : 18;
      // Whoever began beside it draws freely.
      if (_goesOn == true && !_onEllipse) return position;
      _onEllipse = (edge - point).distance * transform.size <= reach;
      return _onEllipse ? transform.globalToLocal(edge) : position;
    }
    final from = _from ??= point;
    if (_along == null) {
      final way = point - from;
      // The first pixels do not tell yet where the line shall go.
      if (way.distance * transform.size < 10) {
        return transform.globalToLocal(from);
      }
      _along = nearestDirection(
        guideDirections(data.kind, _handles, from),
        way,
      );
    }
    return transform.globalToLocal(alongLine(from, _along!, point));
  }
}

class GuideRenderer extends Renderer<GuideTool> {
  final List<Offset> handles;
  final int? dragged;
  GuideRenderer(super.element, this.handles, this.dragged);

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
    final color = colorScheme?.primary ?? Colors.blue;
    final unit = 1 / transform.size;
    final view = transform.localToGlobalRect(Offset.zero & size);
    final line = Paint()
      ..color = color.withValues(alpha: .7)
      ..strokeWidth = 1.2 * unit;
    final faint = Paint()
      ..color = color.withValues(alpha: .28)
      ..strokeWidth = unit;
    // Far enough to cross the screen from every place.
    double reach(Offset from) =>
        (view.center - from).distance + view.longestSide * 1.5;
    void ray(Offset from, double angle, Paint paint, {bool both = true}) {
      final way = Offset.fromDirection(angle, reach(from));
      canvas.drawLine(both ? from - way : from, from + way, paint);
    }

    canvas
      ..save()
      ..clipRect(view);
    switch (element.kind) {
      case .mirror when handles.isNotEmpty:
        ray(handles[0], pi / 2, line);
      case .flip when handles.isNotEmpty:
        ray(handles[0], 0, line);
      case .quarters when handles.isNotEmpty:
        ray(handles[0], 0, line);
        ray(handles[0], pi / 2, line);
      case .mandala when handles.isNotEmpty:
        // Between two lines lies one stroke and beside it its reflection.
        for (var i = 0; i < element.parts * 2; i++) {
          ray(
            handles[0],
            pi / 2 + i * pi / element.parts,
            i.isEven ? line : faint,
            both: false,
          );
        }
      case .onePoint || .twoPoints || .threePoints:
        for (final handle in handles) {
          for (var i = 0; i < 24; i++) {
            ray(handle, i * pi / 12, faint, both: false);
          }
        }
        if (element.kind == .twoPoints && handles.length > 1) {
          ray(handles[0], (handles[1] - handles[0]).direction, line);
        } else if (element.kind == .onePoint && handles.isNotEmpty) {
          ray(handles[0], 0, line);
        }
      case .isometric:
        const gap = 40.0;
        final radius = view.size.bottomRight(Offset.zero).distance / 2;
        if (radius / gap < 200) {
          for (final angle in const [pi / 2, pi / 6, -pi / 6]) {
            final along = Offset.fromDirection(angle);
            final across = Offset(-along.dy, along.dx);
            final middle =
                view.center.dx * across.dx + view.center.dy * across.dy;
            // Three families of lines that meet in the same points.
            for (
              var i = ((middle - radius) / gap).ceil();
              i * gap <= middle + radius;
              i++
            ) {
              final at = view.center + across * (i * gap - middle);
              canvas.drawLine(at - along * radius, at + along * radius, faint);
            }
          }
        }
      case .ellipse when handles.length > 2:
        final (a, b, turn) = ellipseOf(handles);
        canvas
          ..save()
          ..translate(handles[0].dx, handles[0].dy)
          ..rotate(turn)
          ..drawOval(
            Rect.fromCenter(center: Offset.zero, width: a * 2, height: b * 2),
            line..style = PaintingStyle.stroke,
          )
          ..drawLine(Offset(-a, 0), Offset(a, 0), faint)
          ..drawLine(Offset(0, -b), Offset(0, b), faint)
          ..restore();
      default:
    }
    canvas.restore();
    for (final (i, handle) in handles.indexed) {
      final radius = (i == dragged ? 12 : 9) * unit;
      canvas
        ..drawCircle(
          handle,
          radius,
          Paint()..color = colorScheme?.surface ?? Colors.white,
        )
        ..drawCircle(
          handle,
          radius,
          Paint()
            ..color = color
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2 * unit,
        )
        ..drawCircle(handle, 3 * unit, Paint()..color = color);
    }
  }
}

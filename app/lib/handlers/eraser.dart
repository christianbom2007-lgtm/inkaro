part of 'handler.dart';

/// Returns the surviving stroke fragments, or null when nothing was erased.
/// With [from] the eraser was moved in a straight line from there to [center],
/// and everything on the way is gone. Only intersections add points; untouched segments retain their input
/// points and pressure instead of being densely resampled on every pointer move.
@visibleForTesting
List<List<PathPoint>>? cutPenPointsForEraser(
  List<PathPoint> points,
  Offset center,
  double radius, {
  Offset? from,
}) {
  if (points.isEmpty ||
      radius <= 0 ||
      !radius.isFinite ||
      !center.dx.isFinite ||
      !center.dy.isFinite) {
    return null;
  }
  if (from != null && (!from.isFinite || from == center)) from = null;
  final radiusSquared = radius * radius;
  bool outside(PathPoint point) =>
      _distanceSquared(point.toOffset(), from ?? center, center) >=
      radiusSquared;

  PathPoint interpolate(PathPoint start, PathPoint end, double t) {
    if (t <= 0) return start;
    if (t >= 1) return end;
    return PathPoint(
      start.x + (end.x - start.x) * t,
      start.y + (end.y - start.y) * t,
      start.pressure + (end.pressure - start.pressure) * t,
      start.tilt,
    );
  }

  final paths = <List<PathPoint>>[];
  var path = <PathPoint>[];
  var changed = !outside(points.first);
  if (!changed) path.add(points.first);
  for (var i = 1; i < points.length; i++) {
    final start = points[i - 1];
    final end = points[i];
    final dx = end.x - start.x;
    final dy = end.y - start.y;
    final length = sqrt(dx * dx + dy * dy);
    if (length == 0) {
      if (outside(end)) path.add(end);
      continue;
    }

    final (enter, exit) = _covered(
      start.toOffset(),
      Offset(dx / length, dy / length),
      length,
      from,
      center,
      radius,
    );
    if (enter >= exit) {
      path.add(end);
      continue;
    }

    changed = true;
    if (enter > 0) path.add(interpolate(start, end, enter));
    if (path.isNotEmpty) paths.add(path);
    path = <PathPoint>[];
    if (exit < 1) path.add(interpolate(start, end, exit));
    if (outside(end)) path.add(end);
  }
  if (!changed) return null;
  if (path.isNotEmpty) paths.add(path);
  return paths;
}

double _distanceSquared(Offset point, Offset a, Offset b) {
  final line = b - a;
  final length = line.distanceSquared;
  if (length == 0) return (point - a).distanceSquared;
  final t =
      ((point.dx - a.dx) * line.dx + (point.dy - a.dy) * line.dy) / length;
  return (point - a - line * t.clamp(0.0, 1.0)).distanceSquared;
}

/// The part of a line that lies under the eraser, as a share of its [length].
/// The way of the eraser is convex, so there is never more than one part.
(double, double) _covered(
  Offset start,
  Offset direction,
  double length,
  Offset? from,
  Offset to,
  double radius,
) {
  var enter = double.infinity, exit = double.negativeInfinity;
  void add(double a, double b) {
    if (a >= b) return;
    enter = min(enter, a);
    exit = max(exit, b);
  }

  // Project onto the segment's unit direction to avoid subtracting the two
  // large, nearly equal terms of the quadratic discriminant on long strokes.
  void circle(Offset center) {
    final c = center - start;
    final along = c.dx * direction.dx + c.dy * direction.dy;
    final perpendicular = c.dx * direction.dy - c.dy * direction.dx;
    final chord = radius * radius - perpendicular * perpendicular;
    if (chord > 0) add(along - sqrt(chord), along + sqrt(chord));
  }

  circle(to);
  if (from != null) {
    circle(from);
    final way = to - from;
    final wayLength = way.distance;
    final axis = way / wayLength;
    final offset = start - from;
    // Between the two circles: along the way and across it.
    var low = double.negativeInfinity, high = double.infinity;
    for (final (position, speed, from, to) in [
      (
        offset.dx * axis.dx + offset.dy * axis.dy,
        direction.dx * axis.dx + direction.dy * axis.dy,
        0.0,
        wayLength,
      ),
      (
        offset.dx * axis.dy - offset.dy * axis.dx,
        direction.dx * axis.dy - direction.dy * axis.dx,
        -radius,
        radius,
      ),
    ]) {
      if (speed.abs() < 1e-12) {
        if (position <= from || position >= to) high = double.negativeInfinity;
        continue;
      }
      final a = (from - position) / speed, b = (to - position) / speed;
      low = max(low, min(a, b));
      high = min(high, max(a, b));
    }
    add(low, high);
  }
  return (max(0.0, enter / length), min(1.0, exit / length));
}

/// A place the eraser has passed. Every one of them counts, however fast they
/// come, because the ink between two of them has to go as well.
typedef _Rub = ({Offset at, bool starts, bool ends, EventContext context});

class EraserHandler extends Handler<EraserTool> {
  @override
  PreferredSizeWidget? getToolbar(DocumentBloc bloc) => EraserToolbarView(
    tool: data,
    onChanged: (value) => changeTool(bloc, value),
  );

  final Queue<_Rub> _rubs = Queue();
  Future<void> _running = Future.value();
  bool _working = false;
  Offset? _last;
  final Set<String> _submittedErase = {};
  bool _disposed = false;
  Offset? _currentPos;

  /// What the strokes touched in this gesture have become.
  final Map<String, List<PadElement>> _pendingChanges = {};
  final Set<String> _erased = {};

  /// Handed over, but the page still has the strokes from before.
  final Map<String, List<PadElement>> _submitted = {};
  DocumentBloc? _bloc;

  EraserHandler(super.data);

  @override
  Future<void> onPointerDown(
    PointerDownEvent event,
    EventContext context,
  ) async {
    super.onPointerDown(event, context);
    if (_disposed) return;
    if (event.kind == .touch &&
        context.getEditorController().inputCubit.moveEnabled) {
      return;
    }
    _currentPos = event.localPosition;
    context.refreshForegrounds();
    await _rub(event.localPosition, context, starts: true);
  }

  @override
  List<Renderer> createForegrounds(
    EditorController editorController,
    NoteData document,
    DocumentPage page,
    DocumentInfo info, [
    Area? currentArea,
  ]) => [
    if (_currentPos != null)
      EraserCursor(
        ToolCursorData(
          EraserInfo.fromEraser(
            data,
            onlyMarkers: editorController.settingsCubit.state.erasesOnlyMarkers,
          ),
          _currentPos!,
        ),
      ),
    if (data.mode == .stroke)
      for (final elements in [..._submitted.values, ..._pendingChanges.values])
        for (final element in elements) Renderer.fromInstance(element),
  ];

  @override
  Map<String, RendererState> get rendererStates => {
    for (final id in switch (data.mode) {
      .stroke => _submitted.keys.followedBy(_pendingChanges.keys),
      .path => _erased,
    })
      id: RendererState.hidden,
  };

  @override
  Future<void> onPointerMove(
    PointerMoveEvent event,
    EventContext context,
  ) async {
    if (_disposed) return;
    _currentPos = event.localPosition;
    context.refreshForegrounds();
    await _rub(event.localPosition, context);
  }

  @override
  void onPointerHover(PointerHoverEvent event, EventContext context) {
    if (_disposed) return;
    // A pen points at the place by itself. Only the mouse has no cursor here.
    if (event.kind != .mouse) {
      return onPointerExit(const PointerExitEvent(), context);
    }
    _currentPos = event.localPosition;
    context.refreshForegrounds();
  }

  @override
  void onPointerExit(PointerExitEvent event, EventContext context) {
    if (_disposed || _currentPos == null) return;
    _currentPos = null;
    context.refreshForegrounds();
  }

  @override
  void resetInput(DocumentBloc bloc) {
    _rubs.clear();
    _last = null;
    _currentPos = null;
    _submittedErase.clear();
    _bloc = null;
    _pendingChanges.clear();
    _submitted.clear();
    _erased.clear();
  }

  Future<void> _rub(
    Offset position,
    EventContext context, {
    bool starts = false,
    bool ends = false,
  }) {
    if (_disposed) return Future.value();
    final transform = context.getEditorController().transformCubit.state;
    return _add((
      at: transform.localToGlobal(position),
      starts: starts,
      ends: ends,
      context: context,
    ));
  }

  Future<void> _add(_Rub rub) {
    _rubs.add(rub);
    // The work may be done before its future is there.
    if (!_working) _running = _work();
    return _running;
  }

  Future<void> _work() async {
    _working = true;
    try {
      while (_rubs.isNotEmpty) {
        // Until the page has the pieces of the last gesture, they can neither be
        // found nor cut.
        if (_submitted.isNotEmpty) await _settled(_rubs.first.context);
        if (_disposed || _rubs.isEmpty) return;
        final rub = _rubs.removeFirst();
        if (rub.starts) {
          // A gesture that never ended must not lose what it has erased.
          if (_last != null) {
            _submit(rub.context);
            _rubs.addFirst(rub);
            continue;
          }
        }
        final from = _last ?? rub.at;
        final near = (rub.at - from).distance < data.strokeWidth * .15;
        if (_last == null || rub.ends || !near) {
          _last = rub.at;
          _eraseAlong(from, rub.at, rub.context);
        }
        if (rub.ends) _submit(rub.context);
      }
    } finally {
      _working = false;
    }
  }

  Future<void> _settled(EventContext context) async {
    final renderers = context.getEditorController().rendererCubit;
    bool ready() {
      _forgetSubmitted(renderers);
      return _disposed || _submitted.isEmpty;
    }

    if (ready()) return;
    try {
      await renderers.stream
          .firstWhere((_) => ready())
          .timeout(const Duration(seconds: 1));
    } catch (_) {
      _submitted.clear();
    }
  }

  void _forgetSubmitted(RendererCubit renderers) {
    if (_submitted.isEmpty) return;
    final there = {for (final e in renderers.renderers) e.element.id};
    _submitted.removeWhere((id, _) => !there.contains(id));
  }

  void _eraseAlong(Offset from, Offset to, EventContext context) {
    final elements = _elementsAlong(from, to, context);
    if (elements.isEmpty) return;
    switch (data.mode) {
      case .stroke:
        _changeStrokeElements(elements, from, to, context);
      case .path:
        final fresh = elements.where((e) => _erased.add(e.id!)).toList();
        if (fresh.isEmpty) return;
        _crumble(fresh.first, to, context);
        unawaited(context.refresh());
    }
  }

  List<PadElement> _elementsAlong(
    Offset from,
    Offset to,
    EventContext context,
  ) {
    final state = context.getState();
    final radius = data.strokeWidth;
    if (state == null || radius <= 0) return const [];
    final controller = context.getEditorController();
    final locks = controller.viewCubit.state.locks;
    final onlyMarkers = controller.settingsCubit.state.erasesOnlyMarkers;
    // Thick strokes reach further than the line they were drawn along.
    final bounds = Rect.fromPoints(from, to).inflate(radius);
    List<Offset>? way;
    bool hit(Renderer<PadElement> renderer) {
      final element = renderer.element;
      if (element is PenElement && data.hitElementMode == .touchAnywhere) {
        if (cutPenPointsForEraser(
              element.points,
              to,
              radius + _halfWidth(element),
              from: from,
            ) !=
            null) {
          return true;
        }
        if (element.property.fillPaint.previewColor.a == 0) return false;
      }
      return renderer.getHitCalculator().hitPolygon(
        way ??= _wayOfEraser(from, to, radius),
        hitElementMode: data.hitElementMode,
      );
    }

    return [
      for (final renderer in controller.rendererCubit.visibleRenderers(bounds))
        if (renderer.element.id != null &&
            (onlyMarkers
                ? PenRenderer.isMarker(renderer)
                : data.eraseElements || renderer.element.isStroke()) &&
            !state.untouchableLayers.contains(renderer.layer) &&
            (!locks.lockLayer || renderer.layer == state.currentLayer) &&
            (!locks.lockCollection ||
                renderer.element.collection == state.currentCollection) &&
            (_pendingChanges.containsKey(renderer.element.id) || hit(renderer)))
          renderer.element,
    ];
  }

  static double _halfWidth(PenElement element) =>
      max(0, element.property.strokeWidth) / 2;

  static List<Offset> _wayOfEraser(Offset from, Offset to, double radius) {
    final way = to - from;
    final along = way == Offset.zero
        ? Offset(radius, 0)
        : way / way.distance * radius;
    final across = Offset(-along.dy, along.dx);
    return [
      from - along - across,
      to + along - across,
      to + along + across,
      from - along + across,
    ];
  }

  void _changeStrokeElements(
    Iterable<PadElement> elements,
    Offset from,
    Offset to,
    EventContext context,
  ) {
    PadElement? changed;
    for (final element in elements) {
      final id = element.id!;
      final pieces = _pendingChanges[id];
      if (element is! PenElement) {
        if (pieces != null) continue;
        _pendingChanges[id] = [];
        changed ??= element;
        continue;
      }
      var cut = false;
      final left = <PadElement>[];
      for (final piece in pieces ?? [element]) {
        final result = piece is PenElement
            ? _cutPenElement(piece, from, to)
            : null;
        if (result != null) cut = true;
        left.addAll(result ?? [piece]);
      }
      if (!cut) continue;
      _pendingChanges[id] = left;
      changed ??= element;
    }
    if (changed == null) return;
    _crumble(changed, to, context);
    context.refreshForegrounds();
  }

  /// Only where something was rubbed off, there are crumbs.
  void _crumble(PadElement element, Offset at, EventContext context) =>
      context.getEditorController().transformCubit.strip?.effects?.rub(
        at,
        data.strokeWidth,
        element is PenElement
            ? element.property.paint.previewColor.toColor()
            : const Color(0xFF808080),
      );

  List<PadElement>? _cutPenElement(PenElement element, Offset from, Offset to) {
    // The ends of a stroke are round. Without the additional distance they
    // would close the gap again.
    final half = _halfWidth(element);
    final paths = cutPenPointsForEraser(
      element.points,
      to,
      data.strokeWidth + half,
      from: from,
    );
    return paths
        // What is left of a stroke is not a dot.
        ?.where((points) => _isLongerThan(points, half))
        .map((points) => element.copyWith(points: points, id: createUniqueId()))
        .toList();
  }

  static bool _isLongerThan(List<PathPoint> points, double length) {
    var sum = 0.0;
    for (var i = 1; i < points.length; i++) {
      sum += (points[i].toOffset() - points[i - 1].toOffset()).distance;
      if (sum > length) return true;
    }
    return false;
  }

  @override
  Future<void> onPointerUp(PointerUpEvent event, EventContext context) =>
      _end(event.localPosition, event.kind, context);

  /// Taken away by the system, for example because of the palm. What is erased
  /// on the screen stays erased.
  @override
  void onPointerCancel(PointerCancelEvent event, EventContext context) =>
      unawaited(_end(null, event.kind, context));

  Future<void> _end(
    Offset? position,
    PointerDeviceKind kind,
    EventContext context,
  ) async {
    if (_disposed) return;
    context.getEditorController().transformCubit.strip?.effects?.blow();
    if (kind != .mouse && _currentPos != null) {
      _currentPos = null;
      context.refreshForegrounds();
    }
    // A finger that only moved the page has erased nothing.
    final last = _rubs.lastOrNull?.at ?? _last;
    if (last == null) return;
    await (position == null
        ? _add((at: last, starts: false, ends: true, context: context))
        : _rub(position, context, ends: true));
  }

  void _submit(EventContext context) {
    _last = null;
    final bloc = context.getDocumentBloc();
    final pageName = context.getState()?.pageName;
    switch (data.mode) {
      case .stroke:
        if (_pendingChanges.isEmpty) return;
        final changes = Map.of(_pendingChanges);
        _pendingChanges.clear();
        _submitted.addAll(changes);
        bloc.add(ElementsChanged(changes, pageName: pageName));
      case .path:
        final erased = _erased.difference(_submittedErase);
        if (erased.isEmpty) return;
        _bloc = bloc;
        _submittedErase.addAll(erased);
        bloc.add(ElementsRemoved(erased.toList(), pageName: pageName));
    }
  }

  @override
  Future<void> onViewportUpdated(
    CameraViewport currentViewport,
    CameraViewport newViewport,
  ) async {
    if (_submitted.isEmpty && _submittedErase.isEmpty) return;
    final there = {
      for (final e in newViewport.bakedElements) e.element.id,
      for (final e in newViewport.unbakedElements) e.element.id,
    };
    _submitted.removeWhere((id, _) => !there.contains(id));
    if (_submittedErase.isEmpty || _submittedErase.any(there.contains)) return;
    // A new gesture may have begun in the meantime. Its strokes stay hidden.
    _erased.removeAll(_submittedErase);
    _submittedErase.clear();
    final bloc = _bloc;
    await bloc?.refresh(allowBake: true);
    if (!_disposed) await bloc?.delayedBake();
  }

  @override
  void dispose(DocumentBloc bloc) {
    resetInput(bloc);
    _disposed = true;
  }

  @override
  MouseCursor get cursor => SystemMouseCursors.none;
}

part of 'handler.dart';

/// Only others in the same session need this stroke. Here the trail is drawn
/// by the effects, which move with every frame.
class _SharedLaser extends PenRenderer {
  _SharedLaser(super.element);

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
  ]) {}
}

/// Points at something. The trail burns away and leaves nothing on the page.
class LaserHandler extends Handler<LaserTool> with ColoredHandler {
  final _pointers = <int>{};
  final _shared = <int, PenElement>{};
  PageEffects? _effects;
  Timer? _sharedEnd;

  LaserHandler(super.data);

  PageEffects? _use(EventContext context) => _effects =
      context.getEditorController().transformCubit.strip?.effects ?? _effects;

  bool _isShared(EventContext context) =>
      context.getEditorController().networkingService.isActive;

  Offset _place(PointerEvent event, EventContext context) {
    final transform = context.getCameraTransform();
    return transform.localToGlobal(
      PointerManipulationHandler.calculatePointerPosition(
        context.getToolState(),
        event.localPosition,
        context.viewportSize,
        transform,
      ),
    );
  }

  @override
  List<Renderer> createForegrounds(
    EditorController editorController,
    NoteData document,
    DocumentPage page,
    DocumentInfo info, [
    Area? currentArea,
  ]) => [
    for (final element in _shared.values)
      if (element.points.length > 1) _SharedLaser(element),
  ];

  void _point(PointerEvent event, EventContext context, {bool start = false}) {
    final place = _place(event, context);
    _use(context)?.shine(
      event.pointer,
      place,
      color: data.color.toColor(),
      width: data.strokeWidth,
      hold: data.duration,
      fade: data.hideDuration,
      together: data.animation == .fade,
      start: start,
    );
    if (!_isShared(context)) return;
    _sharedEnd?.cancel();
    final element =
        _shared[event.pointer] ??
        PenElement(
          id: createUniqueId(),
          property: PenProperty(
            strokeWidth: data.strokeWidth / context.getCameraTransform().size,
            thinning: 0,
            paint: ElementPaint.solid(color: data.color),
          ),
        );
    _shared[event.pointer] = element.copyWith(
      points: [...element.points, PathPoint.fromPoint(place.toPoint())],
    );
    context.refreshForegrounds();
  }

  void _lift(int pointer, EventContext context) {
    if (!_pointers.remove(pointer)) return;
    _use(context)?.dim(pointer);
    if (_shared.isEmpty) return;
    final bloc = context.getDocumentBloc();
    _sharedEnd?.cancel();
    _sharedEnd = Timer(
      Duration(
        milliseconds: ((data.duration + data.hideDuration) * 1000).round(),
      ),
      () {
        _shared.clear();
        if (!bloc.isClosed) bloc.refreshForegrounds();
      },
    );
  }

  @override
  void onPointerDown(PointerDownEvent event, EventContext context) {
    changeStartedDrawing(context);
    final input = context.getEditorController().inputCubit;
    if (input.moveEnabled && event.kind == .touch) {
      for (final pointer in _pointers.toList()) {
        _lift(pointer, context);
      }
      return;
    }
    if (input.effectivePenOnlyInput &&
        event.kind != .stylus &&
        event.kind != .invertedStylus) {
      return;
    }
    _pointers.add(event.pointer);
    _point(event, context, start: true);
  }

  @override
  void onPointerMove(PointerMoveEvent event, EventContext context) {
    if (_pointers.contains(event.pointer)) _point(event, context);
  }

  @override
  void onPointerUp(PointerUpEvent event, EventContext context) =>
      _lift(event.pointer, context);

  @override
  void onPointerCancel(PointerCancelEvent event, EventContext context) =>
      _lift(event.pointer, context);

  /// The dot is there before anything is pressed, as with a real one.
  @override
  void onPointerHover(PointerHoverEvent event, EventContext context) =>
      _use(context)
          ?.aim(_place(event, context), data.color.toColor(), data.strokeWidth);

  @override
  void onPointerExit(PointerExitEvent event, EventContext context) =>
      _use(context)?.aim(null, data.color.toColor(), data.strokeWidth);

  @override
  void resetInput(DocumentBloc bloc) {
    for (final pointer in _pointers) {
      _effects?.dim(pointer);
    }
    _pointers.clear();
    _shared.clear();
    _sharedEnd?.cancel();
  }

  @override
  void dispose(DocumentBloc bloc) {
    resetInput(bloc);
    _effects?.aim(null, data.color.toColor(), data.strokeWidth);
  }

  @override
  SRGBColor getColor() => data.color;

  @override
  LaserTool setColor(SRGBColor color) => data.copyWith(color: color);

  @override
  double getStrokeWidth() => data.strokeWidth;

  @override
  LaserTool setStrokeWidth(double width) => data.copyWith(strokeWidth: width);

  @override
  MouseCursor get cursor => SystemMouseCursors.none;
}

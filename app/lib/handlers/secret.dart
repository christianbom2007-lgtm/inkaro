part of 'handler.dart';

/// Writes with ink that vanishes, and rubs over it to read it again.
class SecretHandler extends Handler<SecretTool> with ColoredHandler {
  PenElement? _element;
  int? _pointer;
  bool _asking = false;

  SecretHandler(super.data);

  @override
  List<Widget> getToolbarActions(DocumentBloc bloc) => [
    SegmentedButton<bool>(
      showSelectedIcon: false,
      segments: const [
        ButtonSegment(
          value: false,
          icon: PhosphorIcon(PhosphorIconsLight.penNib),
          label: Text('Schreiben'),
        ),
        ButtonSegment(
          value: true,
          icon: PhosphorIcon(PhosphorIconsLight.handSwipeRight),
          label: Text('Reiben'),
        ),
      ],
      selected: {data.rub},
      onSelectionChanged: (value) =>
          changeTool(bloc, data.copyWith(rub: value.single)),
    ),
  ];

  @override
  List<Renderer> createForegrounds(
    EditorController editorController,
    NoteData document,
    DocumentPage page,
    DocumentInfo info, [
    Area? currentArea,
  ]) => [
    // While it is written it is as visible as any other ink.
    if (_element case final element? when element.points.length > 1)
      PenRenderer(element.copyWith(extra: const {})),
  ];

  bool _accepts(PointerEvent event, EventContext context) {
    final input = context.getEditorController().inputCubit;
    if (event.kind == .touch && input.moveEnabled) return false;
    return !input.effectivePenOnlyInput ||
        event.kind == .stylus ||
        event.kind == .invertedStylus;
  }

  Offset _place(PointerEvent event, EventContext context) =>
      context.getCameraTransform().localToGlobal(
        PointerManipulationHandler.calculatePointerPosition(
          context.getToolState(),
          event.localPosition,
          context.viewportSize,
          context.getCameraTransform(),
          event is! PointerDownEvent,
        ),
      );

  void _write(PointerEvent event, EventContext context) {
    final element = _element, at = _place(event, context);
    if (element == null || !context.getDocumentBloc().isInBounds(at)) return;
    _element = element.copyWith(
      points: [
        ...element.points,
        PathPoint.fromPoint(at.toPoint(), getPressureOfEvent(event)),
      ],
    );
    context.refreshForegrounds();
  }

  Future<void> _rub(PointerEvent event, EventContext context) async {
    if (_asking) return;
    _asking = true;
    try {
      final controller = context.getEditorController();
      final found = await context.getDocumentBloc().rayCast(
        _place(event, context),
        22 / context.getCameraTransform().size,
      );
      final effects = controller.transformCubit.strip?.effects;
      for (final renderer in found.whereType<PenRenderer>()) {
        if (renderer.isSecret) effects?.reveal(renderer);
      }
    } finally {
      _asking = false;
    }
  }

  @override
  Future<void> onPointerDown(
    PointerDownEvent event,
    EventContext context,
  ) async {
    if (_pointer != null || !_accepts(event, context)) return;
    _pointer = event.pointer;
    if (data.rub) return _rub(event, context);
    _element = PenElement(
      id: createUniqueId(),
      zoom: context.getCameraTransform().size,
      collection: context.getState()?.currentCollection ?? '',
      extra: const {secretInk: true},
      property: PenProperty(
        strokeWidth: data.strokeWidth,
        paint: ElementPaint.solid(color: data.color),
      ),
    );
    _write(event, context);
  }

  @override
  Future<void> onPointerMove(
    PointerMoveEvent event,
    EventContext context,
  ) async {
    if (event.pointer != _pointer) return;
    data.rub ? await _rub(event, context) : _write(event, context);
  }

  @override
  void onPointerUp(PointerUpEvent event, EventContext context) {
    if (event.pointer != _pointer) return;
    _write(event, context);
    final element = _element, state = context.getState();
    _clear();
    if (element == null || element.points.isEmpty || state == null) return;
    context.addDocumentEvent(
      ElementsCreated(
        [element],
        pageName: state.pageName,
        layer: state.currentLayer,
      ),
    );
    // It dries in front of the writer's eyes.
    context.getEditorController().transformCubit.strip?.effects?.reveal(
      PenRenderer(element),
      seconds: 1.2,
    );
    context.refresh();
  }

  void _clear() {
    _element = null;
    _pointer = null;
  }

  @override
  void onPointerCancel(PointerCancelEvent event, EventContext context) {
    if (event.pointer != _pointer) return;
    _clear();
    context.refreshForegrounds();
  }

  @override
  void onScaleStartAbort(ScaleStartDetails details, EventContext context) {
    _clear();
    context.refreshForegrounds();
  }

  @override
  void resetInput(DocumentBloc bloc) => _clear();

  @override
  SRGBColor getColor() => data.color;

  @override
  SecretTool setColor(SRGBColor color) =>
      data.copyWith(color: color.withValues(a: 0xFF));

  @override
  double getStrokeWidth() => data.strokeWidth;

  @override
  SecretTool setStrokeWidth(double width) => data.copyWith(strokeWidth: width);

  @override
  MouseCursor get cursor =>
      data.rub ? SystemMouseCursors.grab : SystemMouseCursors.precise;
}

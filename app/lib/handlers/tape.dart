part of 'handler.dart';

const _tapeKey = 'klebeband';
const _tapeOpenKey = 'offen';

/// Whether [element] is a strip of tape that covers something.
bool isTape(PadElement element) =>
    element is ShapeElement && element.extra[_tapeKey] == true;

bool isTapeOpen(PadElement element) =>
    isTape(element) && (element as ShapeElement).extra[_tapeOpenKey] == true;

/// A lifted tape keeps a faint outline, so that it can be put back.
ShapeElement setTapeOpen(ShapeElement element, bool open) {
  final color = element.property.paint.previewColor.withValues(a: 0xFF);
  return element.copyWith(
    extra: {...element.extra, _tapeOpenKey: open},
    property: element.property.copyWith(
      shape: RectangleShape(
        fillPaint: ElementPaint.solid(
          color: open ? color.withValues(a: 0x18) : color,
        ),
      ),
      strokeStyle: open ? StrokeStyle.dashed : StrokeStyle.solid,
    ),
  );
}

/// A strip from [from] to [to]. Nearly level strips become level, because
/// they mostly cover a line of writing.
ShapeElement? createTape(
  Offset from,
  Offset to, {
  required double width,
  required SRGBColor color,
  double viewportRotation = 0,
  String collection = '',
}) {
  final delta = to - from;
  if (delta.distance < width / 2) return null;
  var angle = delta.direction + viewportRotation;
  final level = (angle / (pi / 2)).roundToDouble() * pi / 2;
  if ((angle - level).abs() < 10 * pi / 180) angle = level;
  angle -= viewportRotation;
  final length = delta.distance;
  final center = from + Offset.fromDirection(angle, length / 2);
  final rect = Rect.fromCenter(center: center, width: length, height: width);
  final element = PadElement.shape(
    id: createUniqueId(),
    firstPosition: rect.topLeft.toPoint(),
    secondPosition: rect.bottomRight.toPoint(),
    rotation: angle * 180 / pi,
    collection: collection,
    extra: const {_tapeKey: true},
    property: ShapeProperty(
      strokeWidth: 1,
      shape: const RectangleShape(),
      paint: ElementPaint.solid(color: color.withValues(a: 0xFF)),
    ),
  );
  return setTapeOpen(element as ShapeElement, false);
}

class TapeHandler extends Handler<TapeTool> with ColoredHandler {
  Offset? _from, _to;
  int? _pointer;

  TapeHandler(super.data);

  ShapeElement? _strip(CameraTransform transform, [String collection = '']) {
    final from = _from, to = _to;
    if (from == null || to == null) return null;
    return createTape(
      from,
      to,
      width: data.strokeWidth,
      color: data.color,
      viewportRotation: transform.rotation,
      collection: collection,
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
    if (_strip(editorController.transformCubit.state) case final strip?)
      ShapeRenderer(strip),
  ];

  bool _accepts(PointerEvent event, EventContext context) {
    final input = context.getEditorController().inputCubit;
    final touch = event.kind == .touch;
    if (touch && input.moveEnabled) return false;
    return !input.effectivePenOnlyInput ||
        event.kind == .stylus ||
        event.kind == .invertedStylus;
  }

  Offset _position(PointerEvent event, EventContext context) =>
      context.getCameraTransform().localToGlobal(
        PointerManipulationHandler.calculatePointerPosition(
          context.getToolState(),
          event.localPosition,
          context.viewportSize,
          context.getCameraTransform(),
          event is! PointerDownEvent,
        ),
      );

  void _clear() {
    _from = _to = null;
    _pointer = null;
  }

  @override
  void onPointerDown(PointerDownEvent event, EventContext context) {
    if (_pointer != null || !_accepts(event, context)) return;
    _pointer = event.pointer;
    _from = _to = _position(event, context);
  }

  @override
  void onPointerMove(PointerMoveEvent event, EventContext context) {
    if (event.pointer != _pointer) return;
    _to = _position(event, context);
    context.refreshForegrounds();
  }

  @override
  void onPointerUp(PointerUpEvent event, EventContext context) {
    if (event.pointer != _pointer) return;
    _to = _position(event, context);
    final state = context.getState();
    final strip = _strip(
      context.getCameraTransform(),
      state?.currentCollection ?? '',
    );
    _clear();
    if (strip != null && state != null) {
      context.addDocumentEvent(
        ElementsCreated(
          [strip],
          pageName: state.pageName,
          layer: state.currentLayer,
        ),
      );
    }
    context.refresh();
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
  TapeTool setColor(SRGBColor color) =>
      data.copyWith(color: color.withValues(a: 0xFF));

  @override
  double getStrokeWidth() => data.strokeWidth;

  @override
  TapeTool setStrokeWidth(double width) => data.copyWith(strokeWidth: width);

  @override
  MouseCursor get cursor => SystemMouseCursors.precise;
}

part of 'handler.dart';

mixin _DrawsWithPen<T> on Handler<T> {
  bool acceptsPointer(PointerEvent event, EventContext context) {
    final input = context.getEditorController().inputCubit;
    if (event.kind == .touch && input.moveEnabled) return false;
    return !input.effectivePenOnlyInput ||
        event.kind == .stylus ||
        event.kind == .invertedStylus;
  }

  void say(EventContext context, String text) =>
      ScaffoldMessenger.of(context.buildContext)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(text)));
}

typedef _FillJob = (
  Uint8List pixels,
  int width,
  int height,
  int x,
  int y,
  double tolerance,
  int gap,
);

(List<Offset>, bool)? _fillArea(_FillJob job) {
  final (pixels, width, height, x, y, tolerance, gap) = job;
  final area = floodArea(
    pixels,
    width,
    height,
    x,
    y,
    tolerance: tolerance,
    gap: gap,
  );
  return area == null ? null : (outlineOf(area.mask, width, height), area.open);
}

/// Fills the area between lines with one tap.
class FillHandler extends Handler<FillTool> with ColoredHandler, _DrawsWithPen {
  FillHandler(super.data);

  bool _busy = false;
  int? _pointer;
  Offset? _start;

  @override
  void onPointerDown(PointerDownEvent event, EventContext context) {
    if (_pointer != null || !acceptsPointer(event, context)) return;
    _pointer = event.pointer;
    _start = event.localPosition;
  }

  @override
  Future<void> onPointerUp(PointerUpEvent event, EventContext context) async {
    if (event.pointer != _pointer) return;
    final start = _start!;
    _pointer = _start = null;
    if ((event.localPosition - start).distance > 24) return;
    await fillAt(context.getCameraTransform().localToGlobal(start), context);
  }

  @override
  void onPointerCancel(PointerCancelEvent event, EventContext context) =>
      _pointer = _start = null;

  @override
  void onScaleStartAbort(ScaleStartDetails details, EventContext context) =>
      _pointer = _start = null;

  @override
  void resetInput(DocumentBloc bloc) => _pointer = _start = null;

  Future<void> fillAt(Offset place, EventContext context) async {
    final state = context.getState();
    if (_busy || state == null || state.isLayerLocked) return;
    if (!context.getDocumentBloc().isInBounds(place)) return;
    _busy = true;
    try {
      final transform = context.getCameraTransform();
      final sheet = state.page.areas
          .map((e) => e.rect)
          .firstWhereOrNull((e) => e.contains(place));
      // A whole sheet, or on an endless page a bit more than can be seen.
      final view = transform.localToGlobalRect(
        Offset.zero & context.viewportSize,
      );
      final part = sheet ?? view.inflate(view.longestSide * .15);
      final quality = min(
        max(2.0, transform.size * 1.5),
        2000 / part.longestSide,
      );
      final controller = context.getEditorController();
      final image = await controller.rendererCubit.renderImage(
        controller,
        state.data,
        state.page,
        state.info,
        ImageExportOptions(
          width: part.width,
          height: part.height,
          x: part.left,
          y: part.top,
          quality: quality,
        ),
        invisibleLayers: state.invisibleLayers,
        docState: state,
      );
      if (image == null) return;
      final width = image.width, height = image.height;
      final bytes = await image.toByteData();
      image.dispose();
      if (bytes == null) return;
      final scale = width / part.width;
      final result = await compute(_fillArea, (
        bytes.buffer.asUint8List(),
        width,
        height,
        ((place.dx - part.left) * scale).floor(),
        ((place.dy - part.top) * scale).floor(),
        data.tolerance,
        (data.gap * scale / 2).round(),
      ));
      if (result == null || result.$1.length < 3) return;
      final (outline, open) = result;
      if (open && sheet == null) {
        if (context.buildContext.mounted) {
          say(
            context,
            'Die Fläche ist nicht geschlossen. Größere Lücken lassen sich in '
            'den Optionen erlauben.',
          );
        }
        return;
      }
      final bloc = context.getDocumentBloc();
      bloc.add(
        ElementsCreated(
          [
            PolygonElement(
              id: createUniqueId(),
              collection: state.currentCollection,
              points: [
                for (final point in outline)
                  PolygonPoint(
                    part.left + point.dx / scale,
                    part.top + point.dy / scale,
                  ),
              ],
              property: PolygonProperty(
                strokeWidth: 0,
                paint: const ElementPaint.solid(color: SRGBColor.transparent),
                fillPaint: data.paint,
              ),
            ),
          ],
          pageName: state.pageName,
          layer: state.currentLayer,
        ),
      );
    } finally {
      _busy = false;
    }
  }

  @override
  SRGBColor getColor() => data.paint.previewColor;

  @override
  FillTool setColor(SRGBColor color) =>
      data.copyWith(paint: ElementPaint.solid(color: color));

  @override
  MouseCursor get cursor => SystemMouseCursors.precise;
}

typedef _SmudgeJob = (
  Uint8List pixels,
  int width,
  int height,
  List<Offset> path,
  double radius,
  double strength,
);

Uint8List _smudge(_SmudgeJob job) {
  final (pixels, width, height, path, radius, strength) = job;
  final copy = Uint8List.fromList(pixels);
  smudgePixels(copy, width, height, path, radius: radius, strength: strength);
  return copy;
}

/// Marks pictures that came from smudged strokes, so that they can be smudged
/// again.
const smudgedKey = 'smudged';

/// Rubs over strokes. They become a picture where they were touched.
class SmudgeHandler extends Handler<SmudgeTool> with _DrawsWithPen {
  SmudgeHandler(super.data);

  int? _pointer;
  bool _busy = false;
  final List<Offset> _path = [];

  @override
  List<Renderer> createForegrounds(
    EditorController editorController,
    NoteData document,
    DocumentPage page,
    DocumentInfo info, [
    Area? currentArea,
  ]) => [
    // The trail of the finger, until the colours have followed it.
    if (_path.length > 1)
      PenRenderer(
        PenElement(
          points: [for (final e in _path) PathPoint(e.dx, e.dy)],
          zoom: editorController.transformCubit.state.size,
          property: PenProperty(
            strokeWidth: data.strokeWidth,
            thinning: 0,
            paint: ElementPaint.solid(
              color:
                  (isDarkGround(page.backgrounds)
                          ? SRGBColor.white
                          : SRGBColor.black)
                      .withValues(a: 0x1C),
            ),
          ),
        ),
      ),
  ];

  @override
  void onPointerDown(PointerDownEvent event, EventContext context) {
    if (_pointer != null || _busy || !acceptsPointer(event, context)) return;
    if (context.getState()?.isLayerLocked ?? true) return;
    _pointer = event.pointer;
    _path
      ..clear()
      ..add(context.getCameraTransform().localToGlobal(event.localPosition));
  }

  @override
  void onPointerMove(PointerMoveEvent event, EventContext context) {
    if (event.pointer != _pointer) return;
    _path.add(context.getCameraTransform().localToGlobal(event.localPosition));
    context.refreshForegrounds();
  }

  @override
  Future<void> onPointerUp(PointerUpEvent event, EventContext context) async {
    if (event.pointer != _pointer) return;
    _pointer = null;
    _path.add(context.getCameraTransform().localToGlobal(event.localPosition));
    _busy = true;
    try {
      await smudge(List.of(_path), context);
    } finally {
      _busy = false;
      _path.clear();
      if (context.buildContext.mounted) context.refreshForegrounds();
    }
  }

  void _clear() {
    _pointer = null;
    if (!_busy) _path.clear();
  }

  @override
  void onPointerCancel(PointerCancelEvent event, EventContext context) =>
      _clear();

  @override
  void onScaleStartAbort(ScaleStartDetails details, EventContext context) =>
      _clear();

  @override
  void resetInput(DocumentBloc bloc) => _clear();

  /// What lies under the finger, on this layer and made of colour.
  static List<Renderer<PadElement>> _touched(
    Iterable<Renderer<PadElement>> renderers,
    List<Offset> path,
    double radius,
  ) => [
    for (final renderer in renderers)
      if (switch (renderer.element) {
        PenElement(:final points, :final property, :final extra) =>
          !extra.containsKey(secretInk) &&
              path.any((at) {
                final reach = radius + property.strokeWidth / 2;
                if (!(renderer.expandedRect?.inflate(reach).contains(at) ??
                    false)) {
                  return false;
                }
                if (renderer.rotation != 0 || points.length == 1) return true;
                for (var i = 1; i < points.length; i++) {
                  final from = points[i - 1].toOffset();
                  final way = points[i].toOffset() - from, arm = at - from;
                  final t = way.distanceSquared == 0
                      ? 0.0
                      : ((arm.dx * way.dx + arm.dy * way.dy) /
                                way.distanceSquared)
                            .clamp(0.0, 1.0);
                  if ((arm - way * t).distance <= reach) return true;
                }
                return false;
              }),
        ImageElement(:final extra) =>
          extra.containsKey(smudgedKey) &&
              path.any(
                renderer.expandedRect?.inflate(radius).contains ?? (_) => false,
              ),
        PolygonElement() => path.any(
          renderer.expandedRect?.inflate(radius).contains ?? (_) => false,
        ),
        _ => false,
      })
        renderer,
  ];

  Future<void> smudge(List<Offset> path, EventContext context) async {
    final state = context.getState();
    if (state == null) return;
    final radius = data.strokeWidth / 2;
    var way = Rect.fromPoints(path.first, path.first);
    for (final point in path) {
      way = way.expandToInclude(Rect.fromPoints(point, point));
    }
    if (way.longestSide < 1) return;
    final controller = context.getEditorController();
    final touched = _touched(
      controller.rendererCubit
          .visibleRenderers(way.inflate(radius))
          .where((e) => e.layer == state.currentLayer && e.element.id != null),
      path,
      radius,
    );
    if (touched.isEmpty) return;
    // From the bottom to the top, just as they lie on the page.
    final order = {
      for (final (i, e)
          in state.page.getLayer(state.currentLayer).content.indexed)
        e.id: i,
    };
    touched.sort(
      (a, b) => (order[a.element.id] ?? 0).compareTo(order[b.element.id] ?? 0),
    );
    var part = way.inflate(radius);
    for (final renderer in touched) {
      part = part.expandToInclude(renderer.expandedRect!);
    }
    final sheet = state.page.areas
        .map((e) => e.rect)
        .firstWhereOrNull((e) => e.contains(path.first));
    if (sheet != null) part = part.intersect(sheet);
    if (part.isEmpty) return;
    part = part.inflate(2);
    final quality = min(
      max(2.0, context.getCameraTransform().size * 1.5),
      2200 / part.longestSide,
    );
    final image = await controller.rendererCubit.renderImage(
      controller,
      state.data,
      state.page.copyWith(
        // Just the strokes. How their layer looks still comes on top.
        layers: [
          for (final layer in state.page.layers)
            layer.copyWith(opacity: 1, blend: .normal, masked: false),
        ],
      ),
      state.info,
      ImageExportOptions(
        width: part.width,
        height: part.height,
        x: part.left,
        y: part.top,
        quality: quality,
        renderBackground: false,
      ),
      cameraViewport: controller.rendererCubit.state.cameraViewport.unbake(
        unbakedElements: touched,
        visibleElements: touched,
        rendererStates: const {},
      ),
      docState: state,
    );
    if (image == null) return;
    final width = image.width, height = image.height;
    final bytes = await image.toByteData();
    image.dispose();
    if (bytes == null) return;
    final scale = width / part.width;
    final pixels = await compute(_smudge, (
      bytes.buffer.asUint8List(),
      width,
      height,
      [for (final e in path) (e - part.topLeft) * scale],
      radius * scale,
      data.strength.clamp(0.05, .98),
    ));
    final result = await imageOfPixels(pixels, width, height);
    final png = await result.toByteData(format: ui.ImageByteFormat.png);
    result.dispose();
    if (png == null) return;
    // Undone in one step: the first stroke becomes the picture.
    context.getDocumentBloc().add(
      ElementsChanged({
        for (final (i, renderer) in touched.indexed)
          renderer.element.id!: [
            if (i == touched.length - 1)
              ImageElement(
                id: createUniqueId(),
                collection: state.currentCollection,
                position: part.topLeft.toPoint(),
                width: width.toDouble(),
                height: height.toDouble(),
                constraints: ScaledElementConstraints(
                  scaleX: 1 / scale,
                  scaleY: 1 / scale,
                ),
                source: UriData.fromBytes(
                  png.buffer.asUint8List(),
                  mimeType: 'image/png',
                ).toString(),
                extra: const {smudgedKey: true},
              ),
          ],
      }, pageName: state.pageName),
    );
  }

  @override
  MouseCursor get cursor => SystemMouseCursors.precise;
}

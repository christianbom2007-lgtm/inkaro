part of 'handler.dart';

/// How many pixels of the screen the loupe shows from side to side.
const _loupePixels = 11;

typedef _Sample = ({ui.Image image, SRGBColor color});

/// What lies under the tip, large enough to hit a single line.
class _Loupe extends Renderer<ToolCursorData<_Sample>> {
  _Loupe(super.element);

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
    final tip = transform.localToGlobal(element.position);
    // Beside the hand, and below the tip where there is no room above.
    final below = element.position.dy < 150;
    final (:image, :color) = element.tool;
    canvas
      ..save()
      ..translate(tip.dx, tip.dy)
      ..rotate(-transform.rotation)
      ..scale(1 / transform.size)
      ..translate(0, below ? 92 : -92);
    const radius = 54.0;
    final round = Rect.fromCircle(center: Offset.zero, radius: radius);
    canvas
      ..drawShadow(Path()..addOval(round), Colors.black, 8, true)
      ..save()
      ..clipPath(Path()..addOval(round))
      ..drawRect(round, Paint()..color = Colors.white)
      ..drawImageRect(
        image,
        Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
        round,
        Paint()..filterQuality = FilterQuality.none,
      )
      ..restore()
      ..drawCircle(
        Offset.zero,
        radius - 4,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 8
          ..color = color.toColor(),
      );
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = Colors.white;
    const pixel = 2 * radius / _loupePixels;
    canvas
      ..drawCircle(Offset.zero, radius, edge)
      ..drawRect(
        Rect.fromCircle(center: Offset.zero, radius: pixel / 2 + 1),
        edge..color = Colors.black54,
      )
      ..drawRect(
        Rect.fromCircle(center: Offset.zero, radius: pixel / 2),
        edge..color = Colors.white,
      )
      ..restore();
  }
}

class EyeDropperHandler extends Handler<EyeDropperTool> {
  Offset? _at, _next;
  _Sample? _sample;
  bool _busy = false;

  EyeDropperHandler(super.data);

  @override
  FutureOr<SelectState> onSelected(
    BuildContext context, [
    bool wasAdded = true,
  ]) {
    if (!wasAdded) {
      final editorController = context.read<EditorController>();
      editorController.toolCubit.changeTemporaryHandler(
        context,
        editorController,
        data,
        temporaryState: TemporaryState.removeAfterRelease,
      );
    }
    return super.onSelected(context);
  }

  @override
  List<Renderer> createForegrounds(
    EditorController editorController,
    NoteData document,
    DocumentPage page,
    DocumentInfo info, [
    Area? currentArea,
  ]) => [
    if ((_at, _sample) case (final at?, final sample?))
      _Loupe(ToolCursorData(sample, at)),
  ];

  /// Reads the pixels around [position] as they are on the screen.
  Future<_Sample?> _read(Offset position, EventContext context) async {
    final state = context.getState();
    if (state == null) return null;
    final camera = context.getCameraTransform();
    final corner = camera.localToGlobal(
      position - const Offset(_loupePixels / 2, _loupePixels / 2),
    );
    final editorController = context.getEditorController();
    final image = await editorController.rendererCubit.renderImage(
      editorController,
      state.data,
      state.page,
      state.info,
      ImageExportOptions(
        width: _loupePixels.toDouble(),
        height: _loupePixels.toDouble(),
        x: corner.dx,
        y: corner.dy,
        scale: camera.size,
        rotation: camera.rotation,
      ),
      invisibleLayers: state.invisibleLayers,
      docState: state,
    );
    if (image == null) return null;
    final bytes = await image.toByteData();
    if (bytes == null) {
      image.dispose();
      return null;
    }
    final middle = (_loupePixels * _loupePixels ~/ 2) * 4;
    return (
      image: image,
      color: SRGBColor.from(
        r: bytes.getUint8(middle),
        g: bytes.getUint8(middle + 1),
        b: bytes.getUint8(middle + 2),
      ),
    );
  }

  /// Only the newest place counts while one is still being read.
  Future<void> _look(Offset position, EventContext context) async {
    _next = position;
    if (_busy) return;
    _busy = true;
    try {
      while (_next != null) {
        final at = _next!;
        _next = null;
        final sample = await _read(at, context);
        if (sample == null) continue;
        final old = _sample;
        _sample = sample;
        _at = at;
        context.refreshForegrounds();
        // The last frame may still show it.
        if (old != null) {
          Future.delayed(const Duration(seconds: 1), old.image.dispose);
        }
      }
    } finally {
      _busy = false;
    }
  }

  @override
  void onPointerDown(PointerDownEvent event, EventContext context) =>
      unawaited(_look(event.localPosition, context));

  @override
  void onPointerMove(PointerMoveEvent event, EventContext context) =>
      unawaited(_look(event.localPosition, context));

  @override
  void onPointerHover(PointerHoverEvent event, EventContext context) =>
      unawaited(_look(event.localPosition, context));

  @override
  void onPointerExit(PointerExitEvent event, EventContext context) {
    _next = _at = null;
    context.refreshForegrounds();
  }

  @override
  Future<void> onPointerUp(PointerUpEvent event, EventContext context) async {
    final sample = await _read(event.localPosition, context);
    _next = _at = null;
    if (sample == null) return;
    sample.image.dispose();
    final color = sample.color;
    final handler = context.getEditorController().toolCubit.getHandler(
      editable:
          context.getEditorController().saveCubit.state.embedding?.editable !=
          false,
      disableTemporary: true,
    );
    if (handler is ColoredHandler) {
      handler.changeToolColor(context.getDocumentBloc(), color);
    } else {
      saveToClipboard(
        context.buildContext,
        color.toHexString(alpha: false),
        leading: ColorButton(color: color.toColor().withAlpha(255), size: 32),
      );
    }
    context.refreshForegrounds();
  }
}

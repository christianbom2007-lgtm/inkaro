part of 'handler.dart';

class GeneralHandHandler<T> extends Handler<T> {
  bool _moved = false;

  GeneralHandHandler(super.data);

  @override
  void onScaleEnd(ScaleEndDetails details, EventContext context) {
    _moved = false;
    context.updateCursor(cursor);
  }

  @override
  bool onScaleStart(ScaleStartDetails details, EventContext context) {
    _moved = true;
    context.updateCursor(cursor);
    return false;
  }

  @override
  MouseCursor get cursor =>
      _moved ? SystemMouseCursors.grabbing : SystemMouseCursors.grab;
}

class FallbackHandler<T extends Tool> extends GeneralHandHandler<T> {
  FallbackHandler(super.data);
}

class HandHandler extends GeneralHandHandler<HandTool> {
  HandHandler([HandTool? tool]) : super(tool ?? HandTool());

  (Duration, Offset)? _lastTap;
  final _clock = Stopwatch()..start();

  /// A double click with the mouse starts typing there. On the tablet the hand
  /// stays a hand.
  @override
  void onTapUp(TapUpDetails details, EventContext context) {
    if (isWritingDevice || details.kind != PointerDeviceKind.mouse) return;
    final now = _clock.elapsed, position = details.localPosition;
    final isDouble = switch (_lastTap) {
      (final time, final before) =>
        now - time <= kDoubleTapTimeout &&
            (position - before).distance <= kDoubleTapSlop,
      null => false,
    };
    _lastTap = isDouble ? null : (now, position);
    if (isDouble) unawaited(_type(context, position));
  }

  Future<void> _type(EventContext context, Offset position) async {
    final tools = context.getState()?.info.tools ?? const <Tool>[];
    final index = tools.indexWhere((e) => e is LabelTool);
    if (index < 0) return;
    final handler = await context.getEditorController().toolCubit.changeTool(
      context.getEditorController(),
      context.getDocumentBloc(),
      index: index,
      context: context.buildContext,
    );
    if (handler is LabelHandler && context.buildContext.mounted) {
      await handler.create(context, position);
    }
  }
}

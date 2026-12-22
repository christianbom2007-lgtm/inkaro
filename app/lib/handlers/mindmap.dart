part of 'handler.dart';

/// Every map starts with one thought in the middle.
MindmapElement createMindmap(
  Offset position, {
  required bool dark,
  MindmapLayout layout = MindmapLayout.both,
  double scale = 1,
  String collection = '',
}) => PadElement.mindmap(
  id: createUniqueId(),
  position: position.toPoint(),
  layout: layout,
  scale: scale,
  collection: collection,
  foreground: dark ? const SRGBColor(0xFFE8EAEE) : const SRGBColor(0xFF1F2937),
  root: MindmapNode(id: createUniqueId()),
) as MindmapElement;

class MindmapHandler extends Handler<MindmapTool> {
  bool _dismisses = false;

  MindmapHandler(super.data);

  @override
  void onPointerDown(PointerDownEvent event, EventContext context) {
    // This tap only ended the work on a map.
    _dismisses = mindmapFocus.dismissedBy == event.pointer;
  }

  @override
  void onTapUp(TapUpDetails details, EventContext context) {
    if (_dismisses) return;
    final state = context.getState();
    if (state == null) return;
    final transform = context.getCameraTransform();
    final position = transform.localToGlobal(details.localPosition);
    if (!context.getDocumentBloc().isInBounds(position)) return;
    final map = createMindmap(
      position,
      dark: isDarkGround(state.page.backgrounds),
      layout: data.layout,
      collection: state.currentCollection,
    );
    context.addDocumentEvent(
      ElementsCreated(
        [map],
        pageName: state.pageName,
        layer: state.currentLayer,
      ),
    );
    mindmapFocus.value = MindmapFocus(map.id!, map.root.id, edit: true);
    context.refresh();
  }

  @override
  MouseCursor get cursor => SystemMouseCursors.click;
}

part of 'handler.dart';

/// Sets the symbols of an ER model. Everything that is close together belongs
/// to one diagram, so that its symbols can be joined.
class DiagramHandler extends Handler<DiagramTool> {
  bool _dismisses = false;

  DiagramHandler(super.data);

  @override
  void onPointerDown(PointerDownEvent event, EventContext context) {
    // This tap only ended the typing.
    _dismisses = diagramFocus.dismissedBy == event.pointer;
  }

  @override
  void onTapUp(TapUpDetails details, EventContext context) {
    if (_dismisses) return;
    final state = context.getState();
    if (state == null) return;
    final position = context.getCameraTransform().localToGlobal(
      details.localPosition,
    );
    if (!context.getDocumentBloc().isInBounds(position)) return;
    final node = DiagramNode(id: createUniqueId(), shape: data.shape);
    DiagramRenderer? near;
    var best = 400.0;
    for (final renderer
        in context
            .getEditorController()
            .rendererCubit
            .state
            .cameraViewport
            .visibleElements
            .whereType<DiagramRenderer>()) {
      final rect = renderer.rect;
      final distance =
          (position -
                  Offset(
                    position.dx.clamp(rect.left, rect.right),
                    position.dy.clamp(rect.top, rect.bottom),
                  ))
              .distance;
      if (renderer.element.id != null && distance < best) {
        best = distance;
        near = renderer;
      }
    }
    final String id;
    if (near != null) {
      id = near.element.id!;
      final place = diagramPoint(near, position);
      context.addDocumentEvent(
        ElementsChanged({
          id: [
            near.element.copyWith(
              content: near.element.content.add(
                node.copyWith(center: place.toPoint()),
              ),
            ),
          ],
        }, pageName: state.pageName),
      );
    } else {
      id = createUniqueId();
      context.addDocumentEvent(
        ElementsCreated(
          [
            PadElement.diagram(
              id: id,
              position: position.toPoint(),
              collection: state.currentCollection,
              foreground: isDarkGround(state.page.backgrounds)
                  ? const SRGBColor(0xFFE8EAEE)
                  : const SRGBColor(0xFF1F2937),
              content: DiagramContent(nodes: [node]),
            ),
          ],
          pageName: state.pageName,
          layer: state.currentLayer,
        ),
      );
    }
    diagramFocus.value = DiagramFocus(id, node.id, edit: true);
    context.refresh();
  }

  @override
  PreferredSizeWidget getToolbar(DocumentBloc bloc) => DiagramPalette(
    shape: data.shape,
    onChanged: (shape) => changeTool(bloc, data.copyWith(shape: shape)),
  );

  @override
  MouseCursor get cursor => SystemMouseCursors.click;
}

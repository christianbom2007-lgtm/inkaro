import 'dart:async';
import 'dart:math';

import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly/cubits/transform.dart';
import 'package:butterfly/handlers/handler.dart';
import 'package:butterfly/helpers/point.dart';
import 'package:butterfly/models/viewport.dart';
import 'package:butterfly/renderers/diagram_layout.dart';
import 'package:butterfly/renderers/renderer.dart';
import 'package:butterfly/widgets/look.dart';
import 'package:butterfly/widgets/early_keys.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_leap/material_leap.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// The symbol, or the line between two symbols, that is being worked on.
@immutable
class DiagramFocus {
  final String diagram, node;

  /// The other end if a line is chosen.
  final String? other;

  /// Whether the text should open for typing.
  final bool edit;

  /// Whether the next tap on a symbol draws a line to it.
  final bool connect;

  const DiagramFocus(
    this.diagram,
    this.node, {
    this.other,
    this.edit = false,
    this.connect = false,
  });

  DiagramFocus change({bool edit = false, bool connect = false}) =>
      DiagramFocus(diagram, node, other: other, edit: edit, connect: connect);

  @override
  bool operator ==(Object other) =>
      other is DiagramFocus &&
      other.diagram == diagram &&
      other.node == node &&
      other.other == this.other &&
      other.edit == edit &&
      other.connect == connect;

  @override
  int get hashCode => Object.hash(diagram, node, other, edit, connect);
}

class DiagramFocusNotifier extends ValueNotifier<DiagramFocus?> {
  DiagramFocusNotifier() : super(null);

  /// The pointer that ended the typing. It must do nothing else.
  int? dismissedBy;

  /// What is being typed. It outlives the layer, which may be built anew at
  /// any moment, for example after saving.
  ({DiagramFocus focus, TextEditingController text})? draft;
}

final diagramFocus = DiagramFocusNotifier();

/// From the page into the coordinates of a diagram.
Offset diagramPoint(DiagramRenderer diagram, Offset point) {
  final center = diagram.rect.center;
  final turned = (point - center).rotate(
    Offset.zero,
    -diagram.rotation * pi / 180,
  );
  final local =
      center + Offset(turned.dx - turned.dy * diagram.shear, turned.dy);
  return (local - diagram.element.position.toOffset()) / diagram.element.scale;
}

/// All symbols next to each other, each drawn as it looks on the page.
class DiagramPalette extends StatelessWidget implements PreferredSizeWidget {
  final DiagramShape shape;
  final ValueChanged<DiagramShape> onChanged;

  const DiagramPalette({
    super.key,
    required this.shape,
    required this.onChanged,
  });

  @override
  Size get preferredSize => const Size.fromHeight(52);

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      mainAxisSize: .min,
      children: [
        for (final value in DiagramShape.values)
          IconButton(
            tooltip: diagramShapeName(value),
            isSelected: value == shape,
            style: value == shape
                ? IconButton.styleFrom(
                    backgroundColor: ColorScheme.of(context).primaryContainer,
                  )
                : null,
            onPressed: () => onChanged(value),
            icon: DiagramSymbol(value),
          ),
      ],
    ),
  );
}

class DiagramSymbol extends StatelessWidget {
  final DiagramShape shape;
  const DiagramSymbol(this.shape, {super.key});

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size(30, 22),
    painter: _SymbolPainter(shape, Theme.of(context).colorScheme.onSurface),
  );
}

class _SymbolPainter extends CustomPainter {
  final DiagramShape shape;
  final Color color;
  const _SymbolPainter(this.shape, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(1);
    paintDiagramShape(canvas, shape, rect, color, width: 1.2);
    if (shape == .keyAttribute) {
      canvas.drawLine(
        rect.center + const Offset(-6, 3),
        rect.center + const Offset(6, 3),
        Paint()
          ..color = color
          ..strokeWidth = 1.6,
      );
    }
  }

  @override
  bool shouldRepaint(_SymbolPainter old) =>
      old.shape != shape || old.color != color;
}

/// Everything that can be done with an ER model directly on the page:
/// choosing, typing, dragging, joining and the small bar next to a symbol.
class DiagramLayer extends StatefulWidget {
  final CameraViewport viewport;
  final Handler handler;
  final bool penOnly;

  const DiagramLayer({
    super.key,
    required this.viewport,
    required this.handler,
    this.penOnly = false,
  });

  @override
  State<DiagramLayer> createState() => _DiagramLayerState();
}

class _DiagramLayerState extends State<DiagramLayer> {
  final _keys = FocusNode(debugLabel: 'ER-Modell');
  Future<void> _queue = Future.value();
  ({String diagram, String node, Offset moved})? _drag;
  Timer? _saving;

  /// The field was asked for, but does not take the keys itself yet.
  bool _opening = false;

  DiagramFocus? get _focus => diagramFocus.value;

  @override
  void initState() {
    super.initState();
    diagramFocus.addListener(_onFocus);
    FocusManager.instance.addEarlyKeyEventHandler(_onEarlyKey);
    if (_focus case final focus? when focus.edit) _openText(focus);
  }

  @override
  void dispose() {
    diagramFocus.removeListener(_onFocus);
    FocusManager.instance.removeEarlyKeyEventHandler(_onEarlyKey);
    _saving?.cancel();
    _keys.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(DiagramLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Another tool was taken, so the work on the symbol is over.
    if (oldWidget.handler is DiagramHandler &&
        widget.handler is! DiagramHandler) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => diagramFocus.value = null,
      );
    }
  }

  void _onFocus() {
    if (!mounted) return;
    final focus = _focus, draft = diagramFocus.draft;
    if (focus == null || !focus.edit) _opening = false;
    if (draft != null && draft.focus != focus) {
      diagramFocus.draft = null;
      _saving?.cancel();
      _save(draft.focus, draft.text.text.trim());
    }
    if (focus != null && focus.edit) _openText(focus);
    setState(() {});
    if (focus != null && !focus.edit) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _focus == focus) _keys.requestFocus();
      });
    }
  }

  /// Fast typing must not wait for the screen: until the field is open, its
  /// letters are taken care of here.
  KeyEventResult _onEarlyKey(KeyEvent event) {
    final focus = _focus, text = diagramFocus.draft?.text;
    if (!mounted ||
        !_opening ||
        event is KeyUpEvent ||
        focus == null ||
        text == null) {
      return .ignored;
    }
    final key = event.logicalKey;
    if (typedLetter(event) case final letter?) {
      typeInto(text, letter);
      _onTyped();
    } else if (key == .backspace) {
      deleteFrom(text);
    } else if (key == .enter || key == .numpadEnter || key == .escape) {
      diagramFocus.value = focus.change(edit: false);
    } else {
      return .ignored;
    }
    return .handled;
  }

  void _save(DiagramFocus at, String text) => unawaited(
    _apply(at.diagram, (content) {
      if (at.other case final other?) {
        return content.updateEdge(
          at.node,
          other,
          (edge) => edge.copyWith(text: text),
        );
      }
      return content.update(at.node, (node) => node.copyWith(text: text));
    }),
  );

  /// Keeps the text during a pause already, in case the app is closed.
  void _onTyped() {
    _saving?.cancel();
    _saving = Timer(const Duration(milliseconds: 700), () {
      final draft = diagramFocus.draft;
      if (mounted && draft != null) _save(draft.focus, draft.text.text.trim());
    });
  }

  void _openText(DiagramFocus focus) {
    if (diagramFocus.draft?.focus == focus) return;
    _opening = true;
    final content = _find(focus.diagram)?.content;
    final other = focus.other;
    final text = TextEditingController(
      text: other == null
          ? content?.find(focus.node)?.text
          : content?.edge(focus.node, other)?.text,
    );
    text.selection = TextSelection(
      baseOffset: 0,
      extentOffset: text.text.length,
    );
    diagramFocus.draft = (focus: focus, text: text);
  }

  DiagramElement? _find(String id) {
    final state = context.read<DocumentBloc>().state;
    if (state is! DocumentLoadSuccess) return null;
    for (final element in state.page.content) {
      if (element.id == id && element is DiagramElement) return element;
    }
    return null;
  }

  /// Changes a diagram. One after the other, so that quick work never starts
  /// from an old version.
  Future<void> _apply(
    String id,
    DiagramContent Function(DiagramContent content) change,
  ) {
    final bloc = context.read<DocumentBloc>();
    return _queue = _queue.then((_) async {
      if (!mounted || bloc.isClosed) return;
      final element = _find(id);
      if (element == null) return;
      final content = change(element.content);
      if (content == element.content) return;
      final done = bloc.stream.first.timeout(
        const Duration(milliseconds: 500),
        onTimeout: () => bloc.state,
      );
      bloc.add(
        content.nodes.isEmpty
            ? ElementsRemoved([id], pageName: bloc.state.pageName)
            : ElementsChanged({
                id: [element.copyWith(content: content)],
              }, pageName: bloc.state.pageName),
      );
      try {
        await done;
      } on StateError {
        return;
      }
      if (!bloc.isClosed) unawaited(bloc.delayedBake());
    });
  }

  void _attach(DiagramRenderer diagram, DiagramFocus at, DiagramShape shape) {
    final id = createUniqueId();
    final place = diagram.plan.freePlace(at.node);
    unawaited(
      _apply(
        at.diagram,
        (content) => content.add(
          DiagramNode(id: id, shape: shape, center: place.toPoint()),
          to: at.node,
        ),
      ).then((_) {
        if (mounted) {
          diagramFocus.value = DiagramFocus(at.diagram, id, edit: true);
        }
      }),
    );
  }

  void _remove(DiagramFocus at) {
    diagramFocus.value = null;
    unawaited(
      _apply(
        at.diagram,
        (content) => at.other == null
            ? content.remove(at.node)
            : content.disconnect(at.node, at.other!),
      ),
    );
  }

  void _tapNode(String diagram, String node, {required bool active}) {
    final focus = _focus;
    if (focus != null &&
        focus.connect &&
        focus.diagram == diagram &&
        focus.node != node) {
      final from = focus.node;
      unawaited(
        _apply(diagram, (content) => content.connect(from, node)).then((_) {
          if (mounted) {
            diagramFocus.value = DiagramFocus(diagram, from, other: node);
          }
        }),
      );
      return;
    }
    final again =
        focus?.diagram == diagram &&
        focus?.node == node &&
        focus?.other == null &&
        !focus!.connect;
    diagramFocus.value = DiagramFocus(diagram, node, edit: active && again);
  }

  KeyEventResult _onKey(KeyEvent event, DiagramFocus focus) {
    if (event is! KeyDownEvent) return .ignored;
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isControlPressed ||
        keyboard.isMetaPressed ||
        keyboard.isAltPressed) {
      return .ignored;
    }
    final key = event.logicalKey;
    if (key == .delete || key == .backspace) {
      _remove(focus);
    } else if (key == .escape) {
      diagramFocus.value = null;
    } else if (key == .f2 || key == .enter) {
      diagramFocus.value = focus.change(edit: true);
    } else if (typedLetter(event) case final letter?) {
      // The whole text is chosen, so the first letter replaces it.
      diagramFocus.value = focus.change(edit: true);
      if (diagramFocus.draft?.text case final text?) typeInto(text, letter);
    } else {
      return .ignored;
    }
    return .handled;
  }

  @override
  Widget build(BuildContext context) {
    final diagrams = widget.viewport.visibleElements
        .whereType<DiagramRenderer>()
        .where((e) => e.element.id != null)
        .toList();
    if (diagrams.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) =>
          BlocBuilder<TransformCubit, CameraTransform>(
            builder: (context, transform) =>
                _buildAll(context, diagrams, transform, constraints.biggest),
          ),
    );
  }

  Widget _buildAll(
    BuildContext context,
    List<DiagramRenderer> diagrams,
    CameraTransform transform,
    Size size,
  ) {
    final focus = _focus, drag = _drag;
    final screen = (Offset.zero & size).inflate(40);
    Offset local(DiagramRenderer diagram, Offset point) =>
        transform.globalToLocal(diagram.transformPoint(diagram.toPage(point)));
    Rect place(DiagramRenderer diagram, DiagramBox box) {
      final rect = diagram.boxRect(box);
      return Rect.fromCenter(
        center: local(diagram, box.center),
        width: rect.width * transform.size,
        height: rect.height * transform.size,
      );
    }

    final focused = focus == null
        ? null
        : diagrams.where((e) => e.element.id == focus.diagram).firstOrNull;
    final box = focused?.plan.boxes[focus!.node];
    final line = focus?.other == null
        ? null
        : focused?.plan.lines
              .where((e) => e.edge.joins(focus!.node, focus.other!))
              .firstOrNull;
    final anchor = focused == null
        ? null
        : focus!.other != null
        ? (line == null
              ? null
              : Rect.fromCenter(
                  center: local(focused, line.middle),
                  width: 40,
                  height: 40,
                ))
        : box == null
        ? null
        : place(focused, box);
    return Stack(
      clipBehavior: Clip.hardEdge,
      children: [
        // Tapping beside it ends the work. While typing with the tool, that
        // tap must not set another symbol.
        if (focus != null)
          Positioned.fill(
            child: Listener(
              behavior: HitTestBehavior.translucent,
              onPointerDown: (event) {
                if (focus.edit || focus.connect || focus.other != null) {
                  diagramFocus.dismissedBy = event.pointer;
                }
                diagramFocus.value = null;
              },
            ),
          ),
        for (final diagram in diagrams) ...[
          if (_touchable(diagram))
            for (final line in diagram.plan.lines)
              Positioned.fromRect(
                key: ValueKey((
                  diagram.element.id,
                  line.edge.from,
                  line.edge.to,
                )),
                rect: Rect.fromCenter(
                  center: local(diagram, line.middle),
                  width: 44,
                  height: 44,
                ),
                child: Semantics(
                  button: true,
                  label: 'Verbindung ${line.edge.text}',
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    supportedDevices: _devices(diagram),
                    onTap: () => diagramFocus.value = DiagramFocus(
                      diagram.element.id!,
                      line.edge.from,
                      other: line.edge.to,
                    ),
                  ),
                ),
              ),
          for (final box in diagram.plan.boxes.values)
            if (place(diagram, box) case final rect when rect.overlaps(screen))
              Positioned.fromRect(
                key: ValueKey((diagram.element.id, box.node.id)),
                rect: rect,
                child: Transform.rotate(
                  angle: diagram.rotation * pi / 180 + transform.rotation,
                  child: _buildNode(context, diagram, box, transform),
                ),
              ),
        ],
        if (drag != null)
          for (final diagram in diagrams)
            if (diagram.element.id == drag.diagram)
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _DragPainter(
                      diagram,
                      transform,
                      drag.node,
                      drag.moved,
                      Theme.of(context).colorScheme.primary,
                    ),
                  ),
                ),
              ),
        if (line != null && focused != null)
          Positioned.fromRect(
            rect: Rect.fromCenter(
              center: local(focused, line.middle),
              width: 16,
              height: 16,
            ),
            child: IgnorePointer(
              child: Focus(
                focusNode: _keys,
                onKeyEvent: (_, event) =>
                    focus!.edit ? .ignored : _onKey(event, focus),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
              ),
            ),
          ),
        if (focus != null && focus.edit && anchor != null)
          _buildField(context, focus, anchor, size)
        else if (focus != null &&
            focused != null &&
            anchor != null &&
            drag == null)
          _buildBar(context, focus, focused, box, line, anchor, size),
      ],
    );
  }

  bool _active(DiagramRenderer diagram) =>
      widget.handler is DiagramHandler || _focus?.diagram == diagram.element.id;

  // Pens keep writing across a diagram, only a finger chooses a symbol.
  bool _touchable(DiagramRenderer diagram) =>
      _active(diagram) ||
      widget.handler is GeneralHandHandler ||
      widget.penOnly;

  Set<PointerDeviceKind>? _devices(DiagramRenderer diagram) =>
      _active(diagram) || widget.handler is GeneralHandHandler
      ? null
      : const {PointerDeviceKind.touch};

  Widget _buildNode(
    BuildContext context,
    DiagramRenderer diagram,
    DiagramBox box,
    CameraTransform transform,
  ) {
    if (!_touchable(diagram)) return const SizedBox.shrink();
    final id = diagram.element.id!, node = box.node.id;
    final focus = _focus;
    final active = _active(diagram);
    final selected =
        focus?.diagram == id && focus?.node == node && focus?.other == null;
    Widget child = CustomPaint(
      painter: selected
          ? _OutlinePainter(
              box.node.shape,
              Theme.of(context).colorScheme.primary,
            )
          : null,
      child: const SizedBox.expand(),
    );
    if (selected && !focus!.edit) {
      child = Focus(
        focusNode: _keys,
        onKeyEvent: (_, event) => _onKey(event, focus),
        child: child,
      );
    }
    return Semantics(
      button: true,
      label: '${diagramShapeName(box.node.shape)} ${box.node.text}',
      child: GestureDetector(
        behavior: active ? HitTestBehavior.opaque : HitTestBehavior.translucent,
        supportedDevices: _devices(diagram),
        onTap: () => _tapNode(id, node, active: active),
        onPanStart: active
            ? (_) {
                diagramFocus.value = DiagramFocus(id, node);
                setState(
                  () => _drag = (diagram: id, node: node, moved: Offset.zero),
                );
              }
            : null,
        // The symbol turns with the page, so its movement is already in the
        // directions of the diagram.
        onPanUpdate: active
            ? (details) {
                final drag = _drag;
                if (drag == null) return;
                setState(
                  () => _drag = (
                    diagram: id,
                    node: node,
                    moved:
                        drag.moved +
                        details.delta /
                            (transform.size * diagram.element.scale),
                  ),
                );
              }
            : null,
        onPanEnd: active
            ? (_) {
                final drag = _drag;
                setState(() => _drag = null);
                if (drag == null) return;
                unawaited(
                  _apply(
                    id,
                    (content) => content.update(
                      node,
                      (node) => node.copyWith(
                        center: (node.center.toOffset() + drag.moved).toPoint(),
                      ),
                    ),
                  ),
                );
              }
            : null,
        onPanCancel: active ? () => setState(() => _drag = null) : null,
        child: child,
      ),
    );
  }

  Widget _buildField(
    BuildContext context,
    DiagramFocus focus,
    Rect anchor,
    Size size,
  ) {
    final scheme = Theme.of(context).colorScheme;
    void finish() => diagramFocus.value = focus.change();
    final width = max(anchor.width, 180.0);
    return Positioned(
      left: (anchor.center.dx - width / 2)
          .clamp(8.0, max(8.0, size.width - width - 8))
          .toDouble(),
      top: (anchor.center.dy - 24)
          .clamp(8.0, max(8.0, size.height - 56))
          .toDouble(),
      width: width,
      child: CallbackShortcuts(
        bindings: {const SingleActivator(.escape): finish},
        child: Material(
          color: scheme.surface,
          elevation: 3,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: scheme.primary, width: 2),
          ),
          child: _DiagramField(
            key: ValueKey((focus.node, focus.other)),
            controller: diagramFocus.draft!.text,
            hint: focus.other == null ? 'Name' : 'z. B. 1, n oder (0,n)',
            onFocus: () => _opening = false,
            onChanged: _onTyped,
            onDone: finish,
          ),
        ),
      ),
    );
  }

  Widget _buildBar(
    BuildContext context,
    DiagramFocus focus,
    DiagramRenderer diagram,
    DiagramBox? box,
    DiagramLine? line,
    Rect anchor,
    Size size,
  ) {
    const height = 48.0;
    Widget button(IconData icon, String tooltip, VoidCallback onPressed) =>
        IconButton(
          icon: PhosphorIcon(icon),
          tooltip: tooltip,
          onPressed: onPressed,
        );
    final buttons = <Widget>[];
    if (focus.connect) {
      buttons.addAll([
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 12),
          child: Text('Tippe auf das andere Zeichen'),
        ),
        button(
          PhosphorIconsLight.x,
          'Abbrechen',
          () => diagramFocus.value = focus.change(),
        ),
      ]);
    } else if (line != null) {
      for (final text in const ['1', 'n', 'm']) {
        buttons.add(
          IconButton(
            tooltip: 'Kardinalität $text',
            isSelected: line.edge.text == text,
            icon: Text(text, style: const TextStyle(fontSize: 18)),
            onPressed: () => unawaited(
              _apply(
                focus.diagram,
                (content) => content.updateEdge(
                  focus.node,
                  focus.other!,
                  (edge) => edge.copyWith(text: edge.text == text ? '' : text),
                ),
              ),
            ),
          ),
        );
      }
      buttons.addAll([
        button(
          PhosphorIconsLight.textT,
          'Eigene Angabe, etwa (0,n)',
          () => diagramFocus.value = focus.change(edit: true),
        ),
        IconButton(
          tooltip: 'Doppelte Linie: Alle nehmen teil',
          isSelected: line.edge.total,
          icon: const PhosphorIcon(PhosphorIconsLight.equals),
          onPressed: () => unawaited(
            _apply(
              focus.diagram,
              (content) => content.updateEdge(
                focus.node,
                focus.other!,
                (edge) => edge.copyWith(total: !edge.total),
              ),
            ),
          ),
        ),
        button(
          PhosphorIconsLight.trash,
          'Verbindung löschen',
          () => _remove(focus),
        ),
      ]);
    } else if (box != null) {
      final shape = box.node.shape;
      for (final (next, name) in [
        (DiagramShape.attribute, 'Attribut anhängen'),
        if (shape.isEntity) (DiagramShape.relationship, 'Beziehung anhängen'),
        if (shape.isRelationship || shape == .generalization)
          (DiagramShape.entity, 'Entität anhängen'),
      ]) {
        buttons.add(
          IconButton(
            tooltip: name,
            icon: DiagramSymbol(next),
            onPressed: () => _attach(diagram, focus, next),
          ),
        );
      }
      buttons.addAll([
        button(
          PhosphorIconsLight.lineSegment,
          'Verbinden',
          () => diagramFocus.value = focus.change(connect: true),
        ),
        button(
          PhosphorIconsLight.textT,
          'Text ändern',
          () => diagramFocus.value = focus.change(edit: true),
        ),
        MenuAnchor(
          menuChildren: [
            for (final value in DiagramShape.values)
              MenuItemButton(
                leadingIcon: DiagramSymbol(value),
                trailingIcon: value == shape
                    ? const PhosphorIcon(PhosphorIconsLight.check)
                    : null,
                onPressed: () => unawaited(
                  _apply(
                    focus.diagram,
                    (content) => content.update(
                      focus.node,
                      (node) => node.copyWith(shape: value),
                    ),
                  ),
                ),
                child: Text(diagramShapeName(value)),
              ),
            const Divider(),
            MenuItemButton(
              leadingIcon: const PhosphorIcon(PhosphorIconsLight.copy),
              onPressed: () => unawaited(
                Clipboard.setData(
                  ClipboardData(text: diagram.element.content.toOutline()),
                ),
              ),
              child: const Text('Als Liste kopieren'),
            ),
          ],
          builder: (context, menu, _) => IconButton(
            tooltip: 'Anderes Zeichen und mehr',
            icon: const PhosphorIcon(PhosphorIconsLight.dotsThreeVertical),
            onPressed: () => menu.isOpen ? menu.close() : menu.open(),
          ),
        ),
        button(PhosphorIconsLight.trash, 'Löschen', () => _remove(focus)),
      ]);
    }
    final width = min(
      size.width - 16,
      focus.connect ? 300.0 : buttons.length * 44.0 + 12,
    );
    final above = anchor.top - height - 14;
    final top = above >= 72 ? above : anchor.bottom + 14;
    return Positioned(
      left: (anchor.center.dx - width / 2)
          .clamp(8.0, max(8.0, size.width - width - 8))
          .toDouble(),
      top: top.clamp(8.0, max(8.0, size.height - height - 8)).toDouble(),
      width: width,
      height: height,
      // Taps between the buttons must not reach the page.
      child: Listener(
        behavior: HitTestBehavior.opaque,
        child: GlassCard(
          elevation: 4,
          margin: EdgeInsets.zero,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(children: buttons),
          ),
        ),
      ),
    );
  }
}

/// Every symbol gets a field of its own, so that the system keyboard never
/// stays with one that is already gone.
class _DiagramField extends StatefulWidget {
  final TextEditingController controller;
  final String hint;
  final VoidCallback onFocus, onChanged, onDone;

  const _DiagramField({
    super.key,
    required this.controller,
    required this.hint,
    required this.onFocus,
    required this.onChanged,
    required this.onDone,
  });

  @override
  State<_DiagramField> createState() => _DiagramFieldState();
}

class _DiagramFieldState extends State<_DiagramField> {
  final _focus = FocusNode(debugLabel: 'ER-Modell Text');

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (_focus.hasFocus) widget.onFocus();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: widget.controller,
    focusNode: _focus,
    selectAllOnFocus: false,
    textInputAction: TextInputAction.done,
    textAlign: TextAlign.center,
    onChanged: (_) => widget.onChanged(),
    onSubmitted: (_) => widget.onDone(),
    decoration: InputDecoration(
      isDense: true,
      border: InputBorder.none,
      enabledBorder: InputBorder.none,
      focusedBorder: InputBorder.none,
      hintText: widget.hint,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    ),
  );
}

class _OutlinePainter extends CustomPainter {
  final DiagramShape shape;
  final Color color;
  const _OutlinePainter(this.shape, this.color);

  @override
  void paint(Canvas canvas, Size size) => canvas.drawPath(
    diagramOutline(shape, (Offset.zero & size).inflate(3)),
    Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 3,
  );

  @override
  bool shouldRepaint(_OutlinePainter old) =>
      old.shape != shape || old.color != color;
}

/// The symbol at its new place with the lines that follow it.
class _DragPainter extends CustomPainter {
  final DiagramRenderer diagram;
  final CameraTransform transform;
  final String node;
  final Offset moved;
  final Color color;

  const _DragPainter(
    this.diagram,
    this.transform,
    this.node,
    this.moved,
    this.color,
  );

  @override
  void paint(Canvas canvas, Size size) {
    final content = diagram.element.content.update(
      node,
      (node) =>
          node.copyWith(center: (node.center.toOffset() + moved).toPoint()),
    );
    final near = {node, ...content.neighbours(node)};
    final plan = DiagramPlan(
      DiagramContent(
        nodes: [
          for (final node in content.nodes)
            if (near.contains(node.id)) node,
        ],
        edges: [
          for (final edge in content.edges)
            if (edge.from == node || edge.to == node) edge,
        ],
      ),
      color,
    );
    final center = diagram.rect.center;
    final origin = transform.globalToLocal(center);
    canvas
      ..save()
      ..translate(origin.dx, origin.dy)
      ..rotate(diagram.rotation * pi / 180 + transform.rotation)
      ..scale(transform.size)
      ..translate(
        diagram.element.position.x - center.dx,
        diagram.element.position.y - center.dy,
      )
      ..scale(diagram.element.scale);
    plan.paint(canvas);
    canvas.restore();
    plan.dispose();
  }

  @override
  bool shouldRepaint(_DragPainter old) => true;
}

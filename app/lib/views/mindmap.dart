import 'dart:async';
import 'dart:math';

import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly/bloc/element_queue.dart';
import 'package:butterfly/cubits/transform.dart';
import 'package:butterfly/handlers/handler.dart';
import 'package:butterfly/models/viewport.dart';
import 'package:butterfly/renderers/mindmap_layout.dart';
import 'package:butterfly/renderers/renderer.dart';
import 'package:butterfly/widgets/early_keys.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_leap/material_leap.dart';
import 'package:material_ui/material_ui.dart';
import 'package:butterfly/widgets/symbol.dart';

/// The thought that is being worked on.
@immutable
class MindmapFocus {
  final String map, node;

  /// Whether its text should open for typing.
  final bool edit;

  const MindmapFocus(this.map, this.node, {this.edit = false});

  @override
  bool operator ==(Object other) =>
      other is MindmapFocus &&
      other.map == map &&
      other.node == node &&
      other.edit == edit;

  @override
  int get hashCode => Object.hash(map, node, edit);
}

class MindmapFocusNotifier extends ValueNotifier<MindmapFocus?> {
  MindmapFocusNotifier() : super(null);

  /// The pointer that ended the work on a map. It must do nothing else.
  int? dismissedBy;

  /// What is being typed. It outlives the layer, which may be built anew
  /// at any moment, for example after saving.
  ({String node, TextEditingController text})? draft;
}

final mindmapFocus = MindmapFocusNotifier();

/// Where a dragged branch would go: below another thought, or to another
/// place next to its neighbours.
({String parent, int? index, bool? left})? findMindmapDrop(
  MindmapPlan plan,
  String dragged,
  Offset pointer,
) {
  final box = plan.boxes[dragged];
  final parent = box?.parent;
  if (box == null || parent == null) return null;
  for (final target in plan.boxes.values) {
    if (box.node.find(target.node.id) != null) continue;
    if (target.rect.inflate(6).contains(pointer)) {
      if (target == parent) return null;
      return (parent: target.node.id, index: null, left: null);
    }
  }
  final both = plan.direction == MindmapLayout.both && parent.depth == 0;
  final left = both ? pointer.dx < parent.center.dx : null;
  final down = plan.direction == MindmapLayout.down;
  final siblings = parent.node.children;
  var index = 0;
  for (final (i, sibling) in siblings.indexed) {
    final other = plan.boxes[sibling.id];
    if (other == null || sibling.id == dragged) continue;
    if (both && sibling.left != left) continue;
    final before = down
        ? other.center.dx < pointer.dx
        : other.center.dy < pointer.dy;
    if (before) index = i + 1;
  }
  return (parent: parent.node.id, index: index, left: left);
}

/// A key that was pressed, and the letter it types.
typedef _Key = ({LogicalKeyboardKey key, String? letter});

/// Everything that can be done with a map directly on the page: choosing,
/// typing, dragging and the small bar next to a thought.
class MindmapLayer extends StatefulWidget {
  final CameraViewport viewport;
  final Handler handler;
  final bool penOnly;

  const MindmapLayer({
    super.key,
    required this.viewport,
    required this.handler,
    this.penOnly = false,
  });

  @override
  State<MindmapLayer> createState() => _MindmapLayerState();
}

class _MindmapLayerState extends State<MindmapLayer> {
  /// Each thought is typed into a controller of its own. The system may still
  /// report the last letter of the previous one.
  TextEditingController _text = TextEditingController();
  final _nodeFocus = FocusNode(debugLabel: 'Mindmap');

  /// The thought whose text is open.
  MindmapFocus? _editing;

  /// The field was asked for, but does not take the keys itself yet.
  bool _opening = false;

  /// The field has closed, but the thought does not take the keys yet.
  bool _closing = false;
  bool _adding = false;

  bool _finishing = false;

  /// The thought that was finished with Enter, until another key follows.
  MindmapFocus? _done;

  /// Keys for a thought that is still being made.
  final List<_Key> _ahead = [];
  Timer? _saving;

  ({String map, String node, Offset start, Offset now})? _drag;

  MindmapFocus? get _focus => mindmapFocus.value;

  @override
  void initState() {
    super.initState();
    mindmapFocus.addListener(_onFocus);
    FocusManager.instance.addEarlyKeyEventHandler(_onEarlyKey);
    if (_focus case final focus? when focus.edit) _openText(focus);
  }

  @override
  void dispose() {
    mindmapFocus.removeListener(_onFocus);
    FocusManager.instance.removeEarlyKeyEventHandler(_onEarlyKey);
    _saving?.cancel();
    _nodeFocus.dispose();
    super.dispose();
  }

  void _onFocus() {
    if (!mounted) return;
    final focus = _focus;
    final editing = _editing;
    if (focus == null || !focus.edit) _opening = false;
    _closing = editing != null && focus != null && !focus.edit;
    if (editing != null &&
        (focus == null || !focus.edit || focus.node != editing.node)) {
      _editing = null;
      mindmapFocus.draft = null;
      final element = _find(editing.map);
      final text = _text.text;
      if (element != null &&
          text.trim().isEmpty &&
          element.root.id == editing.node &&
          element.root.children.isEmpty) {
        // A map without a single word was opened by mistake.
        final bloc = context.read<DocumentBloc>();
        bloc.add(ElementsRemoved([editing.map], pageName: bloc.state.pageName));
        if (focus?.map == editing.map) {
          scheduleMicrotask(() => mindmapFocus.value = null);
        }
      } else {
        unawaited(
          _apply(editing.map, (root) => _withText(root, editing.node, text)),
        );
      }
    }
    if (focus != null && focus.edit && _editing == null) {
      _openText(focus);
    }
    setState(() {});
    if (focus != null && !focus.edit) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _focus == focus) {
          _nodeFocus.requestFocus();
          _closing = false;
        }
      });
    }
  }

  /// Fast typing must not wait for the screen: until the right field has the
  /// keys, they are taken care of here.
  KeyEventResult _onEarlyKey(KeyEvent event) {
    if (event is KeyUpEvent || !mounted || _focus == null) return .ignored;
    if (!_waits && !_opening && !_closing) return .ignored;
    final key = (key: event.logicalKey, letter: typedLetter(event));
    if (_waits) {
      if (!_isOwn(key)) return .ignored;
      _ahead.add(key);
      return .handled;
    }
    return _take(key);
  }

  /// A thought is being finished or made. The next keys belong to what comes
  /// after it.
  bool get _waits => _finishing || _adding;

  bool _isOwn(_Key key) =>
      key.letter != null ||
      key.key == .backspace ||
      key.key == .enter ||
      key.key == .numpadEnter ||
      key.key == .escape ||
      key.key == .tab;

  void _takeAhead() {
    while (mounted && !_waits && _ahead.isNotEmpty) {
      _take(_ahead.removeAt(0));
    }
  }

  KeyEventResult _take(_Key key) {
    final focus = _focus;
    if (focus == null) return .ignored;
    if (_editing == null) {
      return _command(
        key,
        focus,
        widget.viewport.visibleElements
            .whereType<MindmapRenderer>()
            .where((map) => map.element.id == focus.map)
            .firstOrNull,
      );
    }
    if (key.letter case final letter?) {
      typeInto(_text, letter);
      _onTyped();
    } else if (key.key == .backspace) {
      deleteFrom(_text);
    } else if (key.key == .tab) {
      unawaited(_add(focus, sibling: false));
    } else if (_isOwn(key)) {
      final done = MindmapFocus(focus.map, focus.node);
      if (key.key != .escape) _done = done;
      mindmapFocus.value = done;
    } else {
      return .ignored;
    }
    return .handled;
  }

  /// Keys arrive before the letters that the system still works on.
  Future<bool> _letters(MindmapFocus editing) async {
    String before;
    do {
      before = _text.text;
      await Future<void>.delayed(const Duration(milliseconds: 40));
    } while (mounted && _editing == editing && before != _text.text);
    return mounted && _editing == editing;
  }

  Future<void> _finish(MindmapFocus editing) async {
    if (_waits) return;
    _finishing = true;
    final open = await _letters(editing);
    _finishing = false;
    if (open) {
      mindmapFocus.value = _done = MindmapFocus(editing.map, editing.node);
    }
    _takeAhead();
  }

  void _openText(MindmapFocus focus) {
    _editing = focus;
    _opening = true;
    final draft = mindmapFocus.draft;
    if (draft != null && draft.node == focus.node) {
      _text = draft.text;
      return;
    }
    String now() => _find(focus.map)?.root.find(focus.node)?.text ?? '';
    final before = now(), text = _text = TextEditingController();
    void fill(String value) => text.value = TextEditingValue(
      text: value,
      selection: TextSelection(baseOffset: 0, extentOffset: value.length),
    );
    fill(before);
    mindmapFocus.draft = (node: focus.node, text: text);
    // What was typed there a moment ago may still be on its way.
    unawaited(
      _queue.settled.then((_) {
        if (!mounted ||
            mindmapFocus.draft?.text != text ||
            text.text != before) {
          return;
        }
        final value = now();
        if (value != before) fill(value);
      }),
    );
  }

  /// Keeps the text during a pause already, in case the app is closed.
  void _onTyped() {
    _saving?.cancel();
    _saving = Timer(const Duration(milliseconds: 700), () {
      final editing = _editing, text = _text.text.trim();
      if (!mounted || editing == null || _adding || text.isEmpty) return;
      unawaited(
        _apply(
          editing.map,
          (root) =>
              root.update(editing.node, (node) => node.copyWith(text: text)),
        ),
      );
    });
  }

  ElementQueue get _queue => ElementQueue.of(context.read<DocumentBloc>());

  MindmapElement? _find(String id) => _queue.find(id);

  /// Takes over what was typed. A new thought without text goes again.
  MindmapNode _withText(MindmapNode root, String id, String typed) {
    final text = typed.trim();
    final node = root.find(id);
    if (node == null || node.text == text) {
      return node != null && text.isEmpty && node.children.isEmpty
          ? root.remove(id)
          : root;
    }
    if (text.isEmpty && node.children.isEmpty && id != root.id) {
      return root.remove(id);
    }
    return root.update(id, (node) => node.copyWith(text: text));
  }

  /// Changes a map. One after the other, so that fast typing never works on
  /// an old version.
  Future<void> _apply(
    String id,
    MindmapNode Function(MindmapNode root) change, {
    MindmapElement Function(MindmapElement element)? also,
  }) => _queue.change<MindmapElement>(id, (element) {
    final changed = element.copyWith(root: change(element.root));
    return also == null ? changed : also(changed);
  });

  Future<void> _add(MindmapFocus at, {required bool sibling}) async {
    if (_adding) return;
    _adding = true;
    final id = createUniqueId();
    final editing = _editing;
    if (editing != null) {
      if (!await _letters(editing)) {
        _adding = false;
        _takeAhead();
        return;
      }
      _editing = null;
      _opening = false;
      mindmapFocus.draft = null;
    }
    final text = _text.text;
    String? stay;
    unawaited(
      _apply(at.map, (root) {
        if (editing != null) {
          final typed = _withText(root, editing.node, text);
          if (typed.find(at.node) == null) {
            // Nothing was typed, so there is nothing to add to either.
            stay = root.parentOf(at.node)?.id ?? root.id;
            return typed;
          }
          root = typed;
        }
        final parent = sibling ? root.parentOf(at.node) ?? root : null;
        final target = parent ?? root.find(at.node)!;
        final index = sibling
            ? target.children.indexWhere((e) => e.id == at.node) + 1
            : target.children.length;
        final beside = sibling ? root.find(at.node) : null;
        return root.insert(
          target.id,
          MindmapNode(
            id: id,
            left: target.id == root.id
                ? (beside != null && beside.id != root.id
                      ? beside.left
                      : root.lighterSideIsLeft)
                : false,
            color: target.id == root.id
                ? mindmapColors[_nextColor(root) % mindmapColors.length]
                : null,
          ),
          beside?.id == root.id ? null : index,
        );
      }).whenComplete(() {
        _adding = false;
        if (stay != null) _ahead.clear();
        mindmapFocus.value = stay != null
            ? MindmapFocus(at.map, stay!)
            : MindmapFocus(at.map, id, edit: true);
        _takeAhead();
      }),
    );
  }

  int _nextColor(MindmapNode root) {
    for (var i = 0; i < mindmapColors.length; i++) {
      if (root.children.every((e) => e.color != mindmapColors[i])) return i;
    }
    return root.children.length;
  }

  void _remove(MindmapFocus at) {
    final element = _find(at.map);
    if (element == null) return;
    if (at.node == element.root.id) {
      mindmapFocus.value = null;
      final bloc = context.read<DocumentBloc>();
      bloc.add(ElementsRemoved([at.map], pageName: bloc.state.pageName));
      return;
    }
    final parent = element.root.parentOf(at.node);
    unawaited(_apply(at.map, (root) => root.remove(at.node)));
    mindmapFocus.value = parent == null
        ? null
        : MindmapFocus(at.map, parent.id);
  }

  void _toggle(MindmapFocus at) => unawaited(
    _apply(
      at.map,
      (root) => root.update(
        at.node,
        (node) => node.children.isEmpty
            ? node
            : node.copyWith(collapsed: !node.collapsed),
      ),
    ),
  );

  KeyEventResult _onKey(
    KeyEvent event,
    MindmapFocus focus,
    MindmapRenderer map,
  ) {
    if (event is KeyUpEvent) return .ignored;
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isControlPressed ||
        keyboard.isMetaPressed ||
        keyboard.isAltPressed) {
      return .ignored;
    }
    return _command(
      (key: event.logicalKey, letter: typedLetter(event)),
      focus,
      map,
    );
  }

  KeyEventResult _command(
    _Key pressed,
    MindmapFocus focus,

    /// Missing for a moment while a new map is being drawn.
    MindmapRenderer? map,
  ) {
    final key = pressed.key;
    final done = _done, wasDone = done == focus;
    _done = null;
    if (key == .tab || key == .insert) {
      unawaited(_add(focus, sibling: false));
    } else if (key == .enter || key == .numpadEnter) {
      unawaited(_add(focus, sibling: true));
    } else if (key == .f2) {
      mindmapFocus.value = MindmapFocus(focus.map, focus.node, edit: true);
    } else if (key == .delete || key == .backspace) {
      _remove(focus);
    } else if (key == .escape) {
      mindmapFocus.value = null;
    } else if (key == .space) {
      _toggle(focus);
    } else if (key == .arrowLeft ||
        key == .arrowRight ||
        key == .arrowUp ||
        key == .arrowDown) {
      final direction = switch (key) {
        LogicalKeyboardKey.arrowLeft => const Offset(-1, 0),
        LogicalKeyboardKey.arrowRight => const Offset(1, 0),
        LogicalKeyboardKey.arrowUp => const Offset(0, -1),
        _ => const Offset(0, 1),
      };
      final from = map?.plan.boxes[focus.node]?.center;
      if (map == null || from == null) return .ignored;
      MindmapBox? best;
      var bestScore = double.infinity;
      for (final box in map.plan.boxes.values) {
        final arm = box.center - from;
        final along = arm.dx * direction.dx + arm.dy * direction.dy;
        if (along <= 1) continue;
        final across = (arm.dx * direction.dy - arm.dy * direction.dx).abs();
        final score = along + across * 2;
        if (score < bestScore) {
          bestScore = score;
          best = box;
        }
      }
      if (best != null) {
        mindmapFocus.value = MindmapFocus(focus.map, best.node.id);
      }
    } else if (pressed.letter != null && wasDone) {
      // Whoever types on after Enter wants the next thought, not to lose the
      // one just written.
      _ahead.insert(0, pressed);
      unawaited(_add(focus, sibling: true));
    } else if (pressed.letter case final letter?) {
      // The whole text is chosen, so the first letter replaces it.
      mindmapFocus.value = MindmapFocus(focus.map, focus.node, edit: true);
      typeInto(_text, letter);
    } else {
      // Shift alone comes before every capital letter.
      _done = done;
      return .ignored;
    }
    return .handled;
  }

  void _endDrag(MindmapRenderer map) {
    final drag = _drag;
    if (drag == null) return;
    setState(() => _drag = null);
    final transform = context.read<TransformCubit>().state;
    final from = transform.localToGlobal(drag.start);
    final to = transform.localToGlobal(drag.now);
    if (drag.node == map.element.root.id) {
      final delta = to - from;
      unawaited(
        _apply(
          drag.map,
          (root) => root,
          also: (element) => element.copyWith(
            position: Point(
              element.position.x + delta.dx,
              element.position.y + delta.dy,
            ),
          ),
        ),
      );
      return;
    }
    final drop = findMindmapDrop(map.plan, drag.node, _toMap(map, to));
    if (drop == null) return;
    unawaited(
      _apply(
        drag.map,
        (root) => root.move(drag.node, drop.parent, drop.index, drop.left),
      ),
    );
  }

  /// From the page into the coordinates of the plan.
  Offset _toMap(MindmapRenderer map, Offset point) {
    final center = map.rect.center;
    final turned = (point - center).rotate(
      Offset.zero,
      -map.rotation * pi / 180,
    );
    final local = center + Offset(turned.dx - turned.dy * map.shear, turned.dy);
    return (local - Offset(map.element.position.x, map.element.position.y)) /
        map.element.scale;
  }

  @override
  Widget build(BuildContext context) {
    final maps = widget.viewport.visibleElements
        .whereType<MindmapRenderer>()
        .where((e) => e.element.id != null)
        .toList();
    if (maps.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) =>
          BlocBuilder<TransformCubit, CameraTransform>(
            builder: (context, transform) =>
                _buildMaps(context, maps, transform, constraints.biggest),
          ),
    );
  }

  Widget _buildMaps(
    BuildContext context,
    List<MindmapRenderer> maps,
    CameraTransform transform,
    Size size,
  ) {
    final focus = _focus;
    final screen = (Offset.zero & size).inflate(40);
    Rect place(MindmapRenderer map, MindmapBox box) {
      final rect = map.boxRect(box);
      return Rect.fromCenter(
        center: transform.globalToLocal(map.transformPoint(rect.center)),
        width: rect.width * transform.size,
        height: rect.height * transform.size,
      );
    }

    final focused = focus == null
        ? null
        : maps.where((e) => e.element.id == focus.map).firstOrNull;
    final box = focused?.plan.boxes[focus!.node];
    final drag = _drag;
    return Stack(
      clipBehavior: Clip.hardEdge,
      children: [
        // Tapping beside the map ends the work on it.
        if (focus != null)
          Positioned.fill(
            child: Listener(
              behavior: HitTestBehavior.translucent,
              onPointerDown: (event) {
                mindmapFocus
                  ..dismissedBy = event.pointer
                  ..value = null;
              },
            ),
          ),
        if (drag != null)
          for (final map in maps)
            if (map.element.id == drag.map)
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _DragPainter(
                      map,
                      transform,
                      drag.node,
                      drag.now - drag.start,
                      drag.node == map.element.root.id
                          ? null
                          : findMindmapDrop(
                              map.plan,
                              drag.node,
                              _toMap(map, transform.localToGlobal(drag.now)),
                            )?.parent,
                    ),
                  ),
                ),
              ),
        for (final map in maps)
          for (final node in map.plan.boxes.values)
            if (place(map, node) case final rect when rect.overlaps(screen))
              Positioned.fromRect(
                key: ValueKey((map.element.id, node.node.id)),
                rect: rect,
                child: Transform.rotate(
                  angle: map.rotation * pi / 180 + transform.rotation,
                  child: _buildNode(context, map, node, transform),
                ),
              ),
        if (focus != null && focused != null && box != null && drag == null)
          _buildBar(context, focus, focused, box, place(focused, box), [
            for (final other in focused.plan.boxes.values)
              if (other != box) place(focused, other),
          ], size),
      ],
    );
  }

  Widget _buildNode(
    BuildContext context,
    MindmapRenderer map,
    MindmapBox box,
    CameraTransform transform,
  ) {
    final id = map.element.id!, node = box.node.id;
    final focus = _focus;
    final selected = focus?.map == id && focus?.node == node;
    final zoom = transform.size * map.element.scale;
    if (selected && _editing?.node == node) {
      return Focus(
        focusNode: _nodeFocus,
        // Without a word here the node keeps answering for the thought that
        // was chosen before, and the letters would end up there.
        onKeyEvent: (_, _) => .ignored,
        child: OverflowBox(
          minWidth: 0,
          minHeight: 0,
          maxWidth: double.infinity,
          maxHeight: double.infinity,
          child: _buildField(context, box, zoom),
        ),
      );
    }
    final radius = BorderRadius.circular(map.plan.radius(box).x * zoom);
    final active = widget.handler is MindmapHandler || focus?.map == id;
    // Pens keep writing across a map, only a finger chooses a thought.
    final touchable =
        active || widget.handler is GeneralHandHandler || widget.penOnly;
    if (!touchable) return const SizedBox.shrink();
    void select() {
      mindmapFocus.value = MindmapFocus(id, node, edit: active && selected);
    }

    Widget child = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        border: selected
            ? Border.all(
                color: Theme.of(context).colorScheme.primary,
                width: 3,
                strokeAlign: BorderSide.strokeAlignOutside,
              )
            : null,
      ),
    );
    if (selected) {
      child = Focus(
        focusNode: _nodeFocus,
        onKeyEvent: (_, event) => _onKey(event, focus!, map),
        child: child,
      );
    }
    void move(DragUpdateDetails details) {
      final drag = _drag;
      if (drag == null) return;
      setState(
        () => _drag = (
          map: drag.map,
          node: drag.node,
          start: drag.start,
          now:
              drag.now +
              details.delta.rotate(
                Offset.zero,
                map.rotation * pi / 180 + transform.rotation,
              ),
        ),
      );
    }

    return Semantics(
      button: true,
      label: box.node.text,
      child: GestureDetector(
        behavior: active ? HitTestBehavior.opaque : HitTestBehavior.translucent,
        supportedDevices: active || widget.handler is GeneralHandHandler
            ? null
            : const {PointerDeviceKind.touch},
        onTap: select,
        onPanStart: active
            ? (details) {
                final start = transform.globalToLocal(
                  map.transformPoint(map.boxRect(box).center),
                );
                mindmapFocus.value = MindmapFocus(id, node);
                setState(
                  () => _drag = (map: id, node: node, start: start, now: start),
                );
              }
            : null,
        onPanUpdate: active ? move : null,
        onPanEnd: active ? (_) => _endDrag(map) : null,
        onPanCancel: active ? () => setState(() => _drag = null) : null,
        child: child,
      ),
    );
  }

  Widget _buildField(BuildContext context, MindmapBox box, double zoom) {
    final focus = _editing!;
    // Typing stays readable, also when the map is seen from far away.
    final scale = max(zoom, 14 / mindmapFontSize(box.depth));
    final padding = mindmapPadding(box.depth) * scale;
    final scheme = Theme.of(context).colorScheme;
    void finish() => mindmapFocus.value = MindmapFocus(focus.map, focus.node);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(.tab): () =>
            unawaited(_add(focus, sibling: false)),
        const SingleActivator(.escape): finish,
        const SingleActivator(.enter): () => unawaited(_finish(focus)),
        const SingleActivator(.numpadEnter): () => unawaited(_finish(focus)),
      },
      child: IntrinsicWidth(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minWidth: max(box.size.width * scale, 140),
            minHeight: box.size.height * scale,
            maxWidth: max(360 * scale, 220),
          ),
          child: Material(
            color: scheme.surface,
            elevation: 3,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: scheme.primary, width: 2),
            ),
            child: _MindmapField(
              key: ValueKey(focus.node),
              onFocus: (value) {
                if (value) _opening = false;
              },
              builder: (focusNode) => TextField(
                controller: _text,
                focusNode: focusNode,
                selectAllOnFocus: false,
                maxLines: null,
                keyboardType: TextInputType.text,
                textInputAction: TextInputAction.done,
                textCapitalization: TextCapitalization.sentences,
                textAlign: TextAlign.center,
                onChanged: (_) => _onTyped(),
                onSubmitted: (_) => finish(),
                style: TextStyle(
                  color: scheme.onSurface,
                  fontSize: mindmapFontSize(box.depth) * scale,
                  height: 1.25,
                ),
                decoration: InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  hintText: box.depth == 0 ? 'Thema' : 'Gedanke',
                  contentPadding: padding,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Where the text field is, which grows with what is typed.
  Rect _fieldRect(
    BuildContext context,
    MindmapRenderer map,
    MindmapBox box,
    Rect rect,
  ) {
    final zoom = rect.width / box.size.width;
    final size = mindmapFontSize(box.depth);
    final scale = max(zoom, 14 / size);
    final text = TextPainter(
      text: TextSpan(
        text: _text.text,
        style: DefaultTextStyle.of(context).style
            .merge(TextStyle(fontSize: size * scale)),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final typed = text.width + mindmapPadding(box.depth).horizontal * scale;
    text.dispose();
    // In steps, so that the bar does not move with every letter.
    final width = max(
      max(rect.width, 140.0),
      (min(typed, max(360 * scale, 220)) / 40).ceil() * 40.0,
    );
    return Rect.fromCenter(
      center: rect.center,
      width: width,
      height: rect.height,
    );
  }

  Widget _buildBar(
    BuildContext context,
    MindmapFocus focus,
    MindmapRenderer map,
    MindmapBox box,
    Rect rect,
    List<Rect> others,
    Size size,
  ) {
    const height = 48.0;
    final root = box.depth == 0;
    final buttons = (root ? 3 : 6) + (box.node.children.isEmpty ? 0 : 1);
    final width = min(size.width - 16, buttons * 40.0 + 12);
    Offset position() => placeMindmapBar(
      own: _editing == null ? rect : _fieldRect(context, map, box, rect),
      others: others,
      bar: Size(width, height),
      screen: size,
      side: root || box.node.children.isNotEmpty ? 0 : box.side,
    );
    Widget button(IconData icon, String tooltip, VoidCallback onPressed) =>
        IconButton(
          icon: PhosphorIcon(icon),
          tooltip: tooltip,
          onPressed: onPressed,
        );
    return ValueListenableBuilder(
      valueListenable: _text,
      builder: (context, _, child) {
        final at = position();
        return AnimatedPositioned(
          key: ValueKey((focus.map, focus.node)),
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          left: at.dx,
          top: at.dy,
          width: width,
          height: height,
          child: child!,
        );
      },
      // Taps between the buttons must not reach the page.
      child: Listener(
        behavior: HitTestBehavior.opaque,
        child: Material(
          elevation: 4,
          borderRadius: BorderRadius.circular(height / 2),
          color: Theme.of(context).colorScheme.surfaceContainerHigh,
          clipBehavior: Clip.antiAlias,
          child: SideFade(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Row(
                children: [
                  button(
                    PhosphorIconsLight.arrowElbowDownRight,
                    'Unterpunkt (Tab)',
                    () => unawaited(_add(focus, sibling: false)),
                  ),
                  if (!root)
                    button(
                      PhosphorIconsLight.plus,
                      'Punkt daneben (Eingabe)',
                      () => unawaited(_add(focus, sibling: true)),
                    ),
                  button(
                    PhosphorIconsLight.textT,
                    'Text ändern',
                    () => mindmapFocus.value = MindmapFocus(
                      focus.map,
                      focus.node,
                      edit: true,
                    ),
                  ),
                  if (!root)
                    MenuAnchor(
                      menuChildren: [
                        Padding(
                          padding: const EdgeInsets.all(8),
                          child: Wrap(
                            spacing: 4,
                            children: [
                              for (final color in mindmapColors)
                                IconButton(
                                  icon: PhosphorIcon(
                                    PhosphorIconsFill.circle,
                                    color: color.toColor(),
                                  ),
                                  onPressed: () => unawaited(
                                    _apply(
                                      focus.map,
                                      (root) => root.update(
                                        focus.node,
                                        (node) => node.copyWith(color: color),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                      builder: (context, menu, _) => IconButton(
                        icon: PhosphorIcon(
                          PhosphorIconsFill.circle,
                          color: box.color,
                        ),
                        tooltip: 'Farbe',
                        onPressed: () =>
                            menu.isOpen ? menu.close() : menu.open(),
                      ),
                    ),
                  if (box.node.children.isNotEmpty)
                    button(
                      box.node.collapsed
                          ? PhosphorIconsLight.arrowsOutSimple
                          : PhosphorIconsLight.arrowsInSimple,
                      box.node.collapsed ? 'Aufklappen' : 'Zuklappen',
                      () => _toggle(focus),
                    ),
                  if (!root)
                    button(
                      PhosphorIconsLight.trash,
                      'Zweig löschen',
                      () => _remove(focus),
                    ),
                  MenuAnchor(
                    menuChildren: [
                      for (final (layout, name, icon) in const [
                        (
                          MindmapLayout.both,
                          'Nach beiden Seiten',
                          PhosphorIconsLight.arrowsHorizontal,
                        ),
                        (
                          MindmapLayout.right,
                          'Nach rechts',
                          PhosphorIconsLight.arrowRight,
                        ),
                        (
                          MindmapLayout.down,
                          'Nach unten',
                          PhosphorIconsLight.arrowDown,
                        ),
                      ])
                        MenuItemButton(
                          leadingIcon: PhosphorIcon(icon),
                          trailingIcon: map.element.layout == layout
                              ? const PhosphorIcon(PhosphorIconsLight.check)
                              : null,
                          onPressed: () => unawaited(
                            _apply(
                              focus.map,
                              (root) => root,
                              also: (element) =>
                                  element.copyWith(layout: layout),
                            ),
                          ),
                          child: Text(name),
                        ),
                      const Divider(),
                      MenuItemButton(
                        leadingIcon: const PhosphorIcon(
                          PhosphorIconsLight.copy,
                        ),
                        onPressed: () => unawaited(
                          Clipboard.setData(
                            ClipboardData(text: map.element.root.toOutline()),
                          ),
                        ),
                        child: const Text('Als Liste kopieren'),
                      ),
                      MenuItemButton(
                        leadingIcon: const PhosphorIcon(
                          PhosphorIconsLight.trash,
                        ),
                        onPressed: () => _remove(
                          MindmapFocus(focus.map, map.element.root.id),
                        ),
                        child: const Text('Ganze Mindmap löschen'),
                      ),
                    ],
                    builder: (context, menu, _) => IconButton(
                      icon: const PhosphorIcon(
                        PhosphorIconsLight.dotsThreeVertical,
                      ),
                      tooltip: 'Anordnung und mehr',
                      onPressed: () => menu.isOpen ? menu.close() : menu.open(),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Finds the place for the bar of a thought where it covers the fewest others.
///
/// Beside a thought without children there is room, on the [side] where the
/// map grows to. With 0 only above and below are possible.
@visibleForTesting
Offset placeMindmapBar({
  required Rect own,
  required List<Rect> others,
  required Size bar,
  required Size screen,
  required int side,
}) {
  const gap = 14.0, edge = 8.0, topBar = 72.0;
  final middle = (own.center.dx - bar.width / 2)
      .clamp(edge, max(edge, screen.width - bar.width - edge))
      .toDouble();
  final places = [
    if (side != 0)
      Offset(
        side > 0 ? own.right + gap : own.left - gap - bar.width,
        own.center.dy - bar.height / 2,
      ),
    Offset(middle, own.top - gap - bar.height),
    Offset(middle, own.bottom + gap),
    // Moved aside, if a neighbour lies there.
    for (final left in [own.left, own.right - bar.width])
      for (final top in [own.top - gap - bar.height, own.bottom + gap])
        Offset(
          left
              .clamp(edge, max(edge, screen.width - bar.width - edge))
              .toDouble(),
          top,
        ),
  ];
  Offset? best;
  var least = double.infinity;
  for (final place in places) {
    if (place.dx < edge ||
        place.dx + bar.width > screen.width - edge ||
        place.dy < topBar ||
        place.dy + bar.height > screen.height - edge) {
      continue;
    }
    final rect = place & bar;
    var covered = 0.0;
    for (final other in others) {
      if (!rect.overlaps(other)) continue;
      final both = rect.intersect(other);
      covered += both.width * both.height;
    }
    if (covered < least) {
      least = covered;
      best = place;
    }
  }
  return best ??
      Offset(
        middle,
        (own.bottom + gap)
            .clamp(edge, max(edge, screen.height - bar.height - edge))
            .toDouble(),
      );
}

/// Every thought gets a field of its own. If fields shared their focus, the
/// system keyboard would stay with the one that is already gone.
class _MindmapField extends StatefulWidget {
  final ValueChanged<bool> onFocus;
  final Widget Function(FocusNode focusNode) builder;

  const _MindmapField({
    super.key,
    required this.onFocus,
    required this.builder,
  });

  @override
  State<_MindmapField> createState() => _MindmapFieldState();
}

class _MindmapFieldState extends State<_MindmapField> {
  final _focus = FocusNode(debugLabel: 'Mindmap Text');

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => widget.onFocus(_focus.hasFocus));
    // Autofocus does not help here, because something else, like the title
    // of the notebook, may have the focus.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    widget.onFocus(false);
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(_focus);
}

/// The dragged branch below the finger, and where it would go.
class _DragPainter extends CustomPainter {
  final MindmapRenderer map;
  final CameraTransform transform;
  final String node;
  final Offset offset;
  final String? target;

  const _DragPainter(
    this.map,
    this.transform,
    this.node,
    this.offset,
    this.target,
  );

  @override
  void paint(Canvas canvas, Size size) {
    void toMap() {
      final center = map.rect.center;
      final origin = transform.globalToLocal(center);
      canvas
        ..translate(origin.dx, origin.dy)
        ..rotate(map.rotation * pi / 180 + transform.rotation)
        ..scale(transform.size)
        ..translate(
          map.element.position.x - center.dx,
          map.element.position.y - center.dy,
        )
        ..scale(map.element.scale);
    }

    final box = map.plan.boxes[target];
    if (box != null) {
      canvas.save();
      toMap();
      canvas.drawRRect(
        RRect.fromRectAndRadius(box.rect.inflate(6), map.plan.radius(box)),
        Paint()
          ..color = box.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4,
      );
      canvas.restore();
    }
    canvas
      ..saveLayer(Offset.zero & size, Paint()..color = const Color(0xB0000000))
      ..translate(offset.dx, offset.dy);
    toMap();
    map.plan.paint(canvas, branch: node == map.element.root.id ? null : node);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_DragPainter old) => true;
}

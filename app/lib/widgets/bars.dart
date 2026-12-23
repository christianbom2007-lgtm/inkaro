import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/models/kit.dart';
import 'package:butterfly/widgets/look.dart';
import 'package:butterfly/widgets/motion.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:butterfly/widgets/symbol.dart';

/// Where on the screen something is being written right now. It turns null
/// shortly after the pen left the page, so that the bars do not flicker
/// between two letters.
class WritingSpot extends ValueNotifier<Offset?> {
  WritingSpot() : super(null);

  static final now = WritingSpot();

  static const pause = Duration(milliseconds: 700);
  Timer? _rest;

  void write(Offset position) {
    _rest?.cancel();
    _rest = null;
    value = position;
  }

  void lift() {
    if (value == null) return;
    _rest?.cancel();
    _rest = Timer(pause, () => value = null);
  }

  void stop() {
    _rest?.cancel();
    _rest = null;
    // The page is just being taken apart, and nobody may rebuild meanwhile.
    if (value != null) scheduleMicrotask(() => value = null);
  }
}

/// A bar that makes room for the pen in the way the person chose.
class YieldsToPen extends StatefulWidget {
  final Widget child;
  const YieldsToPen({super.key, required this.child});

  @override
  State<YieldsToPen> createState() => _YieldsToPenState();
}

class _YieldsToPenState extends State<YieldsToPen> {
  WhileWriting _way = WhileWriting.stay;
  bool _away = false, _lifted = false;
  final _picture = GlobalKey();

  /// Only a trace stays where the bar was taken away.
  void lift(bool lifted) {
    if (mounted) setState(() => _lifted = lifted);
  }

  ui.Image? takePicture(double ratio) {
    final box = _picture.currentContext?.findRenderObject();
    return box is RenderRepaintBoundary && box.attached && box.hasSize
        ? box.toImageSync(pixelRatio: ratio)
        : null;
  }

  /// How near the pen may come before a bar steps aside.
  static const _near = 56.0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final way = Look.of(context)?.kit.writing ?? WhileWriting.stay;
    if (way == _way) return;
    WritingSpot.now.removeListener(_check);
    _way = way;
    _away = false;
    if (way != WhileWriting.stay) WritingSpot.now.addListener(_check);
  }

  @override
  void dispose() {
    WritingSpot.now.removeListener(_check);
    super.dispose();
  }

  void _check() {
    final spot = WritingSpot.now.value;
    var away = spot != null;
    if (spot != null && _way == WhileWriting.dodge) {
      final box = context.findRenderObject();
      away =
          box is RenderBox &&
          box.hasSize &&
          (box.localToGlobal(Offset.zero) & box.size)
              .inflate(_near)
              .contains(spot);
    }
    if (away != _away) setState(() => _away = away);
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: _away,
    child: AnimatedOpacity(
      opacity: _lifted
          ? .2
          : !_away
          ? 1
          : switch (_way) {
              WhileWriting.stay => 1,
              WhileWriting.pale => .3,
              WhileWriting.dodge => .12,
              WhileWriting.hide => 0,
            },
      duration: motion(context, _away ? 140 : 240),
      curve: Curves.easeOut,
      child: RepaintBoundary(key: _picture, child: widget.child),
    ),
  );
}

/// The handle of the tool bar: dragging moves the whole bar, a tap folds it.
class BarHandle extends StatefulWidget {
  final Axis direction;
  final Widget child;

  /// What happens with the new middle of the bar. Without it, this is the
  /// tool bar, which also comes to rest at the edges.
  final void Function(Offset middle, Size screen)? onDrop;
  final bool edges;
  const BarHandle({
    super.key,
    required this.direction,
    required this.child,
    this.onDrop,
    this.edges = true,
  });

  @override
  State<BarHandle> createState() => _BarHandleState();
}

class _BarHandleState extends State<BarHandle> {
  /// One of its own for every time it is taken, because the last one may still
  /// be landing.
  GlobalKey<_CarriedBarState> _carry = GlobalKey();
  OverlayEntry? _entry;
  _YieldsToPenState? _bar;
  BarEdge? _edge;
  Offset? _at;

  /// From the finger to the middle of the bar.
  Offset _middle = Offset.zero;

  @override
  void dispose() {
    _entry?.remove();
    super.dispose();
  }

  bool get _locked =>
      context.select<SettingsCubit, bool>((cubit) => cubit.state.kit.locked);

  RenderBox get _screen =>
      Overlay.of(context).context.findRenderObject()! as RenderBox;

  void _start(DragStartDetails details) {
    _entry?.remove();
    final screen = _screen;
    final at = _at = screen.globalToLocal(details.globalPosition);
    final bar = _bar = context.findAncestorStateOfType<_YieldsToPenState>();
    final own = (bar?.context ?? context).findRenderObject()! as RenderBox;
    final from =
        screen.globalToLocal(own.localToGlobal(Offset.zero)) & own.size;
    _middle = from.center - at;
    _edge = widget.edges ? edgeAt(at, screen.size) : null;
    final picture = bar?.takePicture(MediaQuery.devicePixelRatioOf(context));
    final settings = context.read<SettingsCubit>().state;
    final carry = _carry = GlobalKey();
    // Asked for now: when the bar has found its new place, this handle may be
    // gone while the picture still glides there.
    final colors = ColorScheme.of(context);
    final still = motion(context, 1) == Duration.zero;
    final entry = _entry = OverlayEntry(
      builder: (_) => IgnorePointer(
        child: _CarriedBar(
          key: carry,
          from: from,
          at: at,
          edges: widget.edges,
          picture: picture,
          radius: settings.kit.radius,
          inset: settings.kit.inset,
          colors: colors,
          still: still,
        ),
      ),
    );
    Overlay.of(context).insert(entry);
    bar?.lift(true);
    HapticFeedback.selectionClick();
  }

  void _move(DragUpdateDetails details) {
    final at = _at = _screen.globalToLocal(details.globalPosition);
    final edge = widget.edges ? edgeAt(at, _screen.size) : null;
    if (edge != _edge) {
      _edge = edge;
      HapticFeedback.selectionClick();
    }
    _carry.currentState?.move(at);
  }

  void _end({bool drop = true}) {
    final at = _at, entry = _entry;
    _at = _entry = null;
    _bar?.lift(false);
    _bar = null;
    if (entry != null) {
      final state = _carry.currentState;
      state == null ? entry.remove() : state.land(drop, entry.remove);
    }
    if (at == null || !drop) return;
    if (widget.onDrop case final onDrop?) {
      onDrop(at + _middle, _screen.size);
      return;
    }
    dropBar(context.read<SettingsCubit>(), at, _screen.size, middle: _middle);
  }

  @override
  Widget build(BuildContext context) => _locked
      ? widget.child
      : Semantics(
          button: true,
          label: 'Leiste verschieben',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            dragStartBehavior: .down,
            onPanStart: _start,
            onPanUpdate: _move,
            onPanEnd: (_) => _end(),
            onPanCancel: () => _end(drop: false),
            child: MouseRegion(
              cursor: SystemMouseCursors.grab,
              child: widget.child,
            ),
          ),
        );
}

/// Puts the tool bar where it was let go.
Future<void> dropBar(
  SettingsCubit cubit,
  Offset at,
  Size size, {
  Offset middle = Offset.zero,
}) {
  final edge = edgeAt(at, size);
  final upright = cubit.state.toolbarAxis == Axis.vertical;
  return cubit.changeKit(
    (kit) => kit.copyWith(
      place: () => edge == null
          ? (
              ((at + middle).dx / size.width).clamp(0, 1),
              ((at + middle).dy / size.height).clamp(0, 1),
            )
          : null,
      upright: upright,
      align: () => edge == null ? null : alignAt(edge, at, size),
    ),
    position: switch (edge) {
      BarEdge.top => cubit.state.toolbarRows > 1 ? .top : .inline,
      BarEdge.bottom => .bottom,
      BarEdge.left => .left,
      BarEdge.right => .right,
      null => null,
    },
  );
}

/// The bar in the hand of the person, and the outline of where it will rest.
class _CarriedBar extends StatefulWidget {
  final Rect from;
  final Offset at;
  final bool edges, still;
  final ui.Image? picture;
  final double radius, inset;
  final ColorScheme colors;
  const _CarriedBar({
    super.key,
    required this.from,
    required this.at,
    required this.edges,
    required this.still,
    required this.picture,
    required this.radius,
    required this.inset,
    required this.colors,
  });

  @override
  State<_CarriedBar> createState() => _CarriedBarState();
}

class _CarriedBarState extends State<_CarriedBar>
    with SingleTickerProviderStateMixin {
  late final _ticker = createTicker(_tick);
  final _frame = ValueNotifier(0);
  late Offset _at = widget.at;
  late final Offset _middle = widget.from.center - widget.at;

  /// What is drawn right now. Both run after what they should be.
  late Offset _hand = widget.from.center;
  late Rect _ghost = widget.from;
  double _lift = 0, _lean = 0, _fade = 1;
  Duration _last = Duration.zero;
  VoidCallback? _done;
  bool _dropped = false;

  @override
  void initState() {
    super.initState();
    _ticker.start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _frame.dispose();
    widget.picture?.dispose();
    super.dispose();
  }

  void move(Offset at) => _at = at;

  /// Glides to where it belongs and makes room for the real bar.
  void land(bool dropped, VoidCallback done) {
    _dropped = dropped;
    _done = done;
    if (widget.still) done();
  }

  BarEdge? get _edge =>
      widget.edges ? edgeAt(_at, context.size ?? Size.zero) : null;

  Rect _target(Size size) {
    if (_done != null && !_dropped) return widget.from;
    final long = widget.from.longestSide, thick = widget.from.shortestSide;
    final gap = widget.inset + thick / 2;
    final flat = min(long, size.width - 2 * widget.inset);
    final tall = min(long, size.height - 2 * widget.inset - 60);
    Rect box(Offset middle, double width, double height) => Rect.fromCenter(
      center: Offset(
        middle.dx.clamp(width / 2, max(width / 2, size.width - width / 2)),
        middle.dy.clamp(height / 2, max(height / 2, size.height - height / 2)),
      ),
      width: width,
      height: height,
    );
    final edge = _edge;
    final part = edge == null ? .5 : alignAt(edge, _at, size).part;
    double along(double from, double to, double length) =>
        from + length / 2 + max(0, to - from - length) * part;
    final wide = widget.inset, below = size.height - widget.inset;
    return switch (edge) {
      // Above, the bar stands beside the title.
      .top => box(
        Offset(along(min(520, size.width * .4), size.width - 130, flat), gap),
        flat,
        thick,
      ),
      .bottom => box(
        Offset(along(wide, size.width - wide, flat), size.height - gap),
        flat,
        thick,
      ),
      .left => box(Offset(gap, along(68, below, tall)), thick, tall),
      .right => box(
        Offset(size.width - gap, along(68, below, tall)),
        thick,
        tall,
      ),
      null => box(_at + _middle, widget.from.width, widget.from.height),
    };
  }

  void _tick(Duration now) {
    final size = context.size;
    if (size == null) return;
    final step = ((now - _last).inMicroseconds / 1e6).clamp(0.0, .05);
    _last = now;
    double near(double speed) => widget.still ? 1 : 1 - exp(-speed * step);
    final target = _target(size);
    _ghost = Rect.lerp(_ghost, target, near(16))!;
    final landing = _done != null;
    // An edge pulls a little, so that it is felt before the bar is let go.
    final held = _edge == null
        ? _at + _middle
        : Offset.lerp(_at + _middle, target.center, .3)!;
    final before = _hand;
    _hand = Offset.lerp(_hand, landing ? target.center : held, near(26))!;
    final speed = step == 0 ? 0.0 : (_hand.dx - before.dx) / step;
    _lean += ((speed / 9000).clamp(-.09, .09) - _lean) * near(12);
    _lift += ((landing ? 0 : 1) - _lift) * near(18);
    if (landing) {
      _fade -= step / .22;
      if (_fade <= 0) {
        _ticker.stop();
        final done = _done;
        // Not while the frame is still being made.
        WidgetsBinding.instance.addPostFrameCallback((_) => done?.call());
        WidgetsBinding.instance.ensureVisualUpdate();
        return;
      }
    }
    _frame.value++;
  }

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.infinite, painter: _CarriedPainter(this, _frame));
}

class _CarriedPainter extends CustomPainter {
  final _CarriedBarState bar;
  _CarriedPainter(this.bar, Listenable frame) : super(repaint: frame);

  @override
  void paint(Canvas canvas, Size size) {
    final colors = bar.widget.colors, fade = bar._fade;
    final radius = Radius.circular(bar.widget.radius);
    final edge = bar._edge;
    if (bar.widget.edges && bar._done == null) {
      // A quiet mark at every edge that takes the bar.
      for (final (e, part) in [
        for (final e in BarEdge.values)
          for (final part in BarAlign.values) (e, part),
      ]) {
        if (e == edge && part == alignAt(e, bar._at, size)) continue;
        final at = switch (part) {
          .start => .16,
          .middle => .5,
          .end => .84,
        };
        final middle = switch (e) {
          .top => Offset(size.width * at, 8),
          .bottom => Offset(size.width * at, size.height - 8),
          .left => Offset(8, size.height * at),
          .right => Offset(size.width - 8, size.height * at),
        };
        final flat = e == .top || e == .bottom;
        final long = 40 + 40 * bar._lift;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: middle,
              width: flat ? long : 5,
              height: flat ? 5 : long,
            ),
            const Radius.circular(3),
          ),
          Paint()..color = colors.primary.withValues(alpha: .55 * bar._lift),
        );
      }
    }
    if (edge != null || bar._done != null) {
      final box = RRect.fromRectAndRadius(bar._ghost, radius);
      canvas
        ..drawRRect(
          box,
          Paint()..color = colors.primary.withValues(alpha: .16 * fade),
        )
        ..drawRRect(
          box.deflate(.75),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5
            ..color = colors.primary.withValues(alpha: .8 * fade),
        );
    }
    final own = bar.widget.from.size;
    final rect = Rect.fromCenter(
      center: Offset.zero,
      width: own.width,
      height: own.height,
    );
    final box = RRect.fromRectAndRadius(rect, radius);
    canvas
      ..save()
      ..translate(bar._hand.dx, bar._hand.dy)
      ..rotate(bar._lean)
      ..scale(1 + .035 * bar._lift)
      ..saveLayer(
        rect.inflate(40),
        Paint()..color = Color.fromRGBO(0, 0, 0, .96 * fade),
      )
      ..drawRRect(
        box.shift(Offset(0, 4 + 8 * bar._lift)),
        Paint()
          ..color = colors.shadow.withValues(alpha: .4)
          ..maskFilter = MaskFilter.blur(.normal, 6 + 8 * bar._lift),
      )
      ..drawRRect(box, Paint()..color = colors.surfaceContainerLow);
    if (bar.widget.picture case final picture?) {
      canvas.drawImageRect(
        picture,
        Offset.zero & Size(picture.width + .0, picture.height + .0),
        rect,
        Paint()..filterQuality = .medium,
      );
    }
    canvas
      ..drawRRect(
        box.deflate(.5),
        Paint()
          ..style = PaintingStyle.stroke
          ..color = colors.primary.withValues(alpha: .6),
      )
      ..restore()
      ..restore();
  }

  @override
  bool shouldRepaint(_CarriedPainter old) => old.bar != bar;
}

/// Where the tool bar stands, so that what belongs to it finds its place.
final toolBarPlace = ValueNotifier<Rect?>(null);

/// Tells [place] where the child was drawn.
class MarksPlace extends SingleChildRenderObjectWidget {
  final ValueNotifier<Rect?> place;
  const MarksPlace({super.key, required this.place, required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderMarksPlace(place);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderMarksPlace renderObject,
  ) => renderObject.place = place;
}

class _RenderMarksPlace extends RenderProxyBox {
  ValueNotifier<Rect?> place;
  _RenderMarksPlace(this.place);

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (attached && hasSize) {
        place.value = localToGlobal(Offset.zero) & size;
      }
    });
  }

  @override
  void detach() {
    final place = this.place;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!attached) place.value = null;
    });
    super.detach();
  }
}

/// Puts its child below the middle of the tool bar as far as the screen
/// allows, and glides along when the bar moves.
class BelowToolBar extends StatelessWidget {
  final double margin;
  final Widget child;
  const BelowToolBar({super.key, required this.margin, required this.child});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: toolBarPlace,
    child: child,
    builder: (context, place, child) => TweenAnimationBuilder<double>(
      tween: Tween(
        end: place?.center.dx ?? MediaQuery.sizeOf(context).width / 2,
      ),
      duration: motion(context, 220),
      curve: Curves.easeOutCubic,
      child: child,
      builder: (context, middle, child) => _Beneath(
        middle: middle - MediaQuery.paddingOf(context).left,
        margin: margin,
        child: child,
      ),
    ),
  );
}

class _Beneath extends SingleChildRenderObjectWidget {
  final double middle, margin;
  const _Beneath({required this.middle, required this.margin, super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderBeneath(middle, margin);

  @override
  void updateRenderObject(BuildContext context, _RenderBeneath renderObject) {
    if (renderObject.middle == middle && renderObject.margin == margin) return;
    renderObject
      ..middle = middle
      ..margin = margin
      ..markNeedsLayout();
  }
}

class _RenderBeneath extends RenderShiftedBox {
  double middle, margin;
  _RenderBeneath(this.middle, this.margin) : super(null);

  @override
  void performLayout() {
    final child = this.child, width = constraints.maxWidth;
    if (child == null) {
      size = constraints.constrain(Size(width, 0));
      return;
    }
    child.layout(constraints.loosen(), parentUsesSize: true);
    size = constraints.constrain(Size(width, child.size.height));
    (child.parentData! as BoxParentData).offset = Offset(
      (middle - child.size.width / 2).clamp(
        margin,
        max(margin, width - child.size.width - margin),
      ),
      0,
    );
  }
}

/// Keeps a free bar inside the screen, also when the window became smaller.
class FreeBar extends StatelessWidget {
  final (double, double) place;
  final Widget child;
  const FreeBar({super.key, required this.place, required this.child});

  @override
  Widget build(BuildContext context) =>
      CustomSingleChildLayout(delegate: _FreeBarLayout(place), child: child);
}

class _FreeBarLayout extends SingleChildLayoutDelegate {
  final (double, double) place;
  const _FreeBarLayout(this.place);

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size child) => Offset(
    (size.width * place.$1 - child.width / 2)
        .clamp(0, (size.width - child.width).clamp(0, double.infinity))
        .toDouble(),
    (size.height * place.$2 - child.height / 2)
        .clamp(0, (size.height - child.height).clamp(0, double.infinity))
        .toDouble(),
  );

  @override
  bool shouldRelayout(_FreeBarLayout old) => old.place != place;
}

/// The three rows of dots at the start of a bar, or a lock once it is fixed.
class HandleDots extends StatelessWidget {
  final Axis direction;
  final double extent;
  const HandleDots({super.key, required this.direction, required this.extent});

  @override
  Widget build(BuildContext context) => SizedBox(
    width: direction == .horizontal ? 32 : extent,
    height: direction == .horizontal ? extent : 32,
    child: Center(
      child: PhosphorIcon(
        context.select<SettingsCubit, bool>((cubit) => cubit.state.kit.locked)
            ? PhosphorIconsLight.lockSimple
            : direction == .horizontal
            ? PhosphorIconsBold.dotsSixVertical
            : PhosphorIconsBold.dotsSix,
        size: 18,
        color: ColorScheme.of(context).onSurfaceVariant,
      ),
    ),
  );
}

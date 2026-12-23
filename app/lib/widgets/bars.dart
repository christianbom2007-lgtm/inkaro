import 'dart:async';

import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/models/kit.dart';
import 'package:butterfly/widgets/look.dart';
import 'package:butterfly/widgets/motion.dart';
import 'package:flutter/foundation.dart';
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
  bool _away = false;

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
      opacity: !_away
          ? 1
          : switch (_way) {
              WhileWriting.stay => 1,
              WhileWriting.pale => .3,
              WhileWriting.dodge => .12,
              WhileWriting.hide => 0,
            },
      duration: motion(context, _away ? 140 : 240),
      curve: Curves.easeOut,
      child: widget.child,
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
  final _at = ValueNotifier<Offset?>(null);
  OverlayEntry? _entry;

  /// From the finger to the middle of the bar.
  Offset _middle = Offset.zero;

  @override
  void dispose() {
    _entry?.remove();
    _at.dispose();
    super.dispose();
  }

  RenderBox get _screen =>
      Overlay.of(context).context.findRenderObject()! as RenderBox;

  void _start(DragStartDetails details) {
    _at.value = _screen.globalToLocal(details.globalPosition);
    final bar = context
        .findAncestorStateOfType<_YieldsToPenState>()
        ?.context
        .findRenderObject();
    _middle = bar is RenderBox
        ? bar.localToGlobal(bar.size.center(Offset.zero)) -
              details.globalPosition
        : Offset.zero;
    final colors = ColorScheme.of(context);
    _entry?.remove();
    _entry = OverlayEntry(
      builder: (_) => IgnorePointer(
        child: CustomPaint(
          size: Size.infinite,
          painter: _PlacesPainter(_at, colors, widget.edges),
        ),
      ),
    );
    Overlay.of(context).insert(_entry!);
  }

  void _end({bool drop = true}) {
    final at = _at.value;
    _entry?.remove();
    _entry = null;
    _at.value = null;
    if (at == null || !drop) return;
    if (widget.onDrop case final onDrop?) {
      onDrop(at + _middle, _screen.size);
      return;
    }
    dropBar(context.read<SettingsCubit>(), at, _screen.size, middle: _middle);
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Leiste verschieben',
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      dragStartBehavior: .down,
      onPanStart: _start,
      onPanUpdate: (details) =>
          _at.value = _screen.globalToLocal(details.globalPosition),
      onPanEnd: (_) => _end(),
      onPanCancel: () => _end(drop: false),
      child: MouseRegion(cursor: SystemMouseCursors.grab, child: widget.child),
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

/// Shows the four edges while a bar is being moved, the next one in colour.
class _PlacesPainter extends CustomPainter {
  final ValueListenable<Offset?> at;
  final ColorScheme colors;
  final bool edges;
  _PlacesPainter(this.at, this.colors, this.edges) : super(repaint: at);

  @override
  void paint(Canvas canvas, Size size) {
    final at = this.at.value;
    if (at == null) return;
    final edge = edgeAt(at, size);
    for (final e in edges ? BarEdge.values : const <BarEdge>[]) {
      final rect = switch (e) {
        BarEdge.top => Rect.fromLTRB(96, 10, size.width - 96, 66),
        BarEdge.bottom => Rect.fromLTRB(
          96,
          size.height - 66,
          size.width - 96,
          size.height - 10,
        ),
        BarEdge.left => Rect.fromLTRB(10, 96, 66, size.height - 96),
        BarEdge.right => Rect.fromLTRB(
          size.width - 66,
          96,
          size.width - 10,
          size.height - 96,
        ),
      };
      final box = RRect.fromRectAndRadius(rect, const Radius.circular(16));
      canvas
        ..drawRRect(
          box,
          Paint()
            ..color = colors.primary.withValues(alpha: e == edge ? .32 : .08),
        )
        ..drawRRect(
          box,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = e == edge ? 2.5 : 1.5
            ..color = colors.primary.withValues(alpha: e == edge ? 1 : .45),
        );
    }
    canvas
      ..drawCircle(at, 24, Paint()..color = colors.primaryContainer)
      ..drawCircle(at, 7, Paint()..color = colors.onPrimaryContainer);
  }

  @override
  bool shouldRepaint(_PlacesPainter old) => old.colors != colors;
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

/// The three rows of dots at the start of a bar.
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
        direction == .horizontal
            ? PhosphorIconsBold.dotsSixVertical
            : PhosphorIconsBold.dotsSix,
        size: 18,
        color: ColorScheme.of(context).onSurfaceVariant,
      ),
    ),
  );
}

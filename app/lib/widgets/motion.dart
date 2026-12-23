import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:butterfly/widgets/look.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:butterfly/widgets/symbol.dart';

/// Small movements of the interface. All of them stand still when the device
/// asks for less motion, and none of them delays what was tapped.
Duration motion(BuildContext context, int milliseconds) =>
    MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.reduceMotionOf(context)
    ? Duration.zero
    : Duration(milliseconds: milliseconds);

/// Lets a new theme spread from the switch that was tapped.
class ThemeReveal extends StatefulWidget {
  final Widget child;
  const ThemeReveal({super.key, required this.child});

  /// Runs [change] and uncovers the result from the middle of [source].
  static Future<void> from(BuildContext source, VoidCallback change) async {
    final state = source.findAncestorStateOfType<_ThemeRevealState>();
    final box = source.findRenderObject();
    if (state == null ||
        box is! RenderBox ||
        motion(source, 1) == Duration.zero) {
      return change();
    }
    await state._reveal(
      box.localToGlobal(box.size.center(Offset.zero)),
      change,
    );
  }

  @override
  State<ThemeReveal> createState() => _ThemeRevealState();
}

class _ThemeRevealState extends State<ThemeReveal>
    with SingleTickerProviderStateMixin {
  final _boundary = GlobalKey();
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
  );
  ui.Image? _before;
  Offset _origin = Offset.zero;

  Future<void> _reveal(Offset origin, VoidCallback change) async {
    ui.Image? image;
    try {
      final boundary = _boundary.currentContext?.findRenderObject();
      if (_before == null && boundary is RenderRepaintBoundary) {
        image = await boundary.toImage(
          pixelRatio: View.of(context).devicePixelRatio,
        );
      }
    } catch (_) {
      // Without a picture the theme simply changes at once.
    }
    if (!mounted || image == null) {
      image?.dispose();
      return change();
    }
    setState(() {
      _before = image;
      _origin = origin;
    });
    _controller.value = 0;
    change();
    // The new colours have to be painted below before they are uncovered.
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    await _controller
        .animateTo(1, curve: Curves.easeInOutCubic)
        .orCancel
        .catchError((_) {});
    if (!mounted) return;
    setState(() => _before = null);
    image.dispose();
  }

  @override
  void dispose() {
    _controller.dispose();
    _before?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    textDirection: TextDirection.ltr,
    fit: StackFit.passthrough,
    children: [
      RepaintBoundary(key: _boundary, child: widget.child),
      if (_before case final image?)
        Positioned.fill(
          child: IgnorePointer(
            child: ClipPath(
              clipper: _Outside(_origin, _controller),
              child: RawImage(image: image, fit: BoxFit.fill),
            ),
          ),
        ),
    ],
  );
}

class _Outside extends CustomClipper<Path> {
  final Offset origin;
  final Animation<double> progress;
  _Outside(this.origin, this.progress) : super(reclip: progress);

  @override
  Path getClip(Size size) {
    final reach = [
      Offset.zero,
      Offset(size.width, 0),
      Offset(0, size.height),
      Offset(size.width, size.height),
    ].map((corner) => (corner - origin).distance).reduce(max);
    return Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addOval(
        Rect.fromCircle(center: origin, radius: reach * progress.value),
      );
  }

  @override
  bool shouldReclip(_Outside oldClipper) => oldClipper.origin != origin;
}

/// A button for things that cannot be undone. It only acts after it was held.
class HoldToConfirm extends StatefulWidget {
  final String label;
  final IconData icon;
  final VoidCallback onConfirmed;
  const HoldToConfirm({
    super.key,
    required this.label,
    required this.icon,
    required this.onConfirmed,
  });

  /// Not shortened for less motion, the waiting is the safety.
  static const time = Duration(milliseconds: 900);

  @override
  State<HoldToConfirm> createState() => _HoldToConfirmState();
}

class _HoldToConfirmState extends State<HoldToConfirm>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: HoldToConfirm.time,
    reverseDuration: const Duration(milliseconds: 220),
    animationBehavior: AnimationBehavior.preserve,
  );
  Timer? _hint;

  @override
  void initState() {
    super.initState();
    _controller.addStatusListener((status) {
      if (status != AnimationStatus.completed) return;
      _controller.value = 0;
      widget.onConfirmed();
    });
  }

  void _release() {
    if (!_controller.isAnimating ||
        _controller.status == AnimationStatus.reverse) {
      return;
    }
    _controller.reverse();
    _hint?.cancel();
    setState(() {
      _hint = Timer(const Duration(seconds: 2), () {
        if (mounted) setState(() => _hint = null);
      });
    });
  }

  @override
  void dispose() {
    _hint?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    return Semantics(
      button: true,
      label: '${widget.label}, gedrückt halten',
      onLongPress: widget.onConfirmed,
      excludeSemantics: true,
      child: Listener(
        onPointerDown: (_) => _controller.forward(from: 0),
        onPointerUp: (_) => _release(),
        onPointerCancel: (_) => _release(),
        // Holds the gesture, so that a list does not start to scroll.
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onLongPress: () {},
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, child) => CustomPaint(
              painter: _HoldPainter(_controller.value, colors),
              child: child,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  PhosphorIcon(widget.icon, size: 18, color: colors.error),
                  const SizedBox(width: 8),
                  Text(
                    _hint != null ? 'Gedrückt halten' : widget.label,
                    style: TextStyle(color: colors.error),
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

class _HoldPainter extends CustomPainter {
  final double progress;
  final ColorScheme colors;
  _HoldPainter(this.progress, this.colors);

  @override
  void paint(Canvas canvas, Size size) {
    final shape = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(size.height / 2),
    );
    canvas.save();
    canvas.clipRRect(shape);
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width * progress, size.height),
      Paint()..color = colors.error.withValues(alpha: .28),
    );
    canvas.restore();
    canvas.drawRRect(
      shape.deflate(.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..color = colors.error.withValues(alpha: .5 + progress * .5),
    );
  }

  @override
  bool shouldRepaint(_HoldPainter old) =>
      old.progress != progress || old.colors != colors;
}

/// Marks one of several entries with a pill that glides to the next one.
class PillGlide extends StatefulWidget {
  final Object selected;
  final Color color;
  final Widget child;
  const PillGlide({
    super.key,
    required this.selected,
    required this.color,
    required this.child,
  });

  @override
  State<PillGlide> createState() => _PillGlideState();
}

class _PillGlideState extends State<PillGlide> {
  final _entries = <Object, _PillEntryState>{};
  final _stack = GlobalKey();
  Rect? _place;
  bool _glide = false;

  void _measure() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted) return;
    final entry = _entries[widget.selected]?.context.findRenderObject();
    final stack = _stack.currentContext?.findRenderObject();
    Rect? place;
    if (entry is RenderBox && entry.hasSize && stack is RenderBox) {
      place = entry.localToGlobal(Offset.zero, ancestor: stack) & entry.size;
    }
    if (place == _place) return;
    setState(() {
      // It appears where it belongs and moves only from there on.
      _glide = _place != null;
      _place = place;
    });
  });

  @override
  Widget build(BuildContext context) {
    _measure();
    final place = _place;
    return Stack(
      key: _stack,
      children: [
        if (place != null)
          AnimatedPositioned(
            duration: _glide ? motion(context, 280) : Duration.zero,
            curve: Curves.easeOutCubic,
            left: place.left,
            top: place.top,
            width: place.width,
            height: place.height,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: widget.color,
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
        widget.child,
      ],
    );
  }
}

class PillEntry extends StatefulWidget {
  final Object id;
  final Widget child;
  const PillEntry({super.key, required this.id, required this.child});

  @override
  State<PillEntry> createState() => _PillEntryState();
}

class _PillEntryState extends State<PillEntry> {
  _PillGlideState? _parent;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _parent = context.findAncestorStateOfType<_PillGlideState>();
    _parent?._entries[widget.id] = this;
  }

  @override
  void didUpdateWidget(PillEntry oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id == widget.id) return;
    if (_parent?._entries[oldWidget.id] == this) {
      _parent?._entries.remove(oldWidget.id);
    }
    _parent?._entries[widget.id] = this;
  }

  @override
  void dispose() {
    if (_parent?._entries[widget.id] == this) {
      _parent?._entries.remove(widget.id);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Anything that comes or goes around it may have moved the entry.
    _parent?._measure();
    return widget.child;
  }
}

/// A calm placeholder with a light that passes over it.
class Skeleton extends StatefulWidget {
  final double radius;
  const Skeleton({super.key, this.radius = 0});

  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1300),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (motion(context, 1) == Duration.zero) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final at = _controller.value * 4 - 2;
        return DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.radius),
            gradient: LinearGradient(
              begin: Alignment(at - 1, -.3),
              end: Alignment(at + 1, .3),
              colors: [
                colors.surfaceContainerHigh,
                colors.surfaceContainerHighest,
                colors.surfaceContainerHigh,
              ],
            ),
          ),
          child: const SizedBox.expand(),
        );
      },
    );
  }
}

/// Fades from the placeholder to what was loaded, in the same place.
class SkeletonHandoff extends StatelessWidget {
  final bool ready;
  final Widget skeleton, child;
  const SkeletonHandoff({
    super.key,
    required this.ready,
    required this.skeleton,
    required this.child,
  });

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: motion(context, 260),
    layoutBuilder: (current, previous) =>
        Stack(fit: StackFit.expand, children: [...previous, ?current]),
    child: KeyedSubtree(key: ValueKey(ready), child: ready ? child : skeleton),
  );
}

/// A button that turns into a ring while it works and shows a tick afterwards.
class ProgressButton extends StatefulWidget {
  final IconData icon;
  final String tooltip;
  final bool busy, failed;
  final VoidCallback onPressed;
  const ProgressButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.busy,
    required this.onPressed,
    this.failed = false,
  });

  @override
  State<ProgressButton> createState() => _ProgressButtonState();
}

class _ProgressButtonState extends State<ProgressButton> {
  Timer? _done;

  @override
  void didUpdateWidget(ProgressButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.busy) {
      _done?.cancel();
      _done = null;
    } else if (oldWidget.busy && !widget.failed) {
      _done = Timer(const Duration(milliseconds: 1400), () {
        if (mounted) setState(() => _done = null);
      });
    }
  }

  @override
  void dispose() {
    _done?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: widget.busy ? 'Wird abgeglichen' : widget.tooltip,
    onPressed: widget.busy ? null : widget.onPressed,
    icon: AnimatedSwitcher(
      duration: motion(context, 240),
      transitionBuilder: (child, animation) => ScaleTransition(
        scale: Tween(begin: .6, end: 1.0).animate(animation),
        child: FadeTransition(opacity: animation, child: child),
      ),
      child: widget.busy
          ? const SizedBox.square(
              key: ValueKey('ring'),
              dimension: 20,
              child: CircularProgressIndicator(strokeWidth: 2.2),
            )
          : _done != null
          ? PhosphorIcon(
              PhosphorIconsLight.check,
              key: const ValueKey('fertig'),
              color: ColorScheme.of(context).primary,
            )
          : PhosphorIcon(widget.icon, key: const ValueKey('knopf')),
    ),
  );
}

/// A magnifying glass that opens into a search field.
class SearchExpand extends StatefulWidget {
  final ValueChanged<String> onChanged;
  final double width;

  /// Opens the field and puts the cursor into it.
  final Listenable? call;
  const SearchExpand({
    super.key,
    required this.onChanged,
    this.width = 220,
    this.call,
  });

  @override
  State<SearchExpand> createState() => _SearchExpandState();
}

class _SearchExpandState extends State<SearchExpand> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  bool _open = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus && _text.text.isEmpty && _open) {
        setState(() => _open = false);
      }
    });
    widget.call?.addListener(_find);
  }

  void _find() => _open ? _focus.requestFocus() : _toggle();

  @override
  void dispose() {
    widget.call?.removeListener(_find);
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _toggle() {
    if (_open) {
      _text.clear();
      widget.onChanged('');
      _focus.unfocus();
      setState(() => _open = false);
    } else {
      setState(() => _open = true);
      // The field takes part in focus only from the next frame on.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _open) _focus.requestFocus();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    return AnimatedContainer(
      duration: motion(context, 260),
      curve: Curves.easeOutCubic,
      width: _open ? widget.width : 40,
      height: 40,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: colors.surfaceContainerHigh.withValues(alpha: _open ? 1 : 0),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          SizedBox.square(
            dimension: 40,
            child: IconButton(
              padding: EdgeInsets.zero,
              icon: PhosphorIcon(
                _open
                    ? PhosphorIconsLight.x
                    : PhosphorIconsLight.magnifyingGlass,
              ),
              tooltip: _open ? 'Suche schließen' : 'Suchen',
              onPressed: _toggle,
            ),
          ),
          // Kept while closed, so that the keyboard comes up at once.
          Expanded(
            child: ExcludeFocus(
              excluding: !_open,
              child: ClipRect(
                child: OverflowBox(
                  alignment: Alignment.centerLeft,
                  minWidth: widget.width - 48,
                  maxWidth: widget.width - 48,
                  child: CallbackShortcuts(
                    bindings: {
                      const SingleActivator(LogicalKeyboardKey.escape): _toggle,
                    },
                    child: TextField(
                      controller: _text,
                      focusNode: _focus,
                      onChanged: (value) => widget.onChanged(value.trim()),
                      decoration: const InputDecoration(
                        hintText: 'Suchen',
                        isDense: true,
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Lets the tiles of a list lean slightly in the direction it is pushed.
class VelocityTilt extends StatefulWidget {
  final Widget child;
  const VelocityTilt({super.key, required this.child});

  /// The largest lean in radians.
  static const limit = .12;

  @override
  State<VelocityTilt> createState() => _VelocityTiltState();
}

class _VelocityTiltState extends State<VelocityTilt>
    with SingleTickerProviderStateMixin {
  final _lean = ValueNotifier(0.0);
  late final _ticker = createTicker(_settle);
  double _target = 0;
  Duration _last = Duration.zero, _scrolled = Duration.zero;

  bool _onScroll(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical ||
        motion(context, 1) == Duration.zero) {
      return false;
    }
    if (notification is ScrollUpdateNotification) {
      final now = SchedulerBinding.instance.currentSystemFrameTimeStamp;
      final passed = (now - _scrolled).inMicroseconds / 1e6;
      _scrolled = now;
      if (passed > 0 && passed < .1) {
        final velocity = (notification.scrollDelta ?? 0) / passed;
        _target = (velocity / 14000).clamp(
          -VelocityTilt.limit,
          VelocityTilt.limit,
        );
      }
      if (!_ticker.isActive) {
        _last = Duration.zero;
        _ticker.start();
      }
    } else if (notification is ScrollEndNotification) {
      _target = 0;
    }
    return false;
  }

  void _settle(Duration elapsed) {
    final step = (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    // Falls back by itself, even if no end of the scrolling is reported.
    _target *= exp(-step * 6);
    final next = _lean.value + (_target - _lean.value) * (1 - exp(-step * 14));
    if (next.abs() < .0008 && _target.abs() < .0008) {
      _lean.value = 0;
      _ticker.stop();
    } else {
      _lean.value = next;
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _lean.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _Lean(
    lean: _lean,
    child: NotificationListener<ScrollNotification>(
      onNotification: _onScroll,
      child: widget.child,
    ),
  );
}

class _Lean extends InheritedWidget {
  final ValueNotifier<double> lean;
  const _Lean({required this.lean, required super.child});

  @override
  bool updateShouldNotify(_Lean oldWidget) => oldWidget.lean != lean;
}

/// One tile inside a [VelocityTilt].
class TiltTile extends StatelessWidget {
  final Widget child;
  const TiltTile({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final lean = context.dependOnInheritedWidgetOfExactType<_Lean>()?.lean;
    if (lean == null) return child;
    return ValueListenableBuilder(
      valueListenable: lean,
      child: RepaintBoundary(child: child),
      builder: (_, value, child) => Transform(
        alignment: Alignment.center,
        transform: Matrix4.identity()
          ..setEntry(3, 2, .0012)
          ..rotateX(value),
        child: child,
      ),
    );
  }
}

/// How the device is held compared to how it is usually held, from -1 to 1.
/// The usual way follows slowly, so that every way of holding it is a rest.
class DeviceTilt {
  static const _channel = EventChannel('inkaro/neigung');
  static final value = ValueNotifier(Offset.zero);
  static StreamSubscription<Object?>? _listening;
  static int _users = 0;
  static Offset? _usual;

  static void _use() {
    if (_users++ > 0 || defaultTargetPlatform != TargetPlatform.android) return;
    _usual = null;
    _listening = _channel.receiveBroadcastStream().listen((event) {
      if (event case [final double x, final double y]) feel(Offset(x, y));
    }, onError: (Object _) {});
  }

  static void _leave() {
    if (--_users > 0) return;
    unawaited(_listening?.cancel());
    _listening = null;
    value.value = Offset.zero;
  }

  @visibleForTesting
  static void feel(Offset gravity) {
    final usual = _usual = Offset.lerp(_usual ?? gravity, gravity, .012)!;
    final target = (gravity - usual) * 3.2;
    final next = Offset.lerp(
      value.value,
      Offset(target.dx.clamp(-1, 1), target.dy.clamp(-1, 1)),
      .22,
    )!;
    if ((next - value.value).distance > .002) value.value = next;
  }
}

/// Listens to the sensor as long as [child] can be seen.
class TiltUser extends StatefulWidget {
  final Widget child;
  final bool uses;
  const TiltUser({super.key, required this.child, this.uses = true});

  @override
  State<TiltUser> createState() => _TiltUserState();
}

class _TiltUserState extends State<TiltUser> with WidgetsBindingObserver {
  bool _uses = false, _visible = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _update();
  }

  @override
  void didUpdateWidget(TiltUser oldWidget) {
    super.didUpdateWidget(oldWidget);
    _update();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _visible = state == AppLifecycleState.resumed;
    _update();
  }

  /// The sensor sleeps while something else covers the start page.
  void _update() {
    final uses =
        widget.uses && _visible && TickerMode.valuesOf(context).enabled;
    if (uses == _uses) return;
    _uses = uses;
    uses ? DeviceTilt._use() : DeviceTilt._leave();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_uses) DeviceTilt._leave();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// A cover that lies a little above the page: it leans with the tablet or
/// towards the mouse, light moves over it and its shadow moves away.
class DepthCover extends StatefulWidget {
  final Widget child;
  final BorderRadius radius;
  const DepthCover({super.key, required this.child, required this.radius});

  @override
  State<DepthCover> createState() => _DepthCoverState();
}

class _DepthCoverState extends State<DepthCover>
    with SingleTickerProviderStateMixin {
  late final _hover = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
  );
  Offset _mouse = Offset.zero;

  @override
  void dispose() {
    _hover.dispose();
    super.dispose();
  }

  void _move(PointerEvent event) {
    final size = context.size;
    if (event.kind != PointerDeviceKind.mouse || size == null) return;
    setState(() {
      _mouse = Offset(
        (event.localPosition.dx / size.width * 2 - 1).clamp(-1, 1),
        (event.localPosition.dy / size.height * 2 - 1).clamp(-1, 1),
      );
    });
  }

  @override
  Widget build(BuildContext context) => TiltUser(
    child: MouseRegion(
      onEnter: (event) {
        _move(event);
        _hover.forward();
      },
      onHover: _move,
      onExit: (_) => _hover.reverse(),
      child: AnimatedBuilder(
        animation: Listenable.merge([_hover, DeviceTilt.value]),
        child: RepaintBoundary(child: widget.child),
        builder: (context, child) {
          final lean =
              _mouse * Curves.easeOutCubic.transform(_hover.value) +
              DeviceTilt.value.value;
          final light = Alignment(-lean.dx * 1.2, -lean.dy * 1.2);
          final strength = min(1.0, lean.distance);
          return DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: widget.radius,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: .16 + .16 * strength),
                  blurRadius: 8 + 8 * strength,
                  offset: Offset(-lean.dx * 9, 3 - lean.dy * 7),
                ),
              ],
            ),
            child: Transform(
              alignment: Alignment.center,
              transform: Matrix4.identity()
                ..setEntry(3, 2, .0014)
                ..rotateX(-lean.dy * .13)
                ..rotateY(lean.dx * .16),
              child: Stack(
                fit: StackFit.passthrough,
                children: [
                  child!,
                  if (strength > .01)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: widget.radius,
                            gradient: RadialGradient(
                              center: light,
                              radius: 1.1,
                              colors: [
                                Colors.white.withValues(alpha: .2 * strength),
                                Colors.white.withValues(alpha: 0),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    ),
  );
}

/// A heart that fills up like a glass when something becomes a favourite.
class LiquidHeart extends StatefulWidget {
  final bool filled;
  final VoidCallback onPressed;
  final double size;

  /// Of the outline. White on a cover, which may have any colour.
  final Color color;
  const LiquidHeart({
    super.key,
    required this.filled,
    required this.onPressed,
    this.size = 22,
    this.color = Colors.white,
  });

  @override
  State<LiquidHeart> createState() => _LiquidHeartState();
}

class _LiquidHeartState extends State<LiquidHeart>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    value: widget.filled ? 1 : 0,
    duration: const Duration(milliseconds: 750),
    reverseDuration: const Duration(milliseconds: 320),
  );

  @override
  void didUpdateWidget(LiquidHeart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filled == widget.filled) return;
    if (motion(context, 1) == Duration.zero) {
      _controller.value = widget.filled ? 1 : 0;
    } else if (widget.filled) {
      _controller.forward();
    } else {
      _controller.reverse();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: widget.filled ? 'Kein Favorit mehr' : 'Zu den Favoriten',
    onPressed: widget.onPressed,
    icon: AnimatedBuilder(
      animation: _controller,
      builder: (context, _) => Transform.scale(
        scale: 1 + .18 * sin(pi * _controller.value),
        child: CustomPaint(
          size: Size.square(widget.size),
          painter: _HeartPainter(_controller.value, widget.color),
        ),
      ),
    ),
  );
}

class _HeartPainter extends CustomPainter {
  final double level;
  final Color outline;
  _HeartPainter(this.level, this.outline);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final heart = Path()
      ..moveTo(w * .5, h * .9)
      ..cubicTo(w * .1, h * .62, w * .04, h * .42, w * .08, h * .3)
      ..cubicTo(w * .14, h * .1, w * .4, h * .08, w * .5, h * .28)
      ..cubicTo(w * .6, h * .08, w * .86, h * .1, w * .92, h * .3)
      ..cubicTo(w * .96, h * .42, w * .9, h * .62, w * .5, h * .9)
      ..close();
    // Readable on dark covers and on white paper.
    canvas.drawPath(heart, Paint()..color = const Color(0x59000000));
    if (level > 0) {
      canvas.save();
      canvas.clipPath(heart);
      final top = h * (.95 - .9 * level);
      final wave = h * .07 * sin(pi * level);
      final liquid = Path()..moveTo(0, h);
      for (var x = 0.0; x <= w; x += w / 12) {
        liquid.lineTo(x, top + wave * sin(x / w * 2 * pi + level * 9));
      }
      liquid
        ..lineTo(w, h)
        ..close();
      canvas.drawPath(liquid, Paint()..color = const Color(0xFFE5484D));
      canvas.restore();
    }
    canvas.drawPath(
      heart,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * .075
        ..strokeJoin = StrokeJoin.round
        ..color = Color.lerp(outline, const Color(0xFFE5484D), level)!,
    );
  }

  @override
  bool shouldRepaint(_HeartPainter old) =>
      old.level != level || old.outline != outline;
}

/// Opens a menu that grows out of the button it belongs to.
class OriginMenu extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final List<(String, IconData, VoidCallback)> entries;
  final BoxConstraints? constraints;
  const OriginMenu({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.entries,
    this.constraints,
  });

  Future<void> _open(BuildContext context) {
    final box = context.findRenderObject()! as RenderBox;
    return _show(
      context,
      box.localToGlobal(
            Offset.zero,
            ancestor: Navigator.of(context).context.findRenderObject(),
          ) &
          box.size,
      entries,
    );
  }

  /// The same menu where the mouse is, given in the coordinates of the window.
  static Future<void> openAt(
    BuildContext context,
    Offset point,
    List<(String, IconData, VoidCallback)> entries,
  ) {
    final area = Navigator.of(context).context.findRenderObject()! as RenderBox;
    return _show(context, area.globalToLocal(point) & Size.zero, entries);
  }

  static Future<void> _show(
    BuildContext context,
    Rect source,
    List<(String, IconData, VoidCallback)> entries,
  ) async {
    final action = await Navigator.of(context).push(
      _OriginMenuRoute(
        source: source,
        entries: entries,
        time: motion(context, 200),
        label: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      ),
    );
    action?.call();
  }

  @override
  Widget build(BuildContext context) => IconButton(
    icon: PhosphorIcon(icon, size: constraints == null ? 20 : null),
    padding: constraints == null ? null : EdgeInsets.zero,
    constraints: constraints,
    tooltip: tooltip,
    onPressed: () => _open(context),
  );
}

class _OriginMenuRoute extends PopupRoute<VoidCallback> {
  final Rect source;
  final List<(String, IconData, VoidCallback)> entries;
  final Duration time;
  final String label;
  _OriginMenuRoute({
    required this.source,
    required this.entries,
    required this.time,
    required this.label,
  });

  static const _width = 220.0, _row = 46.0;

  @override
  Duration get transitionDuration => time;
  @override
  Color? get barrierColor => null;
  @override
  bool get barrierDismissible => true;
  @override
  String get barrierLabel => label;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => LayoutBuilder(
    builder: (context, constraints) {
      final padding = MediaQuery.paddingOf(context);
      final screen = constraints.biggest;
      final room = screen.height - padding.vertical - 16;
      final height = min(entries.length * _row + 12, room);
      final below =
          source.bottom + height + 8 <= screen.height - padding.bottom;
      // From a button it opens to the left, at the mouse to the right.
      final left = (source.isEmpty ? source.left : source.right - _width)
          .clamp(8.0, max(8.0, screen.width - _width - 8))
          .toDouble();
      final top = (below ? source.bottom : source.top - height)
          .clamp(
            padding.top + 8,
            max(padding.top + 8, screen.height - height - 8),
          )
          .toDouble();
      final origin = Alignment(
        ((source.center.dx - left) / _width * 2 - 1).clamp(-1, 1).toDouble(),
        ((source.center.dy - top) / height * 2 - 1).clamp(-1, 1).toDouble(),
      );
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return Stack(
        children: [
          Positioned(
            left: left,
            top: top,
            width: _width,
            height: height,
            child: FadeTransition(
              opacity: curved,
              child: ScaleTransition(
                alignment: origin,
                scale: Tween(begin: .35, end: 1.0).animate(curved),
                child: Material(
                  elevation: 8,
                  color: ColorScheme.of(context).surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(14),
                  clipBehavior: Clip.antiAlias,
                  child: ListView(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    children: [
                      for (final (index, (label, icon, action))
                          in entries.indexed)
                        InkWell(
                          // The arrow keys lead on from here.
                          autofocus: index == 0,
                          onTap: () => Navigator.pop(context, action),
                          child: SizedBox(
                            height: _row,
                            child: Row(
                              children: [
                                const SizedBox(width: 14),
                                PhosphorIcon(icon, size: 20),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    label,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    },
  );
}

/// Gives way under the finger and springs back when it is let go. It only
/// listens, so what is tapped below reacts as fast as without it.
class Press extends StatefulWidget {
  final Widget child;
  final double depth;
  const Press({super.key, this.depth = .06, required this.child});

  @override
  State<Press> createState() => _PressState();
}

class _PressState extends State<Press> {
  bool _down = false;

  void _set(bool down) {
    if (_down != down && mounted) setState(() => _down = down);
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (_) => _set(true),
    onPointerUp: (_) => _set(false),
    onPointerCancel: (_) => _set(false),
    child: AnimatedScale(
      scale: _down ? 1 - widget.depth : 1,
      duration: motion(context, _down ? 90 : 260),
      curve: _down ? Curves.easeOut : Curves.easeOutBack,
      child: widget.child,
    ),
  );
}

/// Lets the entries of a list come in one after the other. Only the first ones
/// do, so nobody waits for them while scrolling.
class Appear extends StatefulWidget {
  final int index;
  final Widget child;
  const Appear({super.key, required this.index, required this.child});

  static const _count = 12;

  @override
  State<Appear> createState() => _AppearState();
}

class _AppearState extends State<Appear> with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (widget.index >= Appear._count || motion(context, 1) == Duration.zero) {
      return;
    }
    _controller = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: 220 + 25 * widget.index),
    )..forward();
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null) return widget.child;
    final wait = 25 * widget.index / (220 + 25 * widget.index);
    final progress = CurveTween(
      curve: Interval(wait, 1, curve: Curves.easeOutCubic),
    ).animate(controller);
    return FadeTransition(
      opacity: progress,
      child: SlideTransition(
        position: Tween(
          begin: const Offset(0, .05),
          end: Offset.zero,
        ).animate(progress),
        child: widget.child,
      ),
    );
  }
}

/// Shakes its child sideways whenever [trigger] changes to something new.
class Shake extends StatefulWidget {
  final Object? trigger;
  final Widget child;
  const Shake({super.key, required this.trigger, required this.child});

  @override
  State<Shake> createState() => _ShakeState();
}

class _ShakeState extends State<Shake> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 380),
  );

  @override
  void didUpdateWidget(Shake oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.trigger != null &&
        widget.trigger != oldWidget.trigger &&
        motion(context, 1) != Duration.zero) {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _controller,
    child: widget.child,
    builder: (_, child) => Transform.translate(
      offset: Offset(
        sin(_controller.value * pi * 6) * 7 * (1 - _controller.value),
        0,
      ),
      child: child,
    ),
  );
}

/// Remembers where the last tap was, so that a page can grow out of it.
class TapOrigin extends StatelessWidget {
  final Widget child;
  const TapOrigin({super.key, required this.child});

  static Alignment _last = Alignment.center;
  static final _time = Stopwatch();
  static final _routes = Expando<Alignment>();

  /// Where [route] came from. It goes back to the same place.
  static Alignment of(Route<dynamic> route) =>
      _routes[route] ??= _time.isRunning && _time.elapsedMilliseconds < 1500
      ? _last
      : Alignment.center;

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: (event) {
      final size = MediaQuery.sizeOf(context);
      _last = Alignment(
        (event.position.dx / size.width * 2 - 1).clamp(-1, 1),
        (event.position.dy / size.height * 2 - 1).clamp(-1, 1),
      );
      _time
        ..reset()
        ..start();
    },
    child: child,
  );
}

/// A page grows out of the place that was tapped and shrinks back into it.
class GrowTransitionsBuilder extends PageTransitionsBuilder {
  const GrowTransitionsBuilder();

  @override
  Duration get transitionDuration => const Duration(milliseconds: 260);

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (motion(context, 1) == Duration.zero) {
      return GlassBackdrop(child: child);
    }
    return FadeTransition(
      opacity: CurvedAnimation(
        parent: animation,
        curve: const Interval(0, .6, curve: Curves.easeOut),
        reverseCurve: Curves.easeIn,
      ),
      child: ScaleTransition(
        alignment: TapOrigin.of(route),
        scale: Tween<double>(begin: .86, end: 1).animate(
          CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
            reverseCurve: Curves.easeInCubic,
          ),
        ),
        child: GlassBackdrop(child: child),
      ),
    );
  }
}

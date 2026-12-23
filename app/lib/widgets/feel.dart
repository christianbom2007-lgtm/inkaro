import 'dart:async';
import 'dart:math';

import 'package:butterfly/widgets/motion.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

/// What makes the whole app feel the same: windows that come from where they
/// were asked for, buttons that give way, and answers to a tap that does
/// nothing.

/// Opens a window that grows out of the place that was tapped and goes back
/// there. Closing it is faster, and it can be closed while it still grows.
Future<T?> openDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  Color? barrierColor,
  String? barrierLabel,
  bool useSafeArea = true,
  bool useRootNavigator = true,
  RouteSettings? routeSettings,
}) {
  final navigator = Navigator.of(context, rootNavigator: useRootNavigator);
  return navigator.push<T>(
    GrowingDialogRoute<T>(
      context: context,
      builder: builder,
      barrierDismissible: barrierDismissible,
      barrierColor:
          barrierColor ??
          DialogTheme.of(context).barrierColor ??
          Theme.of(context).dialogTheme.barrierColor ??
          Colors.black54,
      barrierLabel: barrierLabel,
      useSafeArea: useSafeArea,
      settings: routeSettings,
      themes: InheritedTheme.capture(from: context, to: navigator.context),
    ),
  );
}

class GrowingDialogRoute<T> extends DialogRoute<T> {
  GrowingDialogRoute({
    required super.context,
    required super.builder,
    super.themes,
    super.barrierColor,
    super.barrierDismissible,
    super.barrierLabel,
    super.useSafeArea,
    super.settings,
  });

  static const _growing = Duration(milliseconds: 300),
      _going = Duration(milliseconds: 160);

  @override
  Duration get transitionDuration => _growing;

  @override
  Duration get reverseTransitionDuration => _going;

  Animation<double>? _parent;
  CurvedAnimation? _size, _light;

  void _follow(Animation<double> animation) {
    if (_parent == animation) return;
    _size?.dispose();
    _light?.dispose();
    _parent = animation;
    _size = CurvedAnimation(
      parent: animation,
      // A little too large first, then it settles.
      curve: const Cubic(.2, 1.28, .4, 1),
      reverseCurve: Curves.easeInCubic,
    );
    _light = CurvedAnimation(
      parent: animation,
      curve: const Interval(0, .5, curve: Curves.easeOut),
      reverseCurve: Curves.easeIn,
    );
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (motion(context, 1) == Duration.zero) return child;
    _follow(animation);
    return FadeTransition(
      opacity: _light!,
      child: ScaleTransition(
        alignment: TapOrigin.of(this),
        scale: Tween<double>(begin: .72, end: 1).animate(_size!),
        child: child,
      ),
    );
  }

  @override
  void dispose() {
    _size?.dispose();
    _light?.dispose();
    super.dispose();
  }
}

/// What is inside a button gives way and springs back. For all button themes.
Widget givingWay(BuildContext context, Set<WidgetState> states, Widget? child) {
  final down = states.contains(WidgetState.pressed);
  return AnimatedScale(
    scale: down ? .88 : 1,
    duration: motion(context, down ? 80 : 280),
    curve: down ? Curves.easeOut : Curves.easeOutBack,
    child: child,
  );
}

/// A pressed button becomes a little squarer, like something soft.
final softShape = WidgetStateProperty.resolveWith<OutlinedBorder?>(
  (states) => RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(
      states.contains(WidgetState.pressed) ? 12 : 20,
    ),
  ),
);

/// A row to be pushed sideways that fades out where it goes on, so nobody has
/// to guess that there is more.
class SideFade extends StatefulWidget {
  final Widget child;
  const SideFade({super.key, required this.child});

  @override
  State<SideFade> createState() => _SideFadeState();
}

class _SideFadeState extends State<SideFade> {
  bool _before = false, _after = false;

  bool _look(ScrollMetrics metrics) {
    if (metrics.axis != Axis.horizontal) return false;
    final before = metrics.extentBefore > 1, after = metrics.extentAfter > 1;
    if (before != _before || after != _after) {
      setState(() {
        _before = before;
        _after = after;
      });
    }
    return false;
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollMetricsNotification>(
        onNotification: (e) => _look(e.metrics),
        child: NotificationListener<ScrollUpdateNotification>(
          onNotification: (e) => _look(e.metrics),
          child: ShaderMask(
            // Without anything to fade the mask leaves the picture as it is.
            blendMode: _before || _after ? BlendMode.dstIn : BlendMode.dst,
            shaderCallback: (rect) {
              final edge = (28 / rect.width).clamp(0.0, .25);
              return LinearGradient(
                colors: [
                  _before ? const Color(0x00000000) : const Color(0xFF000000),
                  const Color(0xFF000000),
                  const Color(0xFF000000),
                  _after ? const Color(0x00000000) : const Color(0xFF000000),
                ],
                stops: [0, edge, 1 - edge, 1],
              ).createShader(rect);
            },
            child: widget.child,
          ),
        ),
      );
}

/// Text whose opening quotation mark stands in the margin, so that the first
/// letter lines up with what is above and below.
class HangingText extends StatelessWidget {
  final String text;
  final TextStyle? style;
  const HangingText(this.text, {super.key, this.style});

  @override
  Widget build(BuildContext context) {
    final line = Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
    if (!text.startsWith('„')) return line;
    final mark = TextPainter(
      text: TextSpan(
        text: '„',
        style: DefaultTextStyle.of(context).style.merge(style),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final width = mark.width;
    mark.dispose();
    return Transform.translate(offset: Offset(-width, 0), child: line);
  }
}

/// Stands where something is still loading. Short waits show nothing, as a
/// ring that only flashes up makes the app look slower than it is.
class Loading extends StatefulWidget {
  final String? label;
  const Loading({super.key, this.label});

  @override
  State<Loading> createState() => _LoadingState();
}

class _LoadingState extends State<Loading> {
  static const _patience = Duration(milliseconds: 250);
  bool _long = false;
  late final Timer _timer = Timer(_patience, () {
    if (mounted) setState(() => _long = true);
  });

  @override
  void initState() {
    super.initState();
    _timer;
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Center(
    child: AnimatedOpacity(
      opacity: _long ? 1 : 0,
      duration: motion(context, 200),
      child: !_long
          ? const SizedBox.square(dimension: 36)
          : Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 16,
              children: [
                const CircularProgressIndicator(),
                if (widget.label case final label?) Text(label),
              ],
            ),
    ),
  );
}

/// Explains a button that cannot be used now. A tap on it shakes it and says
/// what is missing, instead of doing nothing at all.
class SaysWhy extends StatefulWidget {
  /// Null while the button works.
  final String? reason;
  final Widget child;

  /// Still works while the button does not, for example to put a tool away.
  final VoidCallback? onLongPress;
  const SaysWhy({
    super.key,
    required this.reason,
    required this.child,
    this.onLongPress,
  });

  @override
  State<SaysWhy> createState() => _SaysWhyState();
}

class _SaysWhyState extends State<SaysWhy> {
  final _tooltip = GlobalKey<TooltipState>();
  int _asked = 0;

  @override
  Widget build(BuildContext context) {
    final reason = widget.reason;
    return Tooltip(
      key: _tooltip,
      message: reason ?? '',
      triggerMode: TooltipTriggerMode.manual,
      showDuration: const Duration(seconds: 3),
      preferBelow: false,
      child: GestureDetector(
        behavior: reason == null
            ? HitTestBehavior.deferToChild
            : HitTestBehavior.opaque,
        onTap: reason == null
            ? null
            : () {
                setState(() => _asked++);
                _tooltip.currentState?.ensureTooltipVisible();
              },
        onLongPress: reason == null ? null : widget.onLongPress,
        child: Shake(
          trigger: _asked == 0 ? null : _asked,
          child: IgnorePointer(ignoring: reason != null, child: widget.child),
        ),
      ),
    );
  }
}

/// Copies something and shows a tick in the same place for a moment.
class CopyButton extends StatefulWidget {
  final FutureOr<void> Function() onCopy;
  final String tooltip;
  final String? label;
  final Widget icon;
  const CopyButton({
    super.key,
    required this.onCopy,
    required this.icon,
    this.tooltip = 'Kopieren',
    this.label,
  });

  @override
  State<CopyButton> createState() => _CopyButtonState();
}

class _CopyButtonState extends State<CopyButton> {
  bool _done = false;
  Timer? _timer;

  Future<void> _copy() async {
    await widget.onCopy();
    if (!mounted) return;
    setState(() => _done = true);
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => _done = false);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final icon = AnimatedSwitcher(
      duration: motion(context, 260),
      switchInCurve: Curves.easeOutBack,
      switchOutCurve: Curves.easeIn,
      transitionBuilder: (child, animation) =>
          ScaleTransition(scale: animation, child: child),
      child: _done
          ? CustomPaint(
              key: const ValueKey('kopiert'),
              size: const Size.square(20),
              painter: TickPainter(ColorScheme.of(context).primary),
            )
          : KeyedSubtree(key: const ValueKey('kopieren'), child: widget.icon),
    );
    final label = widget.label;
    if (label == null) {
      return IconButton(
        tooltip: _done ? 'Kopiert' : widget.tooltip,
        onPressed: _copy,
        icon: icon,
      );
    }
    return TextButton.icon(
      onPressed: _copy,
      icon: icon,
      label: Text(_done ? 'Kopiert' : label),
    );
  }
}

/// A tick, drawn like with a pen as far as [progress].
class TickPainter extends CustomPainter {
  final Color color;
  final double progress;
  const TickPainter(this.color, {this.progress = 1});

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(size.width * .18, size.height * .54)
      ..lineTo(size.width * .42, size.height * .78)
      ..lineTo(size.width * .84, size.height * .24);
    final metric = path.computeMetrics().first;
    canvas.drawPath(
      metric.extractPath(0, metric.length * progress.clamp(0, 1)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = max(2, size.shortestSide * .11)
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(TickPainter old) =>
      old.color != color || old.progress != progress;
}

/// The end of something larger, such as an export or a backup: a tick draws
/// itself, a few drops of ink fly off, and it goes away without being asked.
void celebrate(BuildContext context, String text) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (context) => _Celebration(
      text: text,
      onDone: () {
        if (entry.mounted) entry.remove();
      },
    ),
  );
  overlay.insert(entry);
}

class _Celebration extends StatefulWidget {
  final String text;
  final VoidCallback onDone;
  const _Celebration({required this.text, required this.onDone});

  @override
  State<_Celebration> createState() => _CelebrationState();
}

class _CelebrationState extends State<_Celebration>
    with SingleTickerProviderStateMixin {
  late final _controller =
      AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 2200),
          // It has to be readable for as long without movement too.
          animationBehavior: AnimationBehavior.preserve,
        )
        ..addStatusListener((status) {
          if (status == AnimationStatus.completed) widget.onDone();
        })
        ..forward();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    final still = motion(context, 1) == Duration.zero;
    double part(double from, double to, [Curve curve = Curves.easeOut]) => still
        ? 1
        : curve.transform(
            ((_controller.value - from) / (to - from)).clamp(0, 1),
          );
    return IgnorePointer(
      child: Center(
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) => Opacity(
            opacity: (part(0, .08) * (1 - part(.86, 1, Curves.easeIn))).clamp(
              still ? 1 : 0,
              1,
            ),
            child: Transform.scale(
              scale: .7 + .3 * part(0, .2, Curves.easeOutBack),
              child: CustomPaint(
                painter: still
                    ? null
                    : _DropsPainter(colors.primary, part(.16, .6)),
                child: Material(
                  color: colors.surfaceContainerHigh,
                  elevation: 6,
                  borderRadius: BorderRadius.circular(28),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(28, 24, 28, 22),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 12,
                      children: [
                        CustomPaint(
                          size: const Size.square(56),
                          painter: TickPainter(
                            colors.primary,
                            progress: part(.12, .34, Curves.easeInOut),
                          ),
                        ),
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            widget.text,
                            textAlign: TextAlign.center,
                            style: TextTheme.of(context).titleMedium,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DropsPainter extends CustomPainter {
  final Color color;
  final double progress;
  const _DropsPainter(this.color, this.progress);

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0 || progress >= 1) return;
    final random = Random(7), middle = size.center(Offset.zero);
    final paint = Paint()..color = color.withValues(alpha: 1 - progress);
    for (var i = 0; i < 16; i++) {
      final angle = i / 16 * 2 * pi + random.nextDouble() * .3;
      final far = size.longestSide * (.55 + random.nextDouble() * .35);
      final at =
          middle +
          Offset.fromDirection(angle, far * progress) +
          // They fall in arcs instead of flying straight on.
          Offset(0, 70 * progress * progress);
      canvas.drawCircle(
        at,
        (2 + random.nextDouble() * 4) * (1 - progress * .6),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_DropsPainter old) =>
      old.progress != progress || old.color != color;
}

/// A menu entry with more behind it. The mouse opens it by being there, and a
/// click on it leaves it open, as everywhere else on a computer.
class SubMenu extends StatefulWidget {
  final Widget? leadingIcon, trailingIcon, child;
  final MenuStyle? menuStyle;
  final List<Widget> menuChildren;
  const SubMenu({
    super.key,
    this.leadingIcon,
    this.trailingIcon,
    this.menuStyle,
    required this.menuChildren,
    required this.child,
  });

  @override
  State<SubMenu> createState() => _SubMenuState();
}

class _SubMenuState extends State<SubMenu> {
  final _menu = MenuController();
  bool _wasOpen = false;

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (event) =>
        _wasOpen = event.kind == PointerDeviceKind.mouse && _menu.isOpen,
    onPointerUp: (_) {
      if (!_wasOpen) return;
      _wasOpen = false;
      // The button closes it first.
      WidgetsBinding.instance
        ..addPostFrameCallback((_) {
          if (mounted && !_menu.isOpen) _menu.open();
        })
        ..scheduleFrame();
    },
    child: SubmenuButton(
      controller: _menu,
      leadingIcon: widget.leadingIcon,
      trailingIcon: widget.trailingIcon,
      menuStyle: widget.menuStyle,
      menuChildren: widget.menuChildren,
      child: widget.child,
    ),
  );
}

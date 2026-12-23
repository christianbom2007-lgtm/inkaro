import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Shows clearly where the keyboard is. The ring glides along with the tab key
/// and goes away with the first touch or click.
class FocusRing extends StatefulWidget {
  final Widget child;
  const FocusRing({super.key, required this.child});

  @override
  State<FocusRing> createState() => _FocusRingState();
}

class _FocusRingState extends State<FocusRing> {
  final _area = GlobalKey();
  final _place = ValueNotifier<Rect?>(null);
  bool _shown = false, _waiting = false;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
    FocusManager.instance.addListener(_follow);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    FocusManager.instance.removeListener(_follow);
    _place.dispose();
    super.dispose();
  }

  bool _onKey(KeyEvent event) {
    if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.tab) {
      _shown = true;
      _follow();
      WidgetsBinding.instance.scheduleFrame();
    }
    return false;
  }

  void _hide() {
    _shown = false;
    _place.value = null;
  }

  /// Looks again after every frame, so that the ring stays in place while the
  /// page scrolls or a window grows. Without new frames there is no work.
  void _follow() {
    if (!_shown || _waiting) return;
    _waiting = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _waiting = false;
      if (!mounted || !_shown) return;
      _place.value = _find();
      if (_place.value != null) _follow();
    });
  }

  Rect? _find() {
    final node = FocusManager.instance.primaryFocus;
    final context = node?.context;
    final area = _area.currentContext?.findRenderObject();
    if (node == null || context == null || area is! RenderBox) return null;
    // A field shows a cursor of its own, and a whole view is no button.
    if (node is FocusScopeNode ||
        context.widget is EditableText ||
        context.findAncestorWidgetOfExactType<EditableText>() != null) {
      return null;
    }
    final target = context.findRenderObject();
    if (target is! RenderBox || !target.attached || !target.hasSize) {
      return null;
    }
    final rect = MatrixUtils.transformRect(
      target.getTransformTo(area),
      Offset.zero & target.size,
    );
    final size = area.size;
    if (rect.width * rect.height > size.width * size.height / 3) return null;
    return rect.overlaps(Offset.zero & size) ? rect.inflate(3) : null;
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: (_) => _hide(),
    child: Stack(
      key: _area,
      fit: StackFit.passthrough,
      children: [
        widget.child,
        Positioned.fill(
          child: IgnorePointer(
            child: ExcludeSemantics(
              child: ValueListenableBuilder(
                valueListenable: _place,
                builder: (context, place, _) => place == null
                    ? const SizedBox.shrink()
                    : TweenAnimationBuilder(
                        tween: RectTween(end: place),
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 140),
                        curve: Curves.easeOutCubic,
                        builder: (context, rect, _) => CustomPaint(
                          painter: _RingPainter(
                            rect ?? place,
                            ColorScheme.of(context).primary,
                            ColorScheme.of(context).surface,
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

class _RingPainter extends CustomPainter {
  final Rect rect;
  final Color color, edge;
  const _RingPainter(this.rect, this.color, this.edge);

  @override
  void paint(Canvas canvas, Size size) {
    final radius = Radius.circular((rect.shortestSide / 2).clamp(4, 12));
    // Two tones, so that it can be seen on every ground.
    for (final (grow, width, tone) in [(1.5, 1.5, edge), (0.0, 2.5, color)]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect.inflate(grow), radius),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..color = tone,
      );
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.rect != rect || old.color != color || old.edge != edge;
}

import 'package:butterfly/widgets/motion.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:material_ui/material_ui.dart';

/// A card that is pushed aside with the thumb: to the right if it was known, to
/// the left to see it again.
class SwipeToRate extends StatefulWidget {
  final bool enabled;
  final VoidCallback onLeft, onRight;
  final Widget child;
  const SwipeToRate({
    super.key,
    required this.enabled,
    required this.onLeft,
    required this.onRight,
    required this.child,
  });

  @override
  State<SwipeToRate> createState() => _SwipeToRateState();
}

class _SwipeToRateState extends State<SwipeToRate> {
  double _way = 0;
  bool _held = false;

  void _end(DragEndDetails details) {
    final far = MediaQuery.sizeOf(context).width * .28;
    final speed = details.primaryVelocity ?? 0;
    final way = _way;
    setState(() {
      _held = false;
      _way = 0;
    });
    // A quick push counts as well, but only in the direction of the way.
    if (way > far || way > 24 && speed > 700) {
      widget.onRight();
    } else if (way < -far || way < -24 && speed < -700) {
      widget.onLeft();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    final right = _way > 0;
    return GestureDetector(
      onHorizontalDragStart: widget.enabled
          ? (_) => setState(() => _held = true)
          : null,
      onHorizontalDragUpdate: widget.enabled
          ? (e) => setState(() => _way += e.delta.dx)
          : null,
      onHorizontalDragEnd: widget.enabled ? _end : null,
      onHorizontalDragCancel: widget.enabled
          ? () => setState(() {
              _held = false;
              _way = 0;
            })
          : null,
      child: AnimatedContainer(
        duration: _held ? Duration.zero : motion(context, 220),
        curve: Curves.easeOutCubic,
        transformAlignment: Alignment.bottomCenter,
        transform: Matrix4.translationValues(_way, 0, 0)..rotateZ(_way / 2600),
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            widget.child,
            Positioned(
              top: 18,
              left: right ? 18 : null,
              right: right ? null : 18,
              child: IgnorePointer(
                child: Opacity(
                  opacity: (_way.abs() / 90).clamp(0, 1),
                  child: Chip(
                    backgroundColor: right
                        ? colors.primary
                        : colors.surfaceContainerHighest,
                    avatar: PhosphorIcon(
                      right
                          ? PhosphorIconsLight.check
                          : PhosphorIconsLight.arrowCounterClockwise,
                      color: right ? colors.onPrimary : colors.onSurface,
                    ),
                    label: Text(
                      right ? 'Gewusst' : 'Nochmal',
                      style: TextStyle(
                        color: right ? colors.onPrimary : colors.onSurface,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

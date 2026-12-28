import 'dart:async';
import 'dart:math';

import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly/cubits/transform.dart';
import 'package:butterfly/services/page_strip.dart';
import 'package:butterfly/widgets/look.dart';
import 'package:butterfly/widgets/motion.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

/// A grip at the right edge that runs through the whole notebook in one pull.
///
/// It is only there while pages move, or when the mouse comes near. Whoever
/// writes never has it under the hand.
class PageJump extends StatefulWidget {
  final DocumentLoadSuccess state;
  const PageJump({super.key, required this.state});

  /// With fewer pages scrolling is just as quick.
  static const fewest = 5;

  @override
  State<PageJump> createState() => _PageJumpState();
}

class _PageJumpState extends State<PageJump> {
  static const _grip = Size(44, 64);

  Timer? _hide;
  bool _shown = false;
  double? _pulled;
  int _place = 0;
  Offset _last = Offset.zero;

  PageStrip? get _strip => context.read<DocumentBloc>().transformCubit.strip;

  @override
  void dispose() {
    _hide?.cancel();
    super.dispose();
  }

  void _show() {
    if (!_shown) setState(() => _shown = true);
    _hide?.cancel();
    _hide = Timer(const Duration(milliseconds: 1500), () {
      if (mounted && _pulled == null) setState(() => _shown = false);
    });
  }

  void _moved(CameraTransform camera) {
    final strip = _strip;
    if (strip == null || !strip.active) return;
    final way = ((camera.position - _last) * camera.size).dy.abs();
    _last = camera.position;
    if (_pulled != null) return;
    final middle = strip.viewport.center(Offset.zero);
    final place = strip.indexAt(camera.localToGlobal(middle));
    if (place != _place) setState(() => _place = place);
    if (way > 6) _show();
  }

  void _pull(double value) {
    final strip = _strip;
    if (strip == null) return;
    final place = value.clamp(0.0, 1.0), last = strip.count - 1;
    final target = (place * last).round();
    if (_pulled == null || target != (_pulled! * last).round()) {
      HapticFeedback.selectionClick();
      strip.want(target);
    }
    setState(() => _pulled = place);
  }

  void _letGo() {
    final strip = _strip, pulled = _pulled;
    setState(() => _pulled = null);
    _show();
    if (strip == null || pulled == null) return;
    final target = (pulled * (strip.count - 1)).round();
    _place = target;
    strip.go(target);
  }

  @override
  Widget build(BuildContext context) {
    final strip = _strip;
    if (strip == null || !strip.active || strip.count < PageJump.fewest) {
      return const SizedBox.shrink();
    }
    final last = strip.count - 1;
    final target = _pulled == null
        ? min(_place, last)
        : (_pulled! * last).round();
    final colors = ColorScheme.of(context);
    final insets = strip.insets;
    return BlocListener<TransformCubit, CameraTransform>(
      bloc: context.read<DocumentBloc>().transformCubit,
      listener: (_, camera) => _moved(camera),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          0,
          insets.top + 8,
          max(0, insets.right - 16),
          insets.bottom + 24,
        ),
        child: LayoutBuilder(
          builder: (context, size) {
            final way = max(1.0, size.maxHeight - _grip.height);
            final top = (_pulled ?? target / last) * way;
            return Stack(
              children: [
                // The mouse finds it at the edge, touch passes through.
                Positioned(
                  right: 0,
                  top: 0,
                  bottom: 0,
                  width: 28,
                  child: MouseRegion(
                    opaque: false,
                    hitTestBehavior: HitTestBehavior.translucent,
                    onHover: (_) => _show(),
                    child: const IgnorePointer(child: SizedBox.expand()),
                  ),
                ),
                if (_pulled != null)
                  Positioned(
                    key: const ValueKey('glimpse'),
                    right: _grip.width + 12,
                    top: (top + _grip.height / 2 - 130).clamp(
                      0.0,
                      max(0.0, size.maxHeight - 260),
                    ),
                    child: _Glimpse(strip: strip, index: target),
                  ),
                AnimatedPositioned(
                  // Stays the same while the glimpse comes and goes.
                  key: const ValueKey('grip'),
                  duration: motion(context, _pulled == null ? 160 : 0),
                  curve: Curves.easeOut,
                  right: 0,
                  top: top,
                  width: _grip.width,
                  height: _grip.height,
                  child: IgnorePointer(
                    ignoring: !_shown,
                    child: AnimatedSlide(
                      offset: Offset(_shown ? 0 : .6, 0),
                      duration: motion(context, 180),
                      curve: Curves.easeOutCubic,
                      child: AnimatedOpacity(
                        opacity: _shown ? 1 : 0,
                        duration: motion(context, 180),
                        child: Semantics(
                          container: true,
                          slider: true,
                          label: 'Durch die Seiten springen',
                          value: 'Seite ${target + 1} von ${strip.count}',
                          increasedValue:
                              'Seite ${min(target + 2, strip.count)}',
                          decreasedValue: 'Seite ${max(target, 1)}',
                          onIncrease: target < last
                              ? () => strip.go(target + 1)
                              : null,
                          onDecrease: target > 0
                              ? () => strip.go(target - 1)
                              : null,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            dragStartBehavior: DragStartBehavior.down,
                            onVerticalDragStart: (_) => _pull(top / way),
                            onVerticalDragUpdate: (details) => _pull(
                              (_pulled ?? top / way) + details.delta.dy / way,
                            ),
                            onVerticalDragEnd: (_) => _letGo(),
                            onVerticalDragCancel: () =>
                                setState(() => _pulled = null),
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: AnimatedContainer(
                                duration: motion(context, 140),
                                curve: Curves.easeOutBack,
                                width: _pulled == null ? 6 : 12,
                                height: _pulled == null ? 48 : 56,
                                margin: const EdgeInsets.only(right: 6),
                                decoration: BoxDecoration(
                                  color: _pulled == null
                                      ? colors.onSurfaceVariant
                                      : colors.primary,
                                  borderRadius: BorderRadius.circular(6),
                                  boxShadow: const [
                                    BoxShadow(
                                      color: Color(0x55000000),
                                      blurRadius: 6,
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
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// The page that letting go would open.
class _Glimpse extends StatelessWidget {
  final PageStrip strip;
  final int index;
  const _Glimpse({required this.strip, required this.index});

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: TweenAnimationBuilder(
      tween: Tween<double>(begin: .85, end: 1),
      duration: motion(context, 160),
      curve: Curves.easeOutBack,
      builder: (context, scale, child) => Transform.scale(
        scale: scale,
        alignment: Alignment.centerRight,
        child: child,
      ),
      child: GlassCard(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              ListenableBuilder(
                listenable: strip,
                builder: (context, _) => SizedBox.fromSize(
                  size: applyBoxFit(
                    BoxFit.contain,
                    strip.sizeOf(index) ?? const Size(210, 297),
                    const Size(220, 200),
                  ).destination,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: CustomPaint(
                      painter: _GlimpsePainter(
                        strip,
                        index,
                        ColorScheme.of(context),
                      ),
                    ),
                  ),
                ),
              ),
              Text(
                'Seite ${index + 1} von ${strip.count}',
                style: TextTheme.of(context).labelLarge?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _GlimpsePainter extends CustomPainter {
  final PageStrip strip;
  final int index;
  final ColorScheme colors;
  _GlimpsePainter(this.strip, this.index, this.colors);

  @override
  void paint(Canvas canvas, Size size) =>
      strip.paintSmall(canvas, index, Offset.zero & size, colors);

  // The picture of the page may have arrived.
  @override
  bool shouldRepaint(_GlimpsePainter old) => true;
}

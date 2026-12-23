import 'dart:math';
import 'dart:ui' as ui;

import 'package:butterfly/models/kit.dart';
import 'package:butterfly/services/own_pictures.dart';
import 'package:butterfly/widgets/look.dart';
import 'package:material_ui/material_ui.dart';

/// What lies behind everything: one colour, a pattern or an own picture. The
/// colour of the design always lies over it, so that text stays readable.
class BackdropGround extends StatelessWidget {
  final Color ground;
  final Widget? child;

  /// Text stands right on it, so it has to be calmer.
  final bool calm;
  const BackdropGround({
    super.key,
    required this.ground,
    this.calm = false,
    this.child,
  });

  @override
  Widget build(BuildContext context) {
    final kit = Look.of(context)?.kit ?? const Kit();
    if (kit.backdrop == Backdrop.plain) {
      return ColoredBox(color: ground, child: child ?? const SizedBox.expand());
    }
    return Stack(
      fit: StackFit.passthrough,
      children: [
        Positioned.fill(
          child: RepaintBoundary(
            child: ValueListenableBuilder(
              valueListenable: OwnPicture.backdrop,
              builder: (context, picture, _) => CustomPaint(
                painter: BackdropPainter(
                  backdrop: kit.backdrop,
                  strength: kit.backdropStrength * (calm ? .5 : 1),
                  ground: ground,
                  colors: ColorScheme.of(context),
                  picture: picture,
                ),
                child: const SizedBox.expand(),
              ),
            ),
          ),
        ),
        ?child,
      ],
    );
  }
}

class BackdropPainter extends CustomPainter {
  final Backdrop backdrop;
  final double strength;
  final Color ground;
  final ColorScheme colors;
  final ui.Image? picture;

  /// Patterns are drawn smaller in a small picture of the app.
  final double scale;
  const BackdropPainter({
    required this.backdrop,
    required this.strength,
    required this.ground,
    required this.colors,
    this.picture,
    this.scale = 1,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final all = Offset.zero & size;
    canvas
      ..save()
      ..clipRect(all)
      ..drawRect(all, Paint()..color = ground);
    final accent = colors.primaryContainer;
    final line = Paint()
      ..color = accent.withValues(alpha: .1 + .5 * strength)
      ..strokeWidth = 1 * scale
      ..style = PaintingStyle.stroke;
    final step = 28.0 * scale;
    switch (backdrop) {
      case Backdrop.plain:
        break;
      case Backdrop.gradient:
        final shift = Offset(size.width, size.height);
        canvas.drawRect(
          all,
          Paint()
            ..shader = ui.Gradient.linear(
              Offset.zero,
              shift,
              [
                accent.withValues(alpha: .7 * strength),
                accent.withValues(alpha: 0),
                colors.tertiary.withValues(alpha: .55 * strength),
              ],
              const [0, .55, 1],
            ),
        );
      case Backdrop.dots:
        canvas.drawPoints(
          ui.PointMode.points,
          [
            for (var y = step / 2; y < size.height; y += step)
              for (var x = step / 2; x < size.width; x += step) Offset(x, y),
          ],
          line
            ..strokeWidth = 3 * scale
            ..strokeCap = StrokeCap.round,
        );
      case Backdrop.squares:
        canvas.drawPoints(ui.PointMode.lines, [
          for (var y = step; y < size.height; y += step) ...[
            Offset(0, y),
            Offset(size.width, y),
          ],
          for (var x = step; x < size.width; x += step) ...[
            Offset(x, 0),
            Offset(x, size.height),
          ],
        ], line..color = line.color.withValues(alpha: line.color.a * .5));
      case Backdrop.waves:
        for (var row = 0; row < 5; row++) {
          final top = size.height * (.35 + row * .15);
          final path = Path()..moveTo(0, size.height);
          for (var i = 0; i <= 48; i++) {
            final t = i / 48;
            path.lineTo(
              size.width * t,
              top +
                  sin(t * pi * 2 * (1 + row * .18) + row * 1.3) *
                      size.height *
                      .06,
            );
          }
          path
            ..lineTo(size.width, size.height)
            ..close();
          canvas.drawPath(
            path,
            Paint()..color = accent.withValues(alpha: .05 + .13 * strength),
          );
        }
      case Backdrop.picture:
        final picture = this.picture;
        if (picture == null) break;
        paintImage(
          canvas: canvas,
          rect: all,
          image: picture,
          fit: BoxFit.cover,
          filterQuality: FilterQuality.medium,
        );
        canvas.drawRect(
          all,
          Paint()..color = ground.withValues(alpha: 1 - .85 * strength),
        );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(BackdropPainter old) =>
      old.backdrop != backdrop ||
      old.strength != strength ||
      old.ground != ground ||
      old.colors != colors ||
      old.picture != picture ||
      old.scale != scale;
}

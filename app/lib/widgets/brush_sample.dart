import 'dart:math';

import 'package:butterfly/renderers/brush.dart';
import 'package:butterfly/renderers/renderer.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:dart_leap/dart_leap.dart';
import 'package:material_ui/material_ui.dart';

/// A stroke that gets firmer and leans over towards its end, drawn just like
/// on the page.
class BrushSample extends StatefulWidget {
  final PenProperty property;

  /// Null takes the colour of the pen.
  final Color? color;
  final double height;
  const BrushSample(this.property, {super.key, this.color, this.height = 64});

  @override
  State<BrushSample> createState() => _BrushSampleState();
}

class _BrushSampleState extends State<BrushSample> {
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(BrushSample old) {
    super.didUpdateWidget(old);
    if (old.property.tip != widget.property.tip) _load();
  }

  Future<void> _load() async {
    final tip = widget.property.tip;
    if (tip == null || BrushPainter.isReady(tip)) return;
    await BrushPainter.load(tip);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      size: Size(double.infinity, widget.height),
      painter: _SamplePainter(widget.property, widget.color, _ready),
    ),
  );

  bool get _ready => switch (widget.property.tip) {
    final tip? => BrushPainter.isReady(tip),
    _ => true,
  };
}

class _SamplePainter extends CustomPainter {
  final PenProperty property;
  final Color? color;
  final bool ready;
  const _SamplePainter(this.property, this.color, this.ready);

  @override
  void paint(Canvas canvas, Size size) {
    if (!ready || size.isEmpty) return;
    final width = min(property.strokeWidth, size.height * .42);
    final margin = min(width, size.width * .2) + 4;
    final renderer = PenRenderer(
      PenElement(
        zoom: 1,
        points: [
          for (var i = 0; i <= 40; i++)
            PathPoint(
              margin + (size.width - margin * 2) * i / 40,
              size.height / 2 -
                  sin(i / 40 * pi * 2) * (size.height - width) * .28,
              .15 + .75 * i / 40,
              property.tip == null ? null : max(0, i - 26) / 26,
            ),
        ],
        property: property.copyWith(
          strokeWidth: width,
          fillPaint: ElementPaint.solid(color: SRGBColor.transparent),
          paint: switch (color) {
            final color? => ElementPaint.solid(
              color: SRGBColor(color.toARGB32()),
            ),
            _ => property.paint,
          },
        ),
      ),
    );
    canvas
      ..save()
      ..clipRect(Offset.zero & size);
    renderer.draw(canvas);
    canvas.restore();
    renderer.dispose();
  }

  @override
  bool shouldRepaint(_SamplePainter old) =>
      old.property != property || old.color != color || old.ready != ready;
}

import 'dart:math';

import 'package:barcode/barcode.dart';
import 'package:butterfly/services/logger.dart';
import 'package:material_ui/material_ui.dart';

/// The black squares of a QR code. Null if [text] does not fit into one.
List<BarcodeBar>? qrBarsOf(String text) {
  try {
    return Barcode.qrCode(errorCorrectLevel: BarcodeQRCorrectionLevel.low)
        .make(text, width: 1000, height: 1000)
        .whereType<BarcodeBar>()
        .where((bar) => bar.black)
        .toList();
  } catch (error) {
    talker.warning('QR-Code', error);
    return null;
  }
}

/// A QR code on white, sharp enough for the camera of another device.
class QrPicture extends StatelessWidget {
  final List<BarcodeBar> bars;
  final String label;
  final double size;
  const QrPicture(this.bars, {super.key, required this.label, this.size = 360});

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    child: Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size / 18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: CustomPaint(
        painter: _CodePainter(bars, MediaQuery.devicePixelRatioOf(context)),
      ),
    ),
  );
}

class _CodePainter extends CustomPainter {
  final List<BarcodeBar> bars;
  final double pixels;
  const _CodePainter(this.bars, this.pixels);

  @override
  void paint(Canvas canvas, Size size) {
    // Squares of whole pixels are all equally large and sharp.
    final module = bars.map((bar) => bar.width).reduce(min);
    final count = (1000 / module).round();
    final square =
        max(1, (size.width * pixels / count).floorToDouble()) / pixels;
    final edge =
        ((size.width - square * count) / 2 * pixels).roundToDouble() / pixels;
    double at(double value) => edge + (value / module).round() * square;
    final paint = Paint()
      ..color = Colors.black
      ..isAntiAlias = false;
    for (final bar in bars) {
      canvas.drawRect(
        Rect.fromLTRB(
          at(bar.left),
          at(bar.top),
          at(bar.left + bar.width),
          at(bar.top + bar.height),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_CodePainter old) =>
      old.bars != bars || old.pixels != pixels;
}

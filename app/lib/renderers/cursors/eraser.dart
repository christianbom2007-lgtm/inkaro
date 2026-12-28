import 'package:butterfly/cubits/transform.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/cursor.dart';
import '../renderer.dart';

class EraserInfo {
  final double strokeWidth;

  /// The ink stays. The cursor shows it, so nobody wonders why.
  final bool onlyMarkers;

  EraserInfo(this.strokeWidth, {this.onlyMarkers = false});
  EraserInfo.fromEraser(EraserTool tool, {this.onlyMarkers = false})
    : strokeWidth = tool.strokeWidth;
}

class EraserCursor extends Renderer<ToolCursorData<EraserInfo>> {
  EraserCursor(super.element);

  @override
  void build(
    Canvas canvas,
    Size size,
    NoteData document,
    DocumentPage page,
    DocumentInfo info,
    CameraTransform transform, [
    ColorScheme? colorScheme,
    bool foreground = false,
  ]) {
    final radius = element.tool.strokeWidth;
    final position = transform.localToGlobal(element.position);
    if (element.tool.onlyMarkers) {
      canvas.drawCircle(
        position,
        radius,
        Paint()..color = const Color(0x55FFD54A),
      );
    }
    // Keep both edges visible over light, dark, and transparent backgrounds,
    // even when the document is zoomed out.
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..color = const Color(0x80FFFFFF)
      ..strokeWidth = 2.5 / transform.size;
    canvas.drawCircle(position, radius, paint);
    canvas.drawCircle(
      position,
      radius,
      paint
        ..color = const Color(0xCC1F222B)
        ..strokeWidth = 1 / transform.size,
    );
  }
}

import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:barcode/barcode.dart';
import 'package:butterfly/models/paper.dart';
import 'package:zxing2/qrcode.dart';

/// Where a printed sheet belongs. It is written on the sheet as a QR code.
class const PageCode({
  required final String path,

  /// The name of the page. Its id changes when pages are moved.
  required final String page,
}) {
  static const scheme = 'inkaro', _host = 'blatt';

  static PageCode? parse(String text) {
    final uri = Uri.tryParse(text);
    if (uri == null || uri.scheme != scheme || uri.host != _host) return null;
    return fromQuery(uri.queryParameters);
  }

  static PageCode? fromQuery(Map<String, String> query) {
    final path = query['h'], page = query['s'];
    // Only names inside the folder with the notes are meant, nothing else.
    if (path == null ||
        page == null ||
        path.isEmpty ||
        path.length > 500 ||
        path.split('/').contains('..')) {
      return null;
    }
    return PageCode(path: path, page: page);
  }

  String get name => path.split('/').last.replaceFirst(RegExp(r'\.bfly$'), '');

  @override
  String toString() => '$scheme://$_host?h=${_short(path)}&s=${_short(page)}';

  /// Every sign less makes the squares larger and easier to read.
  static String _short(String value) =>
      Uri.encodeQueryComponent(value)
          .replaceAll('%2F', '/')
          .replaceAll('%2C', ',');
}

/// Side length on paper. A phone still reads it from a normal distance.
const pageCodeSize = 22 * unitsPerMm;

/// Puts [code] into the upper right corner of a finished picture of a sheet.
/// [scale] is the number of pixels per unit of the page.
Future<ui.Image> drawPageCode(
  ui.Image image,
  PageCode code,
  double scale,
) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder)
    ..drawImage(image, ui.Offset.zero, ui.Paint());
  final bars = Barcode.qrCode()
      .make('$code', width: 1000, height: 1000)
      .whereType<BarcodeBar>()
      .where((bar) => bar.black)
      .toList();
  final module = bars.map((bar) => bar.width).reduce(min);
  final count = (1000 / module).round();
  // Small sheets get a smaller one, it must never be larger than a sixth.
  // Whole pixels keep all squares equally large.
  final square = max(
    1.0,
    (min(pageCodeSize * scale, image.width / 6) / count).floorToDouble(),
  );
  final size = square * count;
  final edge = size / 6;
  final area = ui.Rect.fromLTWH(image.width - size - edge, edge, size, size);
  canvas
    ..translate(area.left, area.top)
    // Readers need a light rim, also on dark paper.
    ..drawRRect(
      ui.RRect.fromRectAndRadius(
        (ui.Offset.zero & area.size).inflate(edge * .7),
        ui.Radius.circular(edge * .5),
      ),
      ui.Paint()..color = const ui.Color(0xFFFFFFFF),
    );
  final black = ui.Paint()
    ..color = const ui.Color(0xFF000000)
    ..isAntiAlias = false;
  double at(double value) => (value / module).round() * square;
  for (final bar in bars) {
    canvas.drawRect(
      ui.Rect.fromLTRB(
        at(bar.left),
        at(bar.top),
        at(bar.left + bar.width),
        at(bar.top + bar.height),
      ),
      black,
    );
  }
  final picture = recorder.endRecording();
  try {
    return await picture.toImage(image.width, image.height);
  } finally {
    picture.dispose();
  }
}

/// Looks for a code in the background. It is a function of its own so that
/// nothing but the picture goes there.
Future<PageCode?> findPageCode(Uint8List rgba, int width, int height) =>
    Isolate.run(() => readPageCode((rgba, width, height)));

/// Reads the code of a sheet from a picture, or null if none is on it.
PageCode? readPageCode((Uint8List rgba, int width, int height) picture) {
  final (rgba, width, height) = picture;
  final pixels = Int32List(width * height);
  for (var i = 0; i < pixels.length; i++) {
    pixels[i] =
        0xFF000000 | rgba[i * 4] << 16 | rgba[i * 4 + 1] << 8 | rgba[i * 4 + 2];
  }
  try {
    final result = QRCodeReader().decode(
      BinaryBitmap(HybridBinarizer(RGBLuminanceSource(width, height, pixels))),
      hints: DecodeHints()..put(DecodeHintType.tryHarder),
    );
    return PageCode.parse(result.text);
  } catch (_) {
    // Nothing there, too blurred or cut off.
    return null;
  }
}

import 'dart:math';
import 'dart:ui' as ui;

import 'package:butterfly/services/page_code.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const code = PageCode(
    path: 'Uni/3. Semester/Übungen & Lösungen.bfly',
    page: 'Seite 12',
  );

  test('der Text findet hin und zurück', () {
    final read = PageCode.parse('$code')!;
    expect(read.path, code.path);
    expect(read.page, code.page);
    expect(read.name, 'Übungen & Lösungen');
  });

  test('fremde und böse Codes tun nichts', () {
    for (final text in [
      '',
      'https://example.com/?h=a&s=b',
      'inkaro://anderes/?h=a.bfly&s=b',
      'inkaro://blatt/?h=a.bfly',
      'inkaro://blatt/?h=..%2F..%2Fgeheim.bfly&s=b',
      'inkaro://blatt/?h=&s=b',
      '%%%',
    ]) {
      expect(PageCode.parse(text), isNull, reason: text);
    }
  });

  /// A photo of the printed sheet: smaller, turned and with uneven light.
  Future<PageCode?> photograph(
    ui.Color paper, {
    required double turn,
    required double size,
  }) async {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawColor(paper, ui.BlendMode.src);
    final sheet = await recorder.endRecording().toImage(1588, 2246);
    final printed = await drawPageCode(sheet, code, 2);
    final photo = ui.PictureRecorder();
    ui.Canvas(photo)
      ..drawColor(const ui.Color(0xFF6B5D4F), ui.BlendMode.src)
      ..translate(1200, 1200)
      ..rotate(turn)
      ..scale(size)
      ..translate(-794, -1123)
      ..drawImage(
        printed,
        ui.Offset.zero,
        ui.Paint()..filterQuality = ui.FilterQuality.medium,
      )
      ..drawRect(
        const ui.Rect.fromLTWH(0, 0, 1588, 2246),
        ui.Paint()
          ..shader = ui.Gradient.linear(
            ui.Offset.zero,
            const ui.Offset(1588, 0),
            const [ui.Color(0x00000000), ui.Color(0x66000000)],
          ),
      );
    final image = await photo.endRecording().toImage(2400, 2400);
    final bytes = await image.toByteData();
    return readPageCode((bytes!.buffer.asUint8List(), 2400, 2400));
  }

  test('wird vom Foto des Ausdrucks gelesen, schräg und im Schatten', () async {
    for (final paper in const [ui.Color(0xFFFFFFFF), ui.Color(0xFF1F2126)]) {
      for (final turn in [0.0, .12, -.3, pi / 2, pi]) {
        final read = await photograph(paper, turn: turn, size: .9);
        expect('$read', '$code', reason: '$paper, $turn');
      }
    }
  });

  test('ein Bild ohne Code gibt nichts', () async {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawColor(const ui.Color(0xFFFFFFFF), ui.BlendMode.src);
    final image = await recorder.endRecording().toImage(300, 300);
    final bytes = await image.toByteData();
    expect(readPageCode((bytes!.buffer.asUint8List(), 300, 300)), isNull);
  });
}

import 'dart:math';
import 'dart:ui' as ui;

import 'package:butterfly/dialogs/photo_editor.dart';
import 'package:butterfly/services/photo.dart';
import 'package:butterfly/views/image_tools.dart';
import 'package:butterfly/views/scanner.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

const _half = Corners([
  Offset(.5, 0),
  Offset(1, 0),
  Offset(1, 1),
  Offset(.5, 1),
]);

ImageElement _image({double rotation = 0, double scaleX = 2}) =>
    PadElement.image(
      source: 'alt',
      width: 100,
      height: 50,
      rotation: rotation,
      position: Point(scaleX < 0 ? 210 : 10, 20),
      constraints: ElementConstraints.scaled(scaleX: scaleX, scaleY: 2),
    ) as ImageElement;

ImageElement _cut(ImageElement element) => placeCrop(
  element,
  bounds: const Rect.fromLTWH(10, 20, 200, 100),
  original: const Size(100, 50),
  corners: _half,
  quarterTurns: 0,
  cut: const Size(50, 50),
  source: 'neu',
);

Future<Pixels> _photo() async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawPaint(Paint()..color = const Color(0xFF5A3B22));
  canvas.drawPath(
    Path()..addPolygon(const [
      Offset(160, 45),
      Offset(465, 75),
      Offset(540, 410),
      Offset(65, 370),
    ], true),
    Paint()..color = const Color(0xFFE9E4D6),
  );
  final image = await recorder.endRecording().toImage(600, 450);
  return Pixels.fromImage(image);
}

void main() {
  test('der Ausschnitt bleibt an seiner Stelle', () {
    final cut = _cut(_image());
    expect(cut.position, const Point(110.0, 20.0));
    final size = cut.constraints! as ScaledElementConstraints;
    expect((size.scaleX * cut.width, size.scaleY * cut.height), (100, 100));
  });

  test('auch bei gespiegelten und gedrehten Bildern', () {
    // Mirrored, the right half of the file lies on the left.
    final mirrored = _cut(_image(scaleX: -2));
    expect(mirrored.position, const Point(110.0, 20.0));
    expect(
      (mirrored.constraints! as ScaledElementConstraints).scaleX,
      isNegative,
    );
    // Turned by 90 degrees, the right half lies below.
    final turned = _cut(_image(rotation: 90));
    expect(turned.position.x + 50, closeTo(110, 1e-6));
    expect(turned.position.y + 50, closeTo(120, 1e-6));
  });

  test('kopiert nur den Text im Ausschnitt', () {
    final text = PdfPageRawText('ab\ncd', [
      const PdfRect(10, 95, 15, 85),
      const PdfRect(60, 95, 65, 85),
      const PdfRect(65, 95, 65, 85),
      const PdfRect(10, 35, 15, 25),
      const PdfRect(60, 35, 65, 25),
    ]);
    const page = Size(100, 100);
    expect(textInPart(text, page, const Rect.fromLTRB(0, 0, 1, 1)), 'ab\ncd');
    expect(textInPart(text, page, const Rect.fromLTRB(0, 0, .5, .5)), 'a');
    expect(textInPart(text, page, const Rect.fromLTRB(.5, .5, 1, 1)), 'd');
  });

  test('ein Scan wird eine Seite in A4 zum Schreiben', () {
    final sheet = ScannedSheet(
      Uint8List(3),
      'jpg',
      1000,
      2000,
      ScanLook.document,
    );
    final page = sheet.toPage('Scan 1');
    final area = page.areas.single;
    expect(area.height / area.width, closeTo(297 / 210, .01));
    final element = page.layers.single.content.single as ImageElement;
    final scale = (element.constraints! as ScaledElementConstraints).scaleX;
    expect(element.height * scale, closeTo(area.height, .01));
    expect(
      element.position.x + element.width * scale / 2,
      closeTo(area.width / 2, .01),
    );
  });

  testWidgets('findet das Blatt, lässt Ecken ziehen und gibt es zurück', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final photo = (await tester.runAsync(_photo))!;
    PhotoEdit? edit;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => edit = await showPhotoEditor(
              context,
              PhotoEditor(source: photo, scan: true),
            ),
            child: const Text('los'),
          ),
        ),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 12; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    await tester.tap(find.text('los'));
    await settle();
    // The search runs beside the interface and takes longer on a busy computer.
    for (
      var i = 0;
      i < 20 && find.byKey(const ValueKey('griff0')).evaluate().isEmpty;
      i++
    ) {
      await settle();
    }
    expect(find.text('Schräges entzerren'), findsOneWidget);
    final corner = tester.getCenter(find.byKey(const ValueKey('griff0')));
    await tester.drag(
      find.byKey(const ValueKey('griff0')),
      const Offset(40, 40),
    );
    await tester.pump();
    final moved = tester.getCenter(find.byKey(const ValueKey('griff0')));
    expect(moved.dx, greaterThan(corner.dx + 15));
    await tester.tap(find.text('Blatt suchen'));
    await settle();
    expect(
      (tester.getCenter(find.byKey(const ValueKey('griff0'))) - corner)
          .distance,
      lessThan(1),
    );
    await tester.tap(find.text('Fertig'));
    await settle();
    expect(edit?.look, ScanLook.document);
    expect(edit!.corners.points[2].dx * 600, closeTo(540, 8));
    expect(edit!.corners.points[2].dy * 450, closeTo(410, 8));
    final middle =
        (edit!.result.height ~/ 2 * edit!.result.width +
            edit!.result.width ~/ 2) *
        4;
    expect(edit!.result.rgba[middle], greaterThan(245), reason: 'weiß');
    expect(edit!.result.rgba[middle + 2], greaterThan(245), reason: 'weiß');
  });
}

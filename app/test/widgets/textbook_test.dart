import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:butterfly/widgets/textbook.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const style = TextStyle(fontSize: 24, color: Color(0xFFEDEFF4));

  test('jede Stelle hat ihren Platz', () {
    for (final text in const [
      '12+3',
      '(1+2)⁄(3)',
      '2^(10)−√(2)',
      '∫(x²;0;1)',
      'logₐ(2;8)',
      'ʸ√(3;27)',
      'sin(30)',
    ]) {
      final layout = TextbookLayout(text, style);
      expect(layout.caret(0), isNotNull, reason: text);
      expect(layout.caret(text.length), isNotNull, reason: text);
      // From the start to the end and back, always to another place.
      var at = 0, steps = 0;
      for (int? next; (next = layout.step(at, 1)) != null;) {
        expect(next, greaterThan(at));
        at = next!;
        steps++;
      }
      expect(at, text.length, reason: text);
      for (int? next; (next = layout.step(at, -1)) != null;) {
        at = next!;
        steps--;
      }
      expect(at, 0, reason: text);
      expect(steps.abs(), lessThan(text.length), reason: text);
      expect(layout.size.isFinite && !layout.size.isEmpty, isTrue);
    }
  });

  test('ein Bruch ist höher als eine Zahl, oben steht der Zähler', () {
    final layout = TextbookLayout('(1)⁄(2)', style);
    expect(
      layout.size.height,
      greaterThan(TextbookLayout('1', style).size.height * 1.4),
    );
    expect(layout.caret(1)!.center.dy, lessThan(layout.caret(5)!.center.dy));
    expect(layout.nearest(Offset(20, layout.size.height)), anyOf(5, 6));
    expect(layout.nearest(const Offset(20, 0)), anyOf(1, 2));
  });

  test('auch Unsinn wird gezeichnet', () {
    final random = Random(3);
    const signs = [
      '(', ')', ';', '⁄', '^', '√', '∛', '²', '⁻¹', '1', ',', '+', '−', '∫(', //
      'Σ(', 'logₐ(', 'ʸ√(', 'd/dx(', 'abs(', 'sin⁻¹(', 'x', 'π', 'Ans', '',
    ];
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    for (var i = 0; i < 3000; i++) {
      final text = [
        for (var n = random.nextInt(14); n >= 0; n--)
          signs[random.nextInt(signs.length)],
      ].join();
      final layout = TextbookLayout(text, style);
      layout.paint(canvas, Offset.zero);
      expect(layout.size.isFinite, isTrue, reason: text);
      expect(
        layout.nearest(const Offset(30, 10)),
        inInclusiveRange(0, text.length),
      );
    }
    TextbookLayout('(' * 5000, style);
    TextbookLayout('${'(' * 30}1${')⁄(2)' * 30}', style);
    recorder.endRecording().dispose();
  });

  testWidgets('Bild', (tester) async {
    final folder = Platform.environment['BILDER'];
    if (folder == null) return;
    await tester.runAsync(() async {
      final font = FontLoader('Rechner')
        ..addFont(
          File(
            '/opt/sdk/flutter/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf',
          ).readAsBytes().then((e) => ByteData.sublistView(e)),
        );
      await font.load();
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder)
        ..scale(2)
        ..drawColor(const Color(0xFF1A1D24), BlendMode.src);
      var y = 12.0;
      for (final text in const [
        '(1+2)⁄(3)+(x²)⁄(√(2))−5',
        '√(2+(1)⁄(3))×∛(27)+ʸ√(5;32)',
        '2^(10+(1)⁄(2))+e^(−x²)+3⁻¹',
        '∫(sin(x)²;0;π)+Σ(x²;1;10)',
        'logₐ(2;8)+abs(−3)+d/dx(x³;2)',
        'sin⁻¹(0,5)+((1)⁄(2)+4)×()⁄()',
        '6√2+(5π)⁄6',
      ]) {
        final layout = TextbookLayout(
          text,
          style.copyWith(fontFamily: 'Rechner'),
        );
        layout.paint(canvas, Offset(12, y));
        y += layout.size.height + 14;
      }
      final image = await recorder.endRecording().toImage(900, (y * 2).ceil());
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$folder/lehrbuch.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(data!.buffer.asUint8List());
    });
  });
}

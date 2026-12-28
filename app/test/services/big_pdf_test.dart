import 'dart:typed_data';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:archive/archive.dart';
import 'package:butterfly/services/page_previews.dart';
import 'package:butterfly/services/page_strip.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';

/// A script with [count] pages full of text.
Uint8List _script(int count) {
  final out = BytesBuilder(), places = <int>[];
  void add(String text) => out.add(latin1.encode(text));
  void object(String content) {
    places.add(out.length);
    add('${places.length} 0 obj\n$content\nendobj\n');
  }

  add('%PDF-1.4\n');
  object('<< /Type /Catalog /Pages 2 0 R >>');
  final kids = [for (var i = 0; i < count; i++) '${4 + 2 * i} 0 R'].join(' ');
  object('<< /Type /Pages /Count $count /Kids [$kids] >>');
  object('<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>');
  for (var i = 0; i < count; i++) {
    final text = [
      'BT /F1 11 Tf 14 TL 50 790 Td',
      for (var line = 0; line < 50; line++)
        '(Seite $i, Zeile $line: Die Messung zeigt einen klaren Verlauf) Tj T*',
      'ET',
    ].join('\n');
    object(
      '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] '
      '/Resources << /Font << /F1 3 0 R >> >> /Contents ${5 + 2 * i} 0 R >>',
    );
    object('<< /Length ${text.length} >>\nstream\n$text\nendstream');
  }
  final start = out.length;
  add('xref\n0 ${places.length + 1}\n0000000000 65535 f \n');
  for (final place in places) {
    add('${'$place'.padLeft(10, '0')} 00000 n \n');
  }
  add('trailer\n<< /Size ${places.length + 1} /Root 1 0 R >>\n');
  add('startxref\n$start\n%%EOF');
  return out.takeBytes();
}

/// Guards against the empty pages that long scripts once showed while
/// scrolling. The limits are far above what a computer needs, so that only a
/// real step back trips them.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(pdfrxInitialize);

  testWidgets('300 pages of a PDF show up quickly', (tester) async {
    await tester.runAsync(() async {
      final folder = await Directory.systemTemp.createTemp('bilder');
      final open = PagePreviews.openFolder;
      PagePreviews.openFolder = () async => folder;
      addTearDown(() async {
        PagePreviews.openFolder = open;
        await folder.delete(recursive: true);
      });
      const info = DocumentInfo();
      const area = Area(width: 794, height: 1123, position: Point(0, 0));
      var (note, source) = NoteData(Archive()).importPdf(_script(300));
      for (var i = 0; i < 300; i++) {
        final page = DocumentPage(
          backgrounds: [Background.texture(texture: SurfaceTexture.pattern())],
          areas: const [area],
          layers: [
            DocumentLayer(
              id: 'a',
              content: [
                PdfElement(source: source, page: i, width: 794, height: 1123),
              ],
            ),
          ],
        );
        note = note.addPage(page, 'Seite ${i + 1}').$1;
      }
      final ids = note.getPages(true);
      expect(ids, hasLength(300));

      final previews = PagePreviews()..use(note, info);
      final drawing = Stopwatch()..start();
      for (final id in ids.take(40)) {
        final page = note.getPage(id)!;
        await previews.draw(id, page, info, sheetOf(page)?.size);
      }
      drawing.stop();
      // Not empty: the letters are there.
      final picture = await previews.of(ids[39])!.image.toByteData();
      expect(picture!.buffer.asUint32List().toSet().length, greaterThan(20));
      previews.dispose();

      final again = PagePreviews()..use(note, info);
      final loading = Stopwatch()..start();
      for (final id in ids.take(40)) {
        expect(await again.load(id), isTrue);
      }
      loading.stop();
      again.dispose();

      final drawn = drawing.elapsedMilliseconds / 40;
      final loaded = loading.elapsedMilliseconds / 40;
      debugPrint('Je Seite: $drawn ms gezeichnet, $loaded ms geladen');
      expect(drawn, lessThan(250));
      expect(loaded, lessThan(40));
    });
  });
}

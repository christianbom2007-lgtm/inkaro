import 'dart:io';

import 'package:butterfly/dialogs/new_notebook.dart';
import 'package:butterfly/models/cover.dart';
import 'package:butterfly/models/paper.dart';
import 'package:butterfly/services/note_export.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pdfrx/pdfrx.dart';

void main() {
  test('eine Seite wird mit Papier und Schrift gezeichnet', () async {
    var note = await buildNotebook('Test', Paper.standard, Cover.all.first);
    final id = note.getPages(true).last;
    final page = note.getPage(id)!;
    note = note
        .setPage(
          page.copyWith(
            layers: [
              DocumentLayer(
                id: 'l',
                content: [
                  PenElement(
                    id: 'p',
                    points: const [PathPoint(300, 303), PathPoint(500, 303)],
                    property: const PenProperty(strokeWidth: 12, thinning: 0),
                  ),
                ],
              ),
            ],
          ),
          id,
        )
        .$1;
    final result = (await renderPage(note, id, quality: 1))!;
    final image = img.decodeJpg(result.jpeg)!;
    expect(image.width, closeTo(1123, 1));
    expect(image.height, closeTo(1588, 1));
    expect(image.getPixel(400, 303).luminance, lessThan(60));
    expect(image.getPixel(20, 20).luminance, greaterThan(240));
    final red = image.getPixel(98, 30);
    expect(red.r - red.b, greaterThan(20), reason: 'roter Rand bei 26 mm');
    expect(typedText(note).first.$2, 'Test');
  }, timeout: const Timeout(Duration(seconds: 40)));

  test('Ebenen sehen auch außerhalb der Notiz so aus wie darin', () async {
    var note = await buildNotebook('Test', Paper.standard, Cover.all.first);
    final id = note.getPages(true).last;
    PenElement line(String id, double y) => PenElement(
      id: id,
      points: [PathPoint(300, y), PathPoint(500, y)],
      property: const PenProperty(strokeWidth: 12, thinning: 0),
    );
    note = note
        .setPage(
          note
              .getPage(id)!
              .copyWith(
                layers: [
                  DocumentLayer(
                    id: 'blass',
                    opacity: .2,
                    content: [line('1', 303)],
                  ),
                  DocumentLayer(id: 'weg', content: [line('2', 503)]),
                ],
              ),
          id,
        )
        .$1;
    final image = await drawPage(
      note,
      note.getPage(id)!,
      scaleFor: (_) => 1,
      invisibleLayers: {'weg'},
    );
    final data = (await image.toByteData())!;
    int light(int x, int y) => data.getUint8((y * image.width + x) * 4);
    expect(light(400, 303), inInclusiveRange(150, 235));
    expect(light(400, 503), greaterThan(235));
  }, timeout: const Timeout(Duration(seconds: 40)));

  test('unveränderte Seiten kommen aus dem alten PDF', () async {
    final folder = Directory.systemTemp.createTempSync('inkaro');
    addTearDown(() => folder.deleteSync(recursive: true));
    var note = await buildNotebook('Test', Paper.standard, Cover.all.first);
    note = note.addPage(note.getPage(note.getPages(true).last)!, 'Neu').$1;
    var drawn = 0;
    Future<void> count() async => drawn++;
    final file = File('${folder.path}/a.pdf');
    final looks = await renderPdf(note, file, between: count);
    expect(looks.size, file.lengthSync());
    expect(drawn, 3);

    final id = note.getPages(true).last;
    note = note
        .setPage(
          note
              .getPage(id)!
              .copyWith(
                layers: [const DocumentLayer(id: 'neu', name: 'x')],
              ),
          id,
        )
        .$1;
    drawn = 0;
    final second = File('${folder.path}/b.pdf');
    final now = await renderPdf(
      note,
      second,
      before: (file, NotebookPictures.fromJson(looks.toJson())!),
      between: count,
    );
    expect(drawn, 1);
    expect(now.looks.take(2), looks.looks.take(2));
    final pdf = await PdfDocument.openFile(second.path);
    addTearDown(pdf.dispose);
    expect(pdf.pages, hasLength(3));
    expect(pdf.pages.last.width, closeTo(pdf.pages[1].width, .1));

    // Somebody changed the PDF: nothing is taken from it.
    file.writeAsBytesSync([0], mode: FileMode.append);
    drawn = 0;
    await renderPdf(note, second, before: (file, looks), between: count);
    expect(drawn, 3);
  }, timeout: const Timeout(Duration(seconds: 60)));
}

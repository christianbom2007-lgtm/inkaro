import 'package:butterfly/dialogs/new_notebook.dart';
import 'package:butterfly/models/cover.dart';
import 'package:butterfly/models/paper.dart';
import 'package:butterfly/services/note_export.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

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
}

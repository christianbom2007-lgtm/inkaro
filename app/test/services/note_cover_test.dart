import 'dart:math';
import 'dart:ui' as ui;

import 'package:butterfly/models/cover.dart';
import 'package:butterfly/models/defaults.dart';
import 'package:butterfly/models/paper.dart';
import 'package:butterfly/services/note_cover.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:dart_leap/dart_leap.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

Future<ui.Image> _decode(Uint8List bytes) async =>
    (await (await ui.instantiateImageCodec(bytes)).getNextFrame()).image;

/// The colour in the middle of the picture.
Future<List<int>> _middle(Uint8List bytes) async {
  final image = await _decode(bytes);
  final data = (await image.toByteData())!.buffer.asUint8List();
  final at = (image.height ~/ 2 * image.width + image.width ~/ 2) * 4;
  return data.sublist(at, at + 3);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  DocumentPage page(int color) {
    final paper = Paper.standardDark;
    final area = paper.toArea('Blatt');
    return DocumentPage(
      backgrounds: [paper.toBackground()],
      areas: [area],
      layers: [
        DocumentLayer(
          id: 'a',
          content: [
            ShapeElement(
              id: 'b',
              secondPosition: Point(area.width, area.height),
              property: ShapeProperty(
                shape: RectangleShape(
                  fillPaint: ElementPaint.solid(color: SRGBColor(color)),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Future<NoteData> note() async {
    var note = (await DocumentDefaults.createPaperTemplate(Paper.standardDark))
        .createDocument(name: 'Skript');
    final first = note.getPages(true).first;
    note = note.addPage(page(0xFFFF0000), 'Rot').$1;
    note = note.addPage(page(0xFF0000FF), 'Blau').$1;
    return note.removePage(first);
  }

  test('zeigt die erste Seite statt des leeren Papiers', () async {
    final before = await note();
    final after = (await refreshCover(before))!;
    final picture = after.getThumbnail()!;
    expect(picture, isNot(before.getThumbnail()));
    final [r, _, b] = await _middle(picture);
    expect(r, greaterThan(200));
    expect(b, lessThan(60));
    final image = await _decode(picture);
    expect(image.width, coverWidth);
    expect(image.height, greaterThan(image.width));
    // Nothing changed, so nothing is written and nothing has to be synced.
    expect(await refreshCover(after), isNull);
    final id = after.getPages(true).first;
    final changed = after.setPage(page(0xFF00FF00), id).$1;
    expect(await refreshCover(changed), isNotNull);
  });

  test('ein Blatt im Querformat wird nicht abgeschnitten', () async {
    var wide = await note();
    final area = Area(
      name: 'Blatt',
      width: 1600,
      height: 900,
      position: const Point(0, 0),
    );
    wide = wide
        .setPage(
          page(0xFFFF0000)
              .copyWith(areas: [area])
              .mapLayers(
                (layer) => layer.copyWith(
                  content: [
                    (layer.content.single as ShapeElement).copyWith(
                      secondPosition: const Point(100, 900),
                    ),
                  ],
                ),
              ),
          wide.getPages(true).first,
        )
        .$1;
    final picture = (await refreshCover(wide))!.getThumbnail()!;
    final image = await _decode(picture);
    expect(image.width, coverWidth);
    expect(image.width / image.height, closeTo(.73, .01));
    final data = (await image.toByteData())!.buffer.asUint8List();
    // The strip at the very left of the sheet is still there.
    final at = (image.height ~/ 2 * image.width + 12) * 4;
    expect(data[at], greaterThan(200));
    expect(data[at + 2], lessThan(60));
  });

  test('ein breites Whiteboard ist ganz zu sehen', () async {
    ShapeElement square(double x) => ShapeElement(
      id: 'x$x',
      firstPosition: Point(x, 0),
      secondPosition: Point(x + 100, 100),
      property: ShapeProperty(
        shape: RectangleShape(
          fillPaint: ElementPaint.solid(color: const SRGBColor(0xFFFF0000)),
        ),
      ),
    );
    var board = await note();
    board = board
        .setPage(
          DocumentPage(
            backgrounds: [Background.texture(texture: whiteboardPaper())],
            layers: [
              DocumentLayer(id: 'a', content: [square(0), square(1500)]),
            ],
          ),
          board.getPages(true).first,
        )
        .$1;
    final image = await _decode((await refreshCover(board))!.getThumbnail()!);
    expect(image.width / image.height, closeTo(.73, .01));
    final data = (await image.toByteData())!.buffer.asUint8List();
    for (final x in [30, image.width - 30]) {
      final at = (image.height ~/ 2 * image.width + x) * 4;
      expect(data[at], greaterThan(200), reason: 'at $x');
    }
  });

  test('eine gewählte Seite bleibt gewählt, auch gespeichert', () async {
    final before = await note();
    final chosen = setCover(
      before,
      Uint8List(0),
      const CoverChoice(page: 'Blau'),
    );
    final again = NoteFile(chosen.toFile().data).load()!;
    expect(CoverChoice.of(again).page, 'Blau');
    final after = (await refreshCover(again))!;
    final [r, _, b] = await _middle(after.getThumbnail()!);
    expect(b, greaterThan(200));
    expect(r, lessThan(60));
    // Without that page the first one takes its place.
    final id = after.getPagesWithNames().firstWhere((e) => e.$1 == 'Blau').$2;
    final without = (await refreshCover(after.removePage(id)))!;
    expect((await _middle(without.getThumbnail()!)).first, greaterThan(200));
  });

  test('eigene Bilder und gestaltete Titelblätter bleiben', () async {
    final picture = await const Cover(
      CoverDesign.curve,
      CoverPalette.inkaro,
    ).toImage(coverWidth);
    final own = setCover(
      await note(),
      await coverFromPicture(picture),
      CoverChoice.own,
    );
    expect(await refreshCover(own), isNull);
    expect((await _decode(own.getThumbnail()!)).width, coverWidth);
    await expectLater(
      coverFromPicture(Uint8List.fromList([1, 2, 3])),
      throwsA(anything),
    );
  });
}

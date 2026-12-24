import 'dart:io';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:butterfly/dialogs/new_notebook.dart';
import 'package:butterfly/models/cover.dart';
import 'package:butterfly/models/paper.dart';
import 'package:butterfly/services/art.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:dart_leap/dart_leap.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

PenElement stroke(
  String id,
  double y, {
  int points = 10,
  int color = 0xFF000000,
}) => PenElement(
  id: id,
  points: [
    for (var i = 0; i < points; i++) PathPoint(200 + i * 400 / (points - 1), y),
  ],
  property: PenProperty(
    strokeWidth: 20,
    thinning: 0,
    paint: ElementPaint.solid(color: SRGBColor(color)),
  ),
);

Future<img.Image> frame(Reel reel, double at) async {
  final recorder = ui.PictureRecorder();
  reel.paint(
    Canvas(recorder),
    Size(reel.width.toDouble(), reel.height.toDouble()),
    at,
  );
  final image = await recorder.endRecording().toImage(reel.width, reel.height);
  final data = await image.toByteData();
  return img.Image.fromBytes(
    width: reel.width,
    height: reel.height,
    bytes: data!.buffer,
    numChannels: 4,
  );
}

void main() {
  test('passende Farben liegen richtig auf dem Farbkreis', () {
    final groups = Map.fromEntries([
      for (final (name, colors) in matchingColors(const Color(0xFFFF0000)))
        MapEntry(name, colors),
    ]);
    expect(groups['Gegenüber'], [
      const Color(0xFFFF0000),
      const Color(0xFF00FFFF),
    ]);
    expect(groups['Dreiklang']!.last, const Color(0xFF0000FF));
    expect(groups['Hell bis dunkel'], hasLength(5));
    // Grey still gets colours, but keeps its own steps of light.
    final grey = matchingColors(const Color(0xFF808080));
    expect(HSLColor.fromColor(grey.first.$2.last).saturation, greaterThan(.3));
    expect(HSLColor.fromColor(grey.last.$2.first).saturation, 0);
  });

  test('die Farben eines Bildes sind verschieden', () {
    final rgba = Uint8List(40 * 40 * 4);
    for (var i = 0; i < 1600; i++) {
      final color = i < 800
          ? [250, 240, 220]
          : i < 1300
          ? [30, 60, 140]
          : [220, 60, 40];
      rgba.setAll(i * 4, [...color, 255]);
    }
    final colors = colorsOfPixels(rgba, 6);
    expect(colors, hasLength(3));
    expect(colors.first, const Color(0xFFFAF0DC));
    expect(colorsOfPixels(Uint8List(16), 6), isEmpty);
  });

  group('Zeitraffer', () {
    test('jeder Strich kommt genau einmal, lange wachsen', () {
      final page = DocumentPage(
        layers: [
          DocumentLayer(
            id: 'a',
            content: [
              for (var i = 0; i < 100; i++) stroke('$i', i * 10),
              stroke('lang', 5, points: 500),
            ],
          ),
          DocumentLayer(id: 'b', content: [stroke('verborgen', 9)]),
        ],
      );
      final steps = replaySteps(page, most: 30, hidden: {'b'});
      expect(steps.length, inInclusiveRange(20, 45));
      final kept = [
        for (final step in steps)
          if (!step.passing)
            for (final e in step.page.content) e.id,
      ];
      expect(kept, [for (var i = 0; i < 100; i++) '$i', 'lang']);
      final growing = [
        for (final step in steps)
          if (step.passing) (step.page.content.single as PenElement).points,
      ];
      expect(growing.length, greaterThan(3));
      for (var i = 1; i < growing.length; i++) {
        expect(growing[i].length, greaterThan(growing[i - 1].length));
      }
      expect(replaySteps(const DocumentPage()), isEmpty);
    });

    test('die Bilder zeigen den Weg und am Ende die ganze Seite', () async {
      var note = await buildNotebook('Test', Paper.standard, Cover.all.first);
      final id = note.getPages(true).last;
      final page = note
          .getPage(id)!
          .copyWith(
            layers: [
              DocumentLayer(
                id: 'l',
                content: [
                  stroke('1', 300, color: 0xFFFF0000),
                  stroke('2', 800, color: 0xFF0000FF),
                ],
              ),
            ],
          );
      note = note.setPage(page, id).$1;
      final reel = (await filmPage(note, page, longest: 794))!;
      final scale = reel.height / 1588;
      bool has(img.Image image, double y, int channel) {
        final pixel = image.getPixel(
          (400 * scale).round(),
          (y * scale).round(),
        );
        return [pixel.r, pixel.g, pixel.b][channel] > 200 &&
            [pixel.r, pixel.g, pixel.b][2 - channel] < 60;
      }

      final start = await frame(reel, 0);
      expect(has(start, 300, 0), isFalse);
      final middle = await frame(reel, reel.length / 2);
      expect(has(middle, 300, 0), isTrue);
      expect(has(middle, 800, 2), isFalse);
      final end = await frame(reel, reel.length.toDouble());
      expect(has(end, 300, 0), isTrue);
      expect(has(end, 800, 2), isTrue);

      final bytes = await encodeReel(reel, 2);
      if (Platform.environment['BILDER'] case final folder?) {
        File('$folder/zeitraffer.gif').writeAsBytesSync(bytes);
      }
      final gif = img.decodeGif(bytes)!;
      expect(gif.numFrames, reel.length + 1);
      expect(max(gif.width, gif.height), 720);
      final last = gif.getFrame(gif.numFrames - 1);
      expect(last.frameDuration, greaterThanOrEqualTo(1900));
      reel.dispose();

      // Stopped, it gives nothing back.
      expect(await filmPage(note, page, go: (_) => false), isNull);
      final book = (await filmPages(
        note,
        current: page,
        currentName: id,
        longest: 300,
      ))!;
      expect(book.length, note.getPages(true).length);
      expect(book.pages, isTrue);
      book.dispose();
    }, timeout: const Timeout(Duration(seconds: 60)));
  });

  test('jede Ebene wird ein durchsichtiges Bild', () async {
    var note = await buildNotebook('Test', Paper.standard, Cover.all.first);
    final id = note.getPages(true).last;
    final page = note
        .getPage(id)!
        .copyWith(
          layers: [
            DocumentLayer(
              id: 'a',
              name: 'Skizze/1',
              opacity: .2,
              content: [stroke('1', 300, color: 0xFFFF0000)],
            ),
            const DocumentLayer(id: 'leer'),
            DocumentLayer(id: 'b', content: [stroke('2', 800)]),
          ],
        );
    note = note.setPage(page, id).$1;
    final zip = ZipDecoder().decodeBytes(
      (await layersAsZip(note, page, quality: 1))!,
    );
    expect(
      [for (final f in zip.files) f.name],
      ['01 Skizze1.png', '02 Ebene.png'],
    );
    final first = img.decodePng(zip.files.first.readBytes()!)!;
    expect(first.getPixel(20, 20).a, 0);
    expect(first.getPixel(400, 300).a, 255);
    expect(first.getPixel(400, 800).a, 0);
    expect(await layersAsZip(note, page.copyWith(layers: const [])), isNull);
    expect(utf8.encode(zip.files.first.name), isNotEmpty);
  }, timeout: const Timeout(Duration(seconds: 60)));
}

import 'dart:io';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:butterfly/dialogs/hand_in.dart';
import 'package:butterfly/models/paper.dart';
import 'package:butterfly/services/hand_in.dart';
import 'package:butterfly/services/light_print.dart';
import 'package:butterfly/services/note_export.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:dart_leap/dart_leap.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

PadElement _stroke(int color) => PenElement(
  points: [
    for (var x = 200.0; x < 900; x += 20) PathPoint(x, 400 + (x % 100), 1),
  ],
  property: PenProperty(
    strokeWidth: 14,
    paint: ElementPaint.solid(color: SRGBColor(color)),
  ),
);

DocumentPage _page(Paper paper, int ink) => DocumentPage(
  backgrounds: [paper.toBackground()],
  areas: [paper.toArea('Blatt')],
  layers: [
    DocumentLayer(id: 'a', content: [_stroke(ink)]),
  ],
);

NoteData _note() {
  var note = NoteData(Archive())
      .setMetadata(FileMetadata(type: NoteFileType.document, name: 'Mathe'));
  (note, _) = note.addPage(_page(Paper.standardDark, 0xFFFFFFFF), 'Seite 1');
  (note, _) = note.addPage(_page(Paper.standard, 0xFF000000), 'Seite 2');
  return note;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Schrift dreht sich mit dem Papier, Marker bleiben', () {
    expect(lightInk(0xFFFFFFFF), 0xFF000000);
    expect(lightInk(0xFF000000), 0xFFFFFFFF);
    expect(lightInk(0x66FFD60A), 0x66FFD60A);
    // A yellow pen stays yellow but can be read on white.
    final yellow = Color(lightInk(0xFFFFE45C));
    expect(yellow.computeLuminance(), lessThan(.5));
    expect(HSVColor.fromColor(yellow).hue, closeTo(50, 6));

    final light = lightPage(_page(Paper.standardDark, 0xFFFFFFFF));
    expect(isDarkPaper(light.backgrounds), isFalse);
    expect(isPaper(light.backgrounds), isTrue);
    expect(
      (light.backgrounds.single as SvgBackground).source,
      (Paper.standard.toBackground() as SvgBackground).source,
    );
    expect(
      ((light.content.single as PenElement).property.paint as SolidElementPaint)
          .color
          .value,
      0xFF000000,
    );
    final page = _page(Paper.standard, 0xFF123456);
    expect(lightPage(page), same(page));
  });

  test('der Dateiname folgt dem Muster und bleibt ein Dateiname', () {
    expect(
      const HandIn(
        name: 'Ada Muster',
        course: 'Mathe',
        title: 'Blatt 3',
      ).fileName,
      'Mathe_Blatt-3_Ada-Muster.pdf',
    );
    expect(const HandIn(course: 'Mathe').fileName, 'Mathe.pdf');
    expect(const HandIn().fileName, 'Abgabe.pdf');
    expect(
      const HandIn(
        name: '../../x',
        student: '123',
        pattern: '{nummer}/{name}{unbekannt}',
      ).fileName,
      isNot(contains('/')),
    );
  });

  testWidgets('Kopfzeile, helles Papier und die echte Blattgröße', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final note = _note();
      final id = note.getPages(true).first;
      final before = note.getRawPage(id);
      Future<ui.Image> draw(HandIn handIn) async =>
          (await handIn.drawSheet(note, id, 1, 2, quality: .5))!.image;
      Future<Color> corner(ui.Image image) async {
        final data = (await image.toByteData())!;
        final at = (image.height ~/ 100 * image.width + image.width ~/ 2) * 4;
        return Color.fromARGB(
          255,
          data.getUint8(at),
          data.getUint8(at + 1),
          data.getUint8(at + 2),
        );
      }

      final bright = await draw(
        const HandIn(name: 'Ada', course: 'Mathe', title: 'Blatt 3'),
      );
      final dark = await draw(const HandIn(light: false));
      final plain = await draw(const HandIn(numbers: false));
      expect((bright.width, bright.height), (plain.width, plain.height));
      expect((await corner(bright)).computeLuminance(), greaterThan(.95));
      expect((await corner(dark)).computeLuminance(), lessThan(.05));
      // The notebook itself is never touched.
      expect(listEquals(note.getRawPage(id), before), isTrue);
      if (Platform.environment['BILDER'] case final folder?) {
        await File('$folder/abgabe.jpg')
            .writeAsBytes(await imageToJpeg(bright));
      }
    });
  });

  testWidgets('das Fenster lässt sich ausfüllen', (tester) async {
    tester.view
      ..physicalSize = const Size(1200, 1000)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({'abgabe_name': 'Ada'});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HandInDialog(note: _note(), prefs: prefs, course: 'Mathe'),
        ),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pump(const Duration(milliseconds: 400));
    }
    expect(find.text('2 von 2 Seiten'), findsOneWidget);
    expect(find.text('Auf weißem Papier'), findsOneWidget);
    expect(find.text('Ergibt Mathe_Ada.pdf'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Seite 1'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('1 von 2 Seiten'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Seite 2'));
    await tester.pump(const Duration(seconds: 1));
    final save = find.widgetWithText(FilledButton, 'PDF speichern');
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  });
}

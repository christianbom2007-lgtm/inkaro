import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:butterfly/dialogs/page_link.dart';
import 'package:butterfly/models/cover.dart';
import 'package:butterfly/models/paper.dart';
import 'package:butterfly/services/day_page.dart';
import 'package:butterfly/services/note_export.dart';
import 'package:butterfly/services/note_map.dart';
import 'package:butterfly/services/page_previews.dart';
import 'package:butterfly/views/note_links.dart';
import 'package:archive/archive.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('eine Verknüpfung übersteht Speichern und Laden', () {
    final link = createNoteLink(
      'Uni/Ideen.bfly',
      const Point(1, 2),
      dark: true,
    );
    final loaded = PadElement.fromJson(link.toJson());
    expect(noteLinkOf(loaded), 'Uni/Ideen.bfly');
  });

  test('verschobene Notizen werden wiedergefunden, mehrdeutige nicht', () {
    const notes = ['/A.bfly', 'Uni/Ideen.bfly', 'X/B.bfly', 'Y/B.bfly'];
    expect(resolveNoteLink('Uni/Ideen.bfly', notes), 'Uni/Ideen.bfly');
    expect(resolveNoteLink('/Alt/Ideen.bfly', notes), 'Uni/Ideen.bfly');
    expect(resolveNoteLink('Z/B.bfly', notes), isNull);
    expect(resolveNoteLink('fehlt.bfly', notes), isNull);
  });

  final frame = GlobalKey();
  final folder = Directory.systemTemp.createTempSync('seitenbilder');
  tearDownAll(() => folder.deleteSync(recursive: true));

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    PagePreviews.openFolder = () async => folder;
    if (Platform.environment['BILDER'] == null) return;
    final fonts = jsonDecode(await rootBundle.loadString('FontManifest.json'));
    for (final family in fonts as List) {
      final loader = FontLoader(family['family'] as String);
      for (final font in family['fonts'] as List) {
        loader.addFont(rootBundle.load(font['asset'] as String));
      }
      await loader.load();
    }
  });

  Future<void> save(ui.Image image, String name) async {
    final to = Platform.environment['BILDER'];
    if (to == null) return;
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$to/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
  }

  NoteData book() {
    const paper = Paper.standardDark;
    final ink = inksFor(paper);
    var note = NoteData(
      Archive(),
    ).setMetadata(FileMetadata(type: NoteFileType.document, name: 'Statistik'));
    (note, _) = note.addPage(
      const Cover(CoverDesign.bell, CoverPalette.inkaro).toPage('Statistik'),
      'Titelblatt',
    );
    for (final (index, title) in [
      'Mittelwert und Median',
      'Varianz',
      'Normalverteilung',
      'Regression',
    ].indexed) {
      (note, _) = note.addPage(
        DocumentPage(
          backgrounds: [paper.toBackground()],
          areas: [paper.toArea('Blatt')],
          layers: [
            DocumentLayer(
              id: 'e$index',
              content: [
                writeOnPage(title, 60, 30, 60, ink.accent, width: 300),
                for (var line = 0; line < 6; line++)
                  writeOnPage(
                    'Beispiel ${line + 1} zu $title',
                    60,
                    70 + line * 22,
                    32,
                    ink.ink,
                    width: 300,
                  ),
              ],
            ),
          ],
        ),
        'Seite ${index + 1}',
      );
    }
    return note;
  }

  test('ein Link auf eine Seite führt auch in Obsidian dorthin', () async {
    final target = book();
    final id = target.resolvePageId('Seite 2')!;
    final link = createNoteLink(
      'Uni/Statistik.bfly',
      const Point(1, 2),
      dark: true,
      page: 'Seite 2',
    );
    final shown = await createPictureLink(
      'Uni/Statistik.bfly',
      'Seite 2',
      target,
      target.getPage(id)!,
      const Point(1, 2),
      dark: true,
    );
    for (final element in [link, shown]) {
      final loaded = PadElement.fromJson(element.toJson());
      expect(noteLinkOf(loaded), 'Uni/Statistik.bfly');
      expect(linkedPageOf(loaded), 'Seite 2');
      final (note, _) = NoteData(Archive()).setPage(
        DocumentPage(
          layers: [
            DocumentLayer(id: 'a', content: [loaded]),
          ],
        ),
        'Seite 1',
      );
      expect(
        typedText(note).single.$2,
        '[[Inkaro/Uni/Statistik#Seite 2|Statistik, Seite 2]]',
      );
      expect(readStar(('A.bfly', note.toFile().data)).links, [
        'Uni/Statistik.bfly',
      ]);
    }
    final picture = shown as ImageElement;
    final codec = await ui.instantiateImageCodec(
      UriData.parse(picture.source).contentAsBytes(),
    );
    final image = (await codec.getNextFrame()).image;
    expect(picture.width, image.width);
    await save(image, 'link-bild');
  });

  testWidgets('die Seite eines Links wird mit Bild gewählt', (tester) async {
    tester.view
      ..physicalSize = const Size(1000, 760)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final note = book();
    PageChoice? result;
    Future<void> settle() async {
      for (var i = 0; i < 30; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 60)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF2F5FD0),
            brightness: Brightness.dark,
          ),
          fontFamily: Platform.environment['BILDER'] == null
              ? null
              : 'Comfortaa',
        ),
        builder: (_, child) => RepaintBoundary(key: frame, child: child),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showPageChoice(
              context,
              name: 'Statistik',
              note: note,
            ),
            child: const Text('los'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('los'));
    await settle();
    expect(find.text('Seite 4'), findsOneWidget);
    expect(find.byType(RawImage), findsNWidgets(5));
    await tester.tap(find.byType(Switch));
    await settle();
    await tester.runAsync(() async {
      final boundary =
          frame.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await save(await boundary.toImage(pixelRatio: 2), 'link-seite');
    });
    await tester.tap(find.text('Seite 3'));
    await settle();
    expect(result, (page: 'Seite 3', picture: true));
    expect(tester.takeException(), isNull);
  });
}

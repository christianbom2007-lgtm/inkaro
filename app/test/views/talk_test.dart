import 'dart:io';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:butterfly/services/day_page.dart';
import 'package:butterfly/models/talk_notes.dart';
import 'package:butterfly/services/projector.dart';
import 'package:butterfly/views/talk.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:dart_leap/dart_leap.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _Screen extends Projector {
  final shown = <(int, int)>[];
  final points = <Offset?>[];
  bool closed = false;

  @override
  Future<void> start() async => screen.value = const ui.Size(640, 400);
  @override
  Future<bool> show(ui.Image image) async {
    shown.add((image.width, image.height));
    return true;
  }

  @override
  void point(ui.Offset? place) => points.add(place);
  @override
  Future<void> close() async => closed = true;
}

NoteData _note() {
  var note = NoteData(Archive())
      .setMetadata(FileMetadata(type: NoteFileType.document, name: 'Vortrag'));
  for (var i = 0; i < 3; i++) {
    note = note
        .setPage(
          DocumentPage(
            layers: [
              DocumentLayer(
                id: 'e$i',
                content: [
                  writeOnPage(
                    'Seite $i',
                    20,
                    20,
                    30,
                    const SRGBColor(0xFF1F2126),
                    width: 120,
                  ),
                ],
              ),
            ],
            extra: {if (i == 0) talkNotesKey: 'Begrüßen'},
          ),
          'Seite $i',
          i,
        )
        .$1;
  }
  return note;
}

void main() {
  testWidgets('Der Beamer bekommt nur die Seite, die Notizen bleiben hier', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final screen = _Screen();
    final saved = <String>[];
    final note = _note();
    Future<void> settle() async {
      for (var i = 0; i < 12; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump(const Duration(milliseconds: 60));
      }
    }

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: RepaintBoundary(
          key: const Key('bild'),
          child: TalkView(
            note: note,
            start: 0,
            projector: screen,
            onNotes: (page, text) => saved.add('$page: $text'),
          ),
        ),
      ),
    );
    await settle();
    expect(tester.takeException(), isNull);
    expect(find.text('Begrüßen'), findsOneWidget);
    expect(find.text('Seite 1 von 3'), findsOneWidget);
    expect(screen.shown, hasLength(1));

    final folder = Platform.environment['BILDER'];
    if (folder != null) {
      await tester.runAsync(() async {
        final image = await tester
            .renderObject<RenderRepaintBoundary>(find.byKey(const Key('bild')))
            .toImage();
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        File('$folder/vortrag.png')
            .writeAsBytesSync(data!.buffer.asUint8List());
      });
    }

    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await settle();
    expect(find.text('Seite 2 von 3'), findsOneWidget);
    expect(find.text('Begrüßen'), findsNothing);
    expect(screen.shown, hasLength(2));

    // While typing, the arrow keys and B belong to the text.
    await tester.enterText(find.byType(TextField), 'Beispiel zeigen');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await settle();
    expect(find.text('Seite 2 von 3'), findsOneWidget);
    await tester.tap(find.text('Weiter'));
    await settle();
    expect(saved, ['${note.getPages(true)[1]}: Beispiel zeigen']);
    expect(find.text('Letzte Seite'), findsOneWidget);
    await tester.tap(find.text('Zurück'));
    await settle();
    expect(find.text('Beispiel zeigen'), findsOneWidget);

    await tester.tap(find.byTooltip('Bildschirm schwarz (B)'));
    await settle();
    expect(screen.shown.last, (2, 2));

    await tester.pumpWidget(const SizedBox());
    await settle();
    expect(screen.closed, isTrue);
    expect(tester.takeException(), isNull);
  });
}

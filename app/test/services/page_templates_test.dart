import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:butterfly/dialogs/new_notebook.dart';
import 'package:butterfly/dialogs/page_templates.dart';
import 'package:butterfly/helpers/element.dart';
import 'package:butterfly/models/paper.dart';
import 'package:butterfly/services/day_page.dart';
import 'package:butterfly/services/page_templates.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:butterfly/helpers/point.dart';
import 'package:butterfly/helpers/rect.dart';
import 'package:dart_leap/dart_leap.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

NoteData _empty() =>
    NoteData(Archive())
        .setMetadata(FileMetadata(type: NoteFileType.document, name: 'Mathe'));

void main() {
  final fields = templateFields(
    course: 'Mathe II',
    now: DateTime(2026, 5, 4),
    number: 7,
  );

  test('Felder werden nur im getippten Text gefüllt', () {
    final page = DocumentPage(
      layers: [
        DocumentLayer(
          id: 'a',
          content: [
            writeOnPage(
              '{Fach}, {wochentag} {datum}, Seite {seite} {unbekannt}',
              1,
              1,
              12,
              SRGBColor.black,
              width: 90,
            ),
            ShapeElement(id: '{fach}'),
          ],
        ),
      ],
    );
    final json = jsonEncode(fillTemplate(page, fields));
    expect(json, contains('Mathe II, Montag 04.05.2026, Seite 7 {unbekannt}'));
    expect(json, contains('"{fach}"'));
  });

  test('Datum und Fach kommen auf Wunsch dazu', () {
    final page = DocumentPage(
      areas: [Paper.standardDark.toArea('x')],
      layers: const [DocumentLayer(id: 'a')],
    );
    DocumentPage add({bool date = false, bool course = false}) =>
        withFields(page, Paper.standardDark, date: date, course: course);
    expect(add(), same(page));
    final filled = fillTemplate(add(date: true, course: true), fields);
    expect(filled.content, hasLength(2));
    expect(jsonEncode(filled), contains('04.05.2026'));
    final area = page.areas.single;
    for (final element in filled.content.cast<TextElement>()) {
      expect(area.rect.contains(element.position.toOffset()), isTrue);
    }
  });

  test('Bilder reisen mit', () {
    final png = img.encodePng(img.Image(width: 4, height: 4));
    var note = _empty();
    String path;
    (note, path) = note.importAsset('images', Uint8List.fromList(png), 'png');
    final page = packPage(
      note,
      DocumentPage(
        layers: [
          DocumentLayer(
            id: 'a',
            content: [
              ImageElement(
                source: Uri.file(path, windows: false).toString(),
                width: 4,
                height: 4,
              ),
            ],
          ),
        ],
      ),
    );
    final picture = page.content.single as ImageElement;
    expect(picture.source, startsWith('data:image/'));
    expect(getDataFromSource(_empty(), picture.source), png);
  });

  testWidgets('zeigt Vorlagen und gibt die gewählte zurück', (tester) async {
    var note = _empty();
    var saved = '';
    Object? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showDialog<Object>(
              context: context,
              builder: (_) => PageTemplatesDialog(
                read: () async => note.getPages(true).isEmpty
                    ? null
                    : (note: note, path: 'Seitenvorlagen.bfly'),
                onSave: (name, date, course) async {
                  saved = '$name $date $course';
                  (note, _) = note.addPage(const DocumentPage(), name);
                },
              ),
            ),
            child: const Text('auf'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('auf'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text('Vorlagen bearbeiten'), findsNothing);
    await tester.tap(find.text('Diese Seite speichern'));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Datum oben rechts'));
    await tester.enterText(find.byType(TextField), 'Protokoll');
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Vorlage speichern'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(saved, 'Protokoll true false');
    expect(find.text('Vorlagen bearbeiten'), findsOneWidget);
    await tester.tap(find.byType(PreviewTile));
    await tester.pump(const Duration(seconds: 1));
    expect((result! as (NoteData, String)).$1, same(note));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
    expect(tester.takeException(), isNull);
  });
}

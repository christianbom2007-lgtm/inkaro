import 'dart:io';

import 'package:archive/archive.dart';
import 'package:butterfly/models/paper.dart';
import 'package:butterfly/services/page_previews.dart';
import 'package:butterfly/services/page_strip.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory folder;
  final open = PagePreviews.openFolder;
  setUp(() async {
    folder = await Directory.systemTemp.createTemp('bilder');
    PagePreviews.openFolder = () async => folder;
  });
  tearDown(() async {
    PagePreviews.openFolder = open;
    await folder.delete(recursive: true);
  });

  final paper = Paper.all.first;
  DocumentPage sheet([String text = '']) => DocumentPage(
    backgrounds: [paper.toBackground()],
    areas: [paper.toArea('Blatt')],
    layers: [
      DocumentLayer(
        id: 'a',
        content: [if (text.isNotEmpty) MarkdownElement(text: text)],
      ),
    ],
  );
  const info = DocumentInfo();

  NoteData note() {
    var data = NoteData(Archive()).setMetadata(
      FileMetadata(type: NoteFileType.document, createdAt: DateTime(2026)),
    );
    for (final text in ['eins', 'zwei']) {
      data = data.addPage(sheet(text), text).$1;
    }
    return data;
  }

  testWidgets(
    'pictures are found again, an edited page gets a new one',
    (tester) => tester.runAsync(() async {
      final data = note();
      final ids = data.getPages(true);
      final previews = PagePreviews()..use(data, info);
      expect(await previews.load(ids[0]), isFalse);
      await previews.draw(ids[0], sheet('eins'), info, sheetOf(sheet())!.size);
      expect(previews.of(ids[0])!.image.width, 320);
      expect(await previews.isStored(ids[0]), isTrue);
      expect(await previews.isStored(ids[1]), isFalse);
      previews.dispose();

      // The next time it only has to be read.
      final later = PagePreviews()..use(data, info);
      expect(later.of(ids[0]), isNull);
      expect(await later.load(ids[0]), isTrue);
      expect(
        later.of(ids[0])!.size!.width,
        closeTo(paper.toArea('').width, .1),
      );

      // Written on since then.
      later.use(data.setPage(sheet('neu'), ids[0]).$1, info);
      expect(later.of(ids[0]), isNull);
      expect(await later.load(ids[0]), isFalse);
      later.dispose();
    }),
  );

  testWidgets(
    'nothing of a notebook with a password lies on the device',
    (tester) => tester.runAsync(() async {
      final data = note().changePassword('geheim');
      final id = data.getPages(true).first;
      final previews = PagePreviews()..use(data, info);
      await previews.draw(id, sheet('eins'), info, null);
      expect(previews.of(id), isNotNull);
      expect(folder.listSync(), isEmpty);
      previews.dispose();
    }),
  );
}

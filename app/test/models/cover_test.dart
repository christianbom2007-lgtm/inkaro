import 'package:butterfly/dialogs/new_notebook.dart';
import 'package:butterfly/models/cover.dart';
import 'package:butterfly/models/paper.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Titelblätter sind gültig und verschieden', () {
    final all = Cover.all.map((e) => e.toSvg()).toList();
    expect(all.toSet().length, all.length);
    for (final svg in all) {
      expect(() => XmlDocument.parse(svg), returnsNormally);
      expect(svg, isNot(contains('NaN')));
    }
  });

  test('ein Notizbuch übersteht Speichern und Öffnen', () async {
    final note = await buildNotebook(
      'Statistik & Übungen',
      Paper.standardDark,
      Cover.all.first,
    );
    final loaded = NoteData.fromData(note.toFile().data);
    final pages = loaded.getPages(true);
    expect(pages, hasLength(2));
    expect(hasCover(loaded), isTrue);
    expect(isPaper(loaded.getPage(pages.last)!.backgrounds), isTrue);
    expect(loaded.getPage(pages.last)!.areas.single.isInitial, isTrue);
    expect(loaded.name, 'Statistik & Übungen');
    expect(loaded.getThumbnail(), isNotEmpty);
  }, timeout: const Timeout(Duration(seconds: 30)));
}

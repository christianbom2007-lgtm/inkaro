import 'dart:convert';
import 'dart:io';
import 'dart:math' show Point;

import 'package:archive/archive.dart';
import 'package:butterfly/handlers/handler.dart';
import 'package:butterfly/models/flashcards.dart';
import 'package:butterfly/models/paper.dart';
import 'package:butterfly/services/day_page.dart';
import 'package:butterfly/services/obsidian.dart';
import 'package:butterfly/services/obsidian_sync.dart';
import 'package:butterfly/services/tags.dart';
import 'package:butterfly/services/terms.dart';
import 'package:butterfly/services/vault_files.dart';
import 'package:butterfly/views/note_links.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:dart_leap/dart_leap.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notiz_sync/notiz_sync.dart';

/// Writes a small vault from real notebooks. With `BILDER=folder` it stays
/// there to be looked at.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  NoteData book(String name, String text, Map<String, dynamic> extra) {
    const paper = Paper.standardDark;
    final ink = inksFor(paper);
    final answer = writeOnPage(
      'Mittlere quadratische Abweichung vom Mittelwert',
      28,
      45,
      28,
      ink.ink,
      width: 160,
    );
    final term = answer.copyWith(
      id: 'antwort',
      extra: {...answer.extra, termKey: 'Varianz'},
    );
    final tape = createTape(
      const Offset(27, 74) * unitsPerMm,
      const Offset(28 + 70, 74) * unitsPerMm,
      width: 9 * unitsPerMm,
      color: SRGBColor(0xFFF3C969),
    )!.copyWith(id: 'band');
    var note = NoteData(Archive())
        .setMetadata(FileMetadata(type: NoteFileType.document, name: name));
    (note, _) = note.addPage(
      DocumentPage(
        backgrounds: [paper.toBackground()],
        areas: [paper.toArea('Blatt')],
        layers: [
          DocumentLayer(
            id: 'e',
            content: [
              writeOnPage(text, 28, 22, 48, ink.accent, width: 150),
              if (name == 'Statistik') ...[
                term,
                writeOnPage(
                  'Standardabweichung = Wurzel der Varianz',
                  28,
                  70,
                  28,
                  ink.ink,
                  width: 150,
                ),
                tape,
                createNoteLink(
                  'Uni/Analysis.bfly',
                  const Point(28 * unitsPerMm, 90 * unitsPerMm),
                  dark: true,
                ),
              ],
            ],
          ),
        ],
      ),
      'Seite 1',
    );
    return note.setInfo(
      DocumentInfo(
        extra: {
          ...extra,
          if (name == 'Statistik')
            flashcardsKey: {
              'eigen': newCard(
                page: note.getPages(true).first,
                elements: [term],
                rect: const Rect.fromLTRB(
                  28 * unitsPerMm,
                  44 * unitsPerMm,
                  165 * unitsPerMm,
                  62 * unitsPerMm,
                ),
                today: 1,
                question: 'Was ist die Varianz?',
              ),
            },
        },
      ),
    );
  }

  test('aus einem echten Notizbuch wird ein Teil des Vaults', () async {
    final to = Platform.environment['BILDER'];
    if (to != null) {
      for (final family in jsonDecode(
        await rootBundle.loadString('FontManifest.json'),
      ) as List) {
        final loader = FontLoader(family['family'] as String);
        for (final font in family['fonts'] as List) {
          loader.addFont(rootBundle.load(font['asset'] as String));
        }
        await loader.load();
      }
    }
    final root = await Directory.systemTemp.createTemp('inkaro');
    addTearDown(() => root.delete(recursive: true));
    final store = LocalStore(
      Directory('${root.path}/Notizen'),
      Directory('${root.path}/Sicherung'),
    );
    final folder = Directory('${to ?? root.path}/Vault');
    if (await folder.exists()) await folder.delete(recursive: true);
    await folder.create(recursive: true);
    final books = {
      'Uni/Statistik.bfly': book('Statistik', 'Streuung #klausur', {
        tagsKey: ['statistik'],
        bondsKey: ['Projekte/Hausarbeit.bfly'],
      }),
      'Uni/Analysis.bfly': book('Analysis', 'Folgen und Reihen', {}),
      'Uni/Lineare Algebra.bfly': book('Lineare Algebra', 'Matrizen', {
        bondsKey: ['Uni/Analysis.bfly'],
      }),
      'Projekte/Hausarbeit.bfly': book('Hausarbeit', 'Gliederung', {}),
      'Projekte/Umfrage.bfly': book('Umfrage', 'Fragebogen', {
        bondsKey: ['Projekte/Hausarbeit.bfly'],
      }),
      'Ideen.bfly': book('Ideen', 'Alles Mögliche', {}),
    };
    for (final MapEntry(key: path, value: note) in books.entries) {
      await store.replace(path, note.toFile().data, null);
    }
    final vault = ObsidianVault(
      DiskVault(folder),
      File('${root.path}/obsidian.json'),
    );
    Object? problem;
    final count = await vault.update(store, (path, pdf) async {
      await pdf.writeAsString('PDF');
      final bytes = (await store.read(path))!;
      return describeNote(path, bytes, NoteFile(bytes).load()!);
    }, onError: (path, error) => problem = error);
    expect(problem, isNull);
    expect(count, books.length);

    Future<String> read(String path) =>
        File('${folder.path}/Inkaro/$path').readAsString();
    final note = await read('Uni/Statistik.md');
    expect(note, contains('#statistik\n'));
    expect(note, contains('[[Inkaro/Projekte/Hausarbeit|Hausarbeit]]'));
    expect(note, contains('### Varianz'));
    expect(note, contains('[[Statistik — Karten|Karteikarten: 2]]'));
    expect(
      await read('00 — Begriffe.md'),
      contains('[[Inkaro/Uni/Statistik#Varianz|Varianz]]'),
    );
    expect(
      await read('Uni/Statistik — Karten.md'),
      allOf(
        contains('Was ist die Varianz?\n?\n'),
        // The plugin writes below the last card, which must not be the mark.
        contains('.png]]\n\n%% inkaro:ende'),
      ),
    );
    final pictures = Directory('${folder.path}/Inkaro/Anhang/Uni/Statistik');
    // The typed question needs no picture.
    expect(pictures.listSync(), hasLength(3));
    final canvas = jsonDecode(await read('00 — Landkarte.canvas')) as Map;
    expect(canvas['edges'], hasLength(4));
    expect(
      (canvas['nodes'] as List)
          .where((e) => e['type'] == 'group')
          .map((e) => e['label']),
      unorderedEquals(['Uni', 'Projekte']),
    );
  });
}

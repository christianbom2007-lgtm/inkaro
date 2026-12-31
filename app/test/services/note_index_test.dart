import 'dart:io';

import 'package:archive/archive.dart';
import 'package:butterfly/services/note_index.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter_test/flutter_test.dart';

PadElement _label(String text) => MarkdownElement(text: text);

NoteFile _note(Map<String, List<PadElement>> pages, {String? password}) {
  var note = NoteData(Archive())
      .setMetadata(const FileMetadata(type: NoteFileType.document));
  for (final MapEntry(key: name, value: content) in pages.entries) {
    (note, _) = note.addPage(
      DocumentPage(layers: [DocumentLayer(content: content)]),
      name,
    );
  }
  return (password == null ? note : note.changePassword(password)).toFile();
}

void main() {
  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync('suche'));
  tearDown(() => folder.deleteSync(recursive: true));

  NoteIndex open() {
    final index = NoteIndex(
      openFolder: () async => folder,
      readPdf: (_, source, page) async => '$source Blatt $page Grenzwertsatz',
    );
    addTearDown(index.dispose);
    return index;
  }

  Future<List<String>> found(NoteIndex index, String query) async => [
    for (final note in (await index.find(query, () => false))!)
      for (final page in note.pages) '${note.path}: ${page.page.name}',
  ];

  test('finds typed words and words of a PDF in all notebooks', () async {
    final notes = {
      '/a.bfly': _note({
        'Eins': [_label('Die Kettenregel'), _label('gilt immer')],
        'Zwei': [_label('gilt nie')],
      }),
      '/b.bfly': _note({
        'Skript': [
          PdfElement(source: 'skript.pdf', page: 3, width: 1, height: 1),
        ],
      }),
    };
    final index = open();
    await index.update([
      for (final path in notes.keys) (path: path, version: '1'),
    ], (path) async => notes[path]);

    expect(index.left, 0);
    expect(await found(index, 'KETTEN'), ['/a.bfly: Eins']);
    expect(await found(index, 'gilt kettenregel'), [
      '/a.bfly: Eins',
    ], reason: 'words may stand in different texts of a page');
    expect(await found(index, 'grenzwert'), ['/b.bfly: Skript']);
    final pdf = (await index.find('grenzwert', () => false))!.single;
    expect(pdf.pages.single.text.origin, TextOrigin.pdf);
    expect(await found(index, 'a.b'), isEmpty, reason: 'no pattern');
    expect(await found(index, '  '), isEmpty);
  });

  test('reads a notebook again only after a change', () async {
    final notes = {
      '/a.bfly': _note({
        'Eins': [_label('alt')],
      }),
      '/b.bfly': _note({
        'Eins': [_label('bleibt')],
      }),
    };
    final read = <String>[];
    Future<NoteFile?> get(String path) async {
      read.add(path);
      return notes[path];
    }

    await open().update([
      (path: '/a.bfly', version: '1'),
      (path: '/b.bfly', version: '1'),
    ], get);
    expect(read, ['/a.bfly', '/b.bfly']);

    // Like after a new start of the app.
    read.clear();
    notes['/a.bfly'] = _note({
      'Eins': [_label('neu')],
    });
    final later = open();
    await later.update([
      (path: '/a.bfly', version: '2'),
      (path: '/b.bfly', version: '1'),
    ], get);
    expect(read, ['/a.bfly']);
    expect(await found(later, 'alt'), isEmpty);
    expect(await found(later, 'neu'), ['/a.bfly: Eins']);
    expect(await found(later, 'bleibt'), ['/b.bfly: Eins']);
  });

  test('forgets deleted notebooks, also on the disk', () async {
    final index = open();
    await index.update(
      [(path: '/a.bfly', version: '1')],
      (_) async => _note({
        'Eins': [_label('geheim')],
      }),
    );
    expect(folder.listSync(), hasLength(1));
    await index.update(const [], (_) async => null);
    expect(await found(index, 'geheim'), isEmpty);
    expect(folder.listSync(), isEmpty);
  });

  test('never writes down what a protected notebook says', () async {
    final index = open();
    await index.update(
      [(path: '/a.bfly', version: '1')],
      (_) async => _note({
        'Eins': [_label('geheim')],
      }, password: 'x'),
    );
    expect(await found(index, 'geheim'), isEmpty);
    for (final file in folder.listSync().cast<File>()) {
      expect(file.readAsStringSync(), isNot(contains('geheim')));
    }
  });

  test('a broken notebook or entry does not stop the others', () async {
    File('${folder.path}/kaputt.json').writeAsStringSync('{"format":');
    final index = open();
    await index.update(
      [(path: '/a.bfly', version: '1'), (path: '/b.bfly', version: '1')],
      (path) async => path == '/a.bfly'
          ? throw const FileSystemException('weg')
          : _note({
              'Eins': [_label('da')],
            }),
    );
    expect(await found(index, 'da'), ['/b.bfly: Eins']);
    expect(
      folder.listSync(),
      hasLength(1),
      reason: 'the failed one is tried again after the next start',
    );
  });
}

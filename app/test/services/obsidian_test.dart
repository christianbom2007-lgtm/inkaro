import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:butterfly/services/note_map.dart';
import 'package:butterfly/services/obsidian.dart';
import 'package:butterfly/services/vault_files.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notiz_sync/notiz_sync.dart';

import '../helpers/android_folder.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('auf dem Computer', () => _tests(DiskVault.new));
  group('auf dem Tablet', () {
    _tests((folder) {
      pretendAndroid(folder);
      return VaultFiles.at(pickedFolder);
    });
    test('der Ordner heißt, wie man ihn kennt', () {
      expect(
        vaultName(
          'content://com.android.externalstorage.documents/tree/'
          'primary%3ADocuments%2FMein%20Vault',
        ),
        'Documents/Mein Vault',
      );
      expect(vaultName('/home/ich/Vault'), '/home/ich/Vault');
    });
  });
}

void _tests(VaultFiles Function(Directory folder) open) {
  late Directory root;
  late LocalStore store;
  late ObsidianVault vault;
  late List<String> rendered;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('inkaro');
    store = LocalStore(
      Directory('${root.path}/Notizen'),
      Directory('${root.path}/Sicherung'),
    );
    await Directory('${root.path}/Vault/.obsidian').create(recursive: true);
    vault = ObsidianVault(
      open(Directory('${root.path}/Vault')),
      File('${root.path}/obsidian.json'),
    );
    rendered = [];
  });
  tearDown(() => root.delete(recursive: true));

  Uint8List bytes(String text) => Uint8List.fromList(text.codeUnits);
  Future<int> update([String text = '']) =>
      vault.update(store, (path, pdf) async {
        rendered.add(path);
        await pdf.writeAsBytes(await store.read(path) as Uint8List);
        return VaultNote(pages: [('Seite 1', text)]);
      }, onError: (path, error) => fail('$path: $error'));
  File file(String path) => File('${root.path}/Vault/$path');

  test('legt PDF und Notiz an und erneuert nur Geändertes', () async {
    await store.replace('Uni/Statistik.bfly', bytes('1'), null);
    await store.replace('Idee.bfly', bytes('x'), null);
    expect(await update('Getippt'), 2);
    expect(await file('Inkaro/Uni/Statistik.pdf').readAsString(), '1');
    final note = await file('Inkaro/Uni/Statistik.md').readAsString();
    expect(note, contains('![[Statistik.pdf]]'));
    expect(note, contains('Getippt'));
    expect(
      await file('Inkaro/00 — Inkaro.md').readAsString(),
      contains('[[Inkaro/Uni/Statistik|Uni/Statistik]]'),
    );
    expect(await update(), 0);
    rendered.clear();
    await File(store.absolute('Idee.bfly')).writeAsString('geändert');
    expect(await update(), 1);
    expect(rendered, ['Idee.bfly']);
  });

  test('eigener Text bleibt beim Erneuern und Umbenennen', () async {
    await store.replace('A.bfly', bytes('1'), null);
    await update('alt');
    final note = file('Inkaro/A.md');
    await note.writeAsString(
      'Oben von mir\n${await note.readAsString()}Unten von mir\n',
    );
    await File(store.absolute('A.bfly')).writeAsString('22');
    await update('neu');
    var text = await note.readAsString();
    expect(text, allOf(startsWith('Oben von mir'), contains('Unten von mir')));
    expect(text, allOf(contains('neu'), isNot(contains('alt'))));

    await File(store.absolute('A.bfly')).rename(store.absolute('B.bfly'));
    await update('neu');
    text = await file('Inkaro/B.md').readAsString();
    expect(text, allOf(contains('Unten von mir'), contains('![[B.pdf]]')));
    expect(text, isNot(contains('A.pdf')));
    expect(await note.exists(), isFalse);
  });

  test('Gelöschtes liegt im Papierkorb von Obsidian', () async {
    await store.replace('A.bfly', bytes('1'), null);
    await update();
    await store.moveToTrash('A.bfly');
    await update();
    expect(await file('Inkaro/A.pdf').exists(), isFalse);
    expect(await file('.trash/Inkaro/A.pdf').readAsString(), '1');
    expect(await file('.trash/Inkaro/A.md').exists(), isTrue);
  });

  test('nach dem Wiederherstellen ist auch der eigene Text zurück', () async {
    await store.replace('A.bfly', bytes('1'), null);
    await update();
    final note = file('Inkaro/A.md');
    await note.writeAsString('${await note.readAsString()}Von mir\n');
    await store.moveToTrash('A.bfly');
    await update();
    expect(await note.exists(), isFalse);
    await store.restore((await store.trashEntries()).single);
    await update('neu');
    expect(
      await note.readAsString(),
      allOf(contains('Von mir'), contains('neu')),
    );
  });

  test('ein fehlender Ordner wird nicht neu angelegt', () async {
    await store.replace('A.bfly', bytes('1'), null);
    await update();
    await Directory('${root.path}/Vault').delete(recursive: true);
    await expectLater(update(), throwsA(isA<FileSystemException>()));
    expect(await Directory('${root.path}/Vault').exists(), isFalse);
  });

  test('Aufgaben finden und abhaken', () async {
    await file('Plan.md').writeAsString(
      '# Plan\r\n- [ ] Lernen\r\n- [x] Fertig\r\n  * [ ] Üben 📅 2027-01-05\r\n'
      '```\r\n- [ ] kein Eintrag\r\n```\r\n',
    );
    await file('.obsidian/x.md').writeAsString('- [ ] versteckt');
    final tasks = await vault.tasks();
    expect(tasks.map((e) => e.text), ['Lernen', 'Üben 📅 2027-01-05']);
    // Meanwhile a line was added above.
    final old = await file('Plan.md').readAsString();
    await file('Plan.md').writeAsString('Neu\r\n$old');
    expect(await vault.complete(tasks.first), isTrue);
    expect(
      await file('Plan.md').readAsString(),
      'Neu\r\n${old.replaceFirst('[ ]', '[x]')}',
    );
    expect(await vault.complete(tasks.first), isFalse);
  });

  const canvas = 'Inkaro/00 — Landkarte.canvas';
  late Map<String, VaultNote> notes;
  setUp(() => notes = {});
  Future<int> updateAll() => vault.update(store, (path, pdf) async {
    await pdf.writeAsBytes(await store.read(path) as Uint8List);
    return notes[path] ?? const VaultNote(pages: []);
  }, onError: (path, error) => fail('$path: $error'));
  Future<Map<String, dynamic>> readCanvas() async =>
      jsonDecode(await file(canvas).readAsString()) as Map<String, dynamic>;

  test('Schlagwörter, Verbindungen und Begriffe', () async {
    await store.replace('Uni/Statistik.bfly', bytes('1'), null);
    await store.replace('Uni/Analysis.bfly', bytes('2'), null);
    notes['Uni/Statistik.bfly'] = const VaultNote(
      pages: [],
      star: NoteStar(
        path: 'Uni/Statistik.bfly',
        tags: ['klausur', 'getippt'],
        ownTags: 1,
        bonds: ['Uni/Analysis.bfly', 'Weg.bfly'],
      ),
      terms: [(term: 'Varianz', page: 'Seite 2'), (term: 'Bias', page: 'S')],
    );
    await updateAll();
    final note = await file('Inkaro/Uni/Statistik.md').readAsString();
    expect(note, contains('\n#klausur\n'));
    expect(note, contains('Verbunden mit [[Inkaro/Uni/Analysis|Analysis]]\n'));
    final terms = await file('Inkaro/00 — Begriffe.md').readAsString();
    expect(
      terms,
      contains(
        '## Uni\n\n- [[Inkaro/Uni/Statistik#Bias|Bias]] (Statistik, S)\n'
        '- [[Inkaro/Uni/Statistik#Varianz|Varianz]] (Statistik, Seite 2)',
      ),
    );
  });

  test('Karteikarten behalten, was das Plugin sich merkt', () async {
    var drawn = 0;
    VaultCard card(String id, String look, [String question = '']) => VaultCard(
      id: id,
      look: look,
      question: question,
      draw: () async {
        drawn++;
        return (
          question: question.isEmpty ? bytes('Frage $id') : null,
          answer: bytes('Antwort $id $look'),
        );
      },
    );
    await store.replace('Uni/A.bfly', bytes('1'), null);
    notes['Uni/A.bfly'] = VaultNote(
      pages: const [],
      cards: [card('a', '1', 'Was ist\n\nA::B?'), card('b', '1')],
    );
    await updateAll();
    final cards = file('Inkaro/Uni/A — Karten.md');
    var text = await cards.readAsString();
    expect(
      text,
      contains(
        '#flashcards/Uni/A\n\n'
        'Was ist A: :B?\n?\n![[Inkaro/Anhang/Uni/A/a.png]]\n\n'
        '![[Inkaro/Anhang/Uni/A/b-frage.png]]\n?\n'
        '![[Inkaro/Anhang/Uni/A/b.png]]\n',
      ),
    );
    expect(drawn, 2);
    const learned = '<!--SR:!2027-01-04,3,250-->';
    await cards.writeAsString(
      text.replaceFirst('/A/b.png]]', '/A/b.png]]\n$learned'),
    );

    // Only one card changed, and another one is new.
    await File(store.absolute('Uni/A.bfly')).writeAsString('22');
    notes['Uni/A.bfly'] = VaultNote(
      pages: const [],
      cards: [card('c', '1'), card('b', '2')],
    );
    await updateAll();
    expect(drawn, 4);
    text = await cards.readAsString();
    expect(text, contains('/A/b.png]]\n$learned\n'));
    expect(
      await file('Inkaro/Anhang/Uni/A/b.png').readAsString(),
      'Antwort b 2',
    );
    expect(await file('Inkaro/Anhang/Uni/A/a.png').exists(), isFalse);
    expect(await file('.trash/Inkaro/Anhang/Uni/A/a.png').exists(), isTrue);

    await File(store.absolute('Uni/A.bfly')).rename(store.absolute('B.bfly'));
    notes['B.bfly'] = notes['Uni/A.bfly']!;
    await updateAll();
    expect(drawn, 4);
    text = await file('Inkaro/B — Karten.md').readAsString();
    expect(text, contains('![[Inkaro/Anhang/B/b.png]]\n$learned\n'));
    expect(await file('Inkaro/Anhang/B/c-frage.png').exists(), isTrue);
    expect(await cards.exists(), isFalse);
  });

  test('die Landkarte bleibt, wie sie in Obsidian geordnet wurde', () async {
    for (final (index, name) in ['A', 'B', 'C'].indexed) {
      await store.replace('Uni/$name.bfly', bytes('$index'), null);
    }
    NoteStar star(String path, List<String> links) =>
        NoteStar(path: path, links: links);
    notes['Uni/A.bfly'] = VaultNote(
      pages: const [],
      star: star('Uni/A.bfly', ['Uni/B.bfly', 'Uni/C.bfly']),
    );
    await updateAll();
    var map = await readCanvas();
    Map<String, dynamic> node(String name) => (map['nodes'] as List)
        .cast<Map<String, dynamic>>()
        .firstWhere((e) => e['file'] == 'Inkaro/Uni/$name.md');
    bool has(String name) =>
        (map['nodes'] as List).any((e) => e['file'] == 'Inkaro/Uni/$name.md');
    expect((map['nodes'] as List).first, containsPair('label', 'Uni'));
    expect(map['nodes'], hasLength(4));
    expect(map['edges'], hasLength(2));
    for (final entry in map['nodes'] as List) {
      expect(entry['x'], isA<int>());
    }

    // Moved, coloured, deleted and added in Obsidian.
    node('A').addAll({'x': -900, 'y': 40, 'color': '#ff0000'});
    final gone = node('C')['id'];
    (map['nodes'] as List)
      ..removeWhere((e) => e['id'] == gone)
      ..add({
        'id': 'mein',
        'type': 'text',
        'text': 'Von mir',
        'x': 0,
        'y': 0,
        'width': 10,
        'height': 10,
      });
    (map['edges'] as List)
      ..removeWhere((e) => e['fromNode'] == gone || e['toNode'] == gone)
      ..add({'id': 'strich', 'fromNode': 'mein', 'toNode': node('A')['id']});
    await file(canvas).writeAsString(jsonEncode(map));

    await store.replace('Uni/D.bfly', bytes('neu'), null);
    await File(store.absolute('Uni/A.bfly'))
        .rename(store.absolute('Uni/A2.bfly'));
    notes['Uni/A2.bfly'] = VaultNote(
      pages: const [],
      star: star('Uni/A2.bfly', ['Uni/B.bfly', 'Uni/C.bfly']),
    );
    await updateAll();
    map = await readCanvas();
    expect(has('C'), isFalse);
    expect(has('A'), isFalse);
    expect(has('D'), isTrue);
    expect(node('A2'), containsPair('x', -900));
    expect(node('A2'), containsPair('color', '#ff0000'));
    expect((map['nodes'] as List).where((e) => e['id'] == 'mein'), isNotEmpty);
    expect((map['edges'] as List).map((e) => e['id']), contains('strich'));
    expect(map['edges'], hasLength(2));

    // Without the link its line is gone, the own one stays.
    await File(store.absolute('Uni/A2.bfly')).writeAsString('ohne');
    notes.clear();
    await updateAll();
    map = await readCanvas();
    expect((map['edges'] as List).map((e) => e['id']), ['strich']);
    expect(await updateAll(), 0);
  });
}

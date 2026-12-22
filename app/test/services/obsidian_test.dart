import 'dart:io';
import 'dart:typed_data';

import 'package:butterfly/services/obsidian.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notiz_sync/notiz_sync.dart';

void main() {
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
      Directory('${root.path}/Vault'),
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
        return [('Seite 1', text)];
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
}

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:notiz_sync/notiz_sync.dart';
import 'package:test/test.dart';

import 'fake_drive.dart';

void main() {
  late FakeDrive drive;
  late List<String> made;

  DriveCopies device([List<String> extensions = const ['pdf']]) => DriveCopies(
    extensions: extensions,
    DriveRemote(
      client: drive.client(),
      token: ({refresh = false}) async => 'gut',
      rootName: 'Inkaro PDF',
      mark: 'inkaropdf',
      retryDelay: Duration.zero,
    ),
  );

  Future<Uint8List?> make(String path, String extension) async {
    made.add(path);
    return utf8.encode('%PDF $path ${made.length}');
  }

  /// Path and content of everything that is visible in Drive.
  Map<String, String> shown() {
    String pathOf(FakeFile file) => switch (drive.files[file.parent]) {
      null => file.name,
      final parent => '${pathOf(parent)}/${file.name}',
    };
    return {
      for (final file in drive.files.values)
        if (file.revisions.isNotEmpty && !drive.isTrashed(file))
          pathOf(file): utf8.decode(file.revisions.last.$2),
    };
  }

  setUp(() {
    drive = FakeDrive();
    made = [];
  });

  test('legt an, erneuert nur Geändertes und räumt auf', () async {
    final notes = {'Physik/Heft.bfly': 'a', 'Liste.bfly': 'b'};
    expect(await device().update(notes, make), 2);
    expect(shown().keys, {
      'Inkaro PDF/Physik/Heft.pdf',
      'Inkaro PDF/Liste.pdf',
    });
    expect(drive.files.values.last.mimeType, isNotEmpty);

    // Another device knows at once that there is nothing to do.
    made.clear();
    expect(await device().update(notes, make), 0);
    expect(made, isEmpty);

    notes['Liste.bfly'] = 'c';
    expect(await device().update(notes, make), 1);
    expect(made, ['Liste.bfly']);
    expect(await device().update(notes, make), 0);

    // Moving does not draw anything again.
    made.clear();
    notes['Alt/Heft.bfly'] = notes.remove('Physik/Heft.bfly')!;
    expect(await device().update(notes, make), 1);
    expect(made, isEmpty);
    expect(shown(), contains('Inkaro PDF/Alt/Heft.pdf'));

    notes.remove('Liste.bfly');
    await device().update(notes, make);
    expect(shown().keys, {'Inkaro PDF/Alt/Heft.pdf'});
  });

  test('PDF und Text nebeneinander, Umbenanntes bleibt richtig', () async {
    final notes = {'Heft.bfly': 'a'};
    Future<Uint8List?> both(String path, String extension) async {
      made.add(extension);
      return utf8.encode(extension == 'pdf' ? '%PDF a' : '---\n---\na');
    }

    // The PDF was there before there were texts.
    await device().update(notes, both);
    made.clear();
    expect(await device(['pdf', 'md']).update(notes, both), 1);
    expect(made, ['md']);

    notes['Neu.bfly'] = notes.remove('Heft.bfly')!;
    made.clear();
    expect(await device(['pdf', 'md']).update(notes, both), 2);
    expect(made, isEmpty);
    expect(shown(), {
      'Inkaro PDF/Neu.pdf': '%PDF a',
      'Inkaro PDF/Neu.md': '---\n---\na',
    });
  });

  test('ein leeres Gerät und Aufgeschobenes löschen nichts', () async {
    final notes = {'Heft.bfly': 'a'};
    await device().update(notes, make);
    await device().update({}, make);
    await device().update({'Heft.bfly': 'neu'}, (_, _) async => null);
    expect(shown(), hasLength(1));
    // Is encrypted by now, so nobody should be able to read it there.
    await device().update({'Heft.bfly': 'zu'}, (_, _) async => Uint8List(0));
    expect(shown(), isEmpty);
  });

  test('gleichzeitig Angelegtes bleibt nur einmal', () async {
    await Future.wait([
      device().update({'Heft.bfly': 'a'}, make),
      device().update({'Heft.bfly': 'a'}, make),
    ]);
    await device().update({'Heft.bfly': 'a'}, make);
    expect(
      drive.files.values.where(
        (e) => e.revisions.isNotEmpty && !drive.isTrashed(e),
      ),
      hasLength(1),
    );
  });

  test('der Abgleich der Notizen sieht die Kopien nicht', () async {
    await device().update({'Heft.bfly': 'a'}, make);
    final folder = Directory.systemTemp.createTempSync('kopien');
    addTearDown(() => folder.deleteSync(recursive: true));
    expect((await drive.remote(folder).list()).files, isEmpty);
  });

  test('schlechtes Netz: am Ende stimmt alles', () async {
    for (var seed = 0; seed < 25; seed++) {
      drive = FakeDrive(seed)
        ..failBefore = .08
        ..failAfter = .08
        ..busy = .08;
      final notes = {for (var i = 0; i < 5; i++) 'Ordner/$i.bfly': 'v$seed$i'};
      for (var round = 0; round < 6; round++) {
        try {
          await device().update(notes, make);
        } on RemoteUnavailableException {
          // Comes again with the next round.
        }
      }
      drive.failBefore = drive.failAfter = drive.busy = 0;
      await device().update(notes, make);
      expect(await device().update(notes, make), 0, reason: 'seed $seed');
      expect(shown(), hasLength(5), reason: 'seed $seed');
    }
  });
}

@Timeout(Duration(minutes: 8))
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:notiz_sync/notiz_sync.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

/// Two devices on a real server. Runs only where one is given.
void main() {
  final address = Platform.environment['INKARO_WEBDAV'];
  if (address == null) {
    test('echter Server', () {}, skip: 'kein Server angegeben');
    return;
  }
  final user = Platform.environment['INKARO_WEBDAV_USER'] ?? '';
  final password = Platform.environment['INKARO_WEBDAV_PASSWORD'] ?? '';
  var round = 0;
  late Directory temp;
  late http.Client client;
  late _Device tablet, pc;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('inkaro-server');
    client = http.Client();
    final root = Uri.parse('$address Probe ${++round} äöü');
    WebDavRemote remote(String name) => WebDavRemote(
      client: client,
      root: root,
      user: user,
      password: password,
      cache: File(p.join(temp.path, '$name.json')),
    );
    await remote('x').connect();
    tablet = _Device('Tablet', temp, remote('Tablet'));
    pc = _Device('PC', temp, remote('PC'));
  });
  tearDown(() async {
    client.close();
    await temp.delete(recursive: true);
  });

  Future<void> both() async {
    for (var i = 0; i < 3; i++) {
      await tablet.engine.sync();
      await pc.engine.sync();
    }
  }

  test('falsches Passwort wird erkannt', () async {
    final wrong = WebDavRemote(
      client: client,
      root: Uri.parse('$address'),
      user: user,
      password: 'falsch',
    );
    await expectLater(wrong.connect(), throwsA(isA<RemoteAuthException>()));
  });

  test('überträgt, ändert, verschiebt, löscht', () async {
    const names = [
      'Übung #1 & 50% + mehr.bfly',
      'Ordner/Unter Ordner/Fragen?.bfly',
      "Müllers 'Heft' (2).bfly",
      '数学.bfly',
    ];
    final usable = Platform.isWindows
        ? names.where((e) => !e.contains('?')).toList()
        : names;
    for (final name in usable) {
      tablet.write(name, 'Inhalt von $name');
    }
    await both();
    expect(pc.contents(), tablet.contents());
    expect(pc.contents(), hasLength(usable.length));

    pc.write(usable.first, 'geändert');
    pc.file(usable[2]).renameSync(pc.file('Umbenannt.bfly').path);
    await pc.engine.sync();
    await tablet.engine.sync();
    expect(tablet.contents()[usable.first], 'geändert');
    expect(tablet.contents(), contains('Umbenannt.bfly'));
    expect(tablet.contents(), isNot(contains(usable[2])));

    await tablet.store.moveToTrash('Umbenannt.bfly');
    await both();
    expect(pc.contents(), isNot(contains('Umbenannt.bfly')));
    expect(await pc.store.trashEntries(), isNotEmpty);
  });

  // Some servers tell versions apart only by second and size. Real notebooks
  // hardly ever have the same size by chance, so neither do these texts.
  String text(int step, String device) =>
      '$device $step ${'x' * (step * 2 + (device == 'PC' ? 1 : 4))}';

  test('beide ändern dieselbe Notiz: nichts geht verloren', () async {
    tablet.write('a.bfly', 'Anfang');
    await both();
    for (var i = 0; i < 5; i++) {
      tablet.write('a.bfly', text(i, 'Tablet'));
      pc.write('a.bfly', text(i, 'PC'));
      await Future.wait([tablet.engine.sync(), pc.engine.sync()]);
      await both();
      expect(pc.contents(), tablet.contents());
      expect(
        pc.contents().values,
        containsAll([text(i, 'Tablet'), text(i, 'PC')]),
      );
    }
  });

  test('40 MB', () async {
    final random = Random(1);
    final data = Uint8List.fromList([
      for (var i = 0; i < 40 << 20; i++) random.nextInt(256),
    ]);
    tablet.file('dick.bfly')
      ..createSync(recursive: true)
      ..writeAsBytesSync(data);
    await both();
    expect(
      await md5OfNote(pc.file('dick.bfly').readAsBytesSync()),
      await md5OfNote(data),
    );
  });

  test('200 zufällige Schritte auf zwei Geräten', () async {
    final random = Random(7);
    final written = <String>{}, replaced = <String>{};
    for (var step = 0; step < 200; step++) {
      final device = random.nextBool() ? tablet : pc;
      final name = '${random.nextInt(3)}/${random.nextInt(6)}.bfly';
      if (device.file(name).existsSync()) {
        replaced.add(device.file(name).readAsStringSync());
      }
      final content = text(step, device.name);
      device.write(name, content);
      written.add(content);
      if (step % 5 == 0) {
        await Future.wait([tablet.engine.sync(), pc.engine.sync()]);
      } else if (random.nextInt(3) == 0) {
        await device.engine.sync();
      }
    }
    await both();
    expect(pc.contents(), tablet.contents());
    // Only what somebody replaced knowingly may be gone.
    expect(
      pc.contents().values.toSet(),
      containsAll(written.difference(replaced)),
    );
  });
}

class _Device {
  final String name;
  final LocalStore store;
  late final SyncEngine engine;
  _Device(this.name, Directory parent, RemoteStore remote)
    : store = LocalStore(
        Directory(p.join(parent.path, name, 'Dokumente')),
        Directory(p.join(parent.path, name, 'Daten')),
      ) {
    engine = SyncEngine(
      local: store,
      remote: remote,
      account: 'probe',
      deviceName: name,
    );
  }

  File file(String path) => File(store.absolute(path));
  void write(String path, String text) => file(path)
    ..createSync(recursive: true)
    ..writeAsBytesSync(utf8.encode(text));
  Map<String, String> contents() => {
    if (store.root.existsSync())
      for (final f in store.root.listSync(recursive: true).whereType<File>())
        p.split(p.relative(f.path, from: store.root.path)).join('/'): f
            .readAsStringSync(),
  };
}

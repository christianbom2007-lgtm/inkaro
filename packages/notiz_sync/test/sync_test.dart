import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:notiz_sync/notiz_sync.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'fake_drive.dart';

/// The app is killed. Deliberately not an Exception, so nothing catches it.
class Crash extends Error {}

class CrashingStore extends LocalStore {
  final Random random;
  double chance = 0;
  CrashingStore(super.root, super.data, this.random);

  Future<T> _maybe<T>(Future<T> Function() action) async {
    if (random.nextDouble() < chance) throw Crash();
    final result = await action();
    if (random.nextDouble() < chance) throw Crash();
    return result;
  }

  @override
  Future<bool> replace(String path, Uint8List bytes, String? expected) =>
      _maybe(() => super.replace(path, bytes, expected));
  @override
  Future<bool> move(String from, String to, String expected) =>
      _maybe(() => super.move(from, to, expected));
  @override
  Future<bool> moveToTrash(String path, {String? expected}) =>
      _maybe(() => super.moveToTrash(path, expected: expected));
  @override
  Future<void> saveState(Map<String, dynamic> state) =>
      _maybe(() => super.saveState(state));
}

class Device {
  final String name;
  final FakeDrive drive;
  final Directory folder;
  final Random random;
  final open = <String>{};
  late CrashingStore store;
  late SyncEngine engine;

  Device(this.name, this.drive, Directory parent, [Random? random])
    : folder = Directory(p.join(parent.path, name)),
      random = random ?? Random(0) {
    start();
  }

  void start({String account = 'konto'}) {
    store = CrashingStore(
      Directory(p.join(folder.path, 'Dokumente')),
      Directory(p.join(folder.path, 'Daten')),
      random,
    );
    engine = SyncEngine(
      local: store,
      remote: DriveRemote(
        client: drive.client(),
        token: ({refresh = false}) async => 'gut',
        retryDelay: Duration.zero,
      ),
      account: account,
      deviceName: name,
      isOpen: open.contains,
    );
  }

  File file(String path) => File(store.absolute(path));
  void write(String path, String text) => file(path)
    ..createSync(recursive: true)
    ..writeAsStringSync(text);
  String? read(String path) =>
      file(path).existsSync() ? file(path).readAsStringSync() : null;

  Map<String, String> contents() {
    if (!store.root.existsSync()) return {};
    return {
      for (final f in store.root.listSync(recursive: true).whereType<File>())
        p.split(p.relative(f.path, from: store.root.path)).join('/'):
            f.readAsStringSync(),
    };
  }

  Future<List<String>> trashed() async => [
    for (final entry in await store.trashEntries())
      if (entry.isFolder)
        for (final f
            in Directory(store.trashContent(entry).path)
                .listSync(recursive: true)
                .whereType<File>())
          f.readAsStringSync()
      else
        store.trashContent(entry).readAsStringSync(),
  ];
}

void main() {
  late Directory temp;
  late FakeDrive drive;
  late Device tablet, pc;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('sync');
    drive = FakeDrive();
    tablet = Device('Tablet', drive, temp);
    pc = Device('PC', drive, temp);
  });
  tearDown(() => temp.deleteSync(recursive: true));

  Future<void> both() async {
    await tablet.engine.sync();
    await pc.engine.sync();
    await tablet.engine.sync();
  }

  test('überträgt neue, geänderte und verschobene Dateien', () async {
    tablet.write('Uni/Mathe.bfly', 'a');
    await both();
    expect(pc.read('Uni/Mathe.bfly'), 'a');
    pc.write('Uni/Mathe.bfly', 'ab');
    await pc.engine.sync();
    await tablet.engine.sync();
    expect(tablet.read('Uni/Mathe.bfly'), 'ab');
    final id = drive.files.values.firstWhere((f) => f.name == 'Mathe.bfly').id;
    tablet.file('Privat/x').parent.createSync(recursive: true);
    tablet
        .file('Uni/Mathe.bfly')
        .renameSync(tablet.file('Privat/Analysis.bfly').path);
    await both();
    expect(pc.contents(), {'Privat/Analysis.bfly': 'ab'});
    expect(drive.files[id]!.name, 'Analysis.bfly', reason: 'gleiche Datei');
    expect(await pc.store.trashEntries(), isEmpty);
  });

  test('gelöschte Dateien landen auf dem anderen Gerät im Papierkorb', () async {
    tablet.write('a.bfly', 'eins');
    await both();
    await tablet.store.moveToTrash('a.bfly');
    await both();
    expect(pc.read('a.bfly'), isNull);
    final entry = (await pc.store.trashEntries()).single;
    expect(entry.path, 'a.bfly');
    await pc.store.restore(entry);
    await both();
    await both();
    expect(tablet.read('a.bfly'), 'eins');
  });

  test('gleichzeitige Änderungen bleiben beide erhalten', () async {
    tablet.write('a.bfly', '0');
    await both();
    tablet.write('a.bfly', '0 Tablet');
    pc.write('a.bfly', '0 PC');
    await both();
    await both();
    expect(tablet.contents().values.toSet(), {'0 Tablet', '0 PC'});
    expect(pc.contents(), tablet.contents());
  });

  test('Ändern schlägt Löschen', () async {
    tablet.write('a.bfly', '0');
    await both();
    await tablet.store.moveToTrash('a.bfly');
    pc.write('a.bfly', '01');
    await both();
    await both();
    expect(tablet.read('a.bfly'), '01');
    expect(pc.read('a.bfly'), '01');
  });

  test('eine geöffnete Datei wird nie ausgetauscht', () async {
    tablet.write('a.bfly', '0');
    await both();
    tablet.open.add('a.bfly');
    pc.write('a.bfly', '0 PC');
    await pc.engine.sync();
    final report = await tablet.engine.sync();
    expect(report.waiting, {'a.bfly'});
    expect(tablet.read('a.bfly'), '0');
    tablet.write('a.bfly', '0 Tablet');
    await tablet.engine.sync();
    expect(tablet.read('a.bfly'), '0 Tablet');
    await both();
    expect(pc.contents().values.toSet(), {'0 Tablet', '0 PC'});
  });

  test('Upload im selben Moment: die ersetzte Fassung wird gerettet', () async {
    tablet.write('a.bfly', '0');
    await both();
    tablet.write('a.bfly', '0 Tablet');
    var done = false;
    drive.before = (request) async {
      if (done || request.method != 'PATCH') return;
      done = true;
      pc.write('a.bfly', '0 PC');
      await pc.engine.sync();
    };
    await tablet.engine.sync();
    expect(done, isTrue);
    await both();
    await both();
    expect(tablet.contents().values.toSet(), {'0 Tablet', '0 PC'});
    expect(pc.contents(), tablet.contents());
  });

  test('gleicher Name auf zwei Geräten zugleich angelegt', () async {
    tablet.write('Neu.bfly', 'T');
    pc.write('Neu.bfly', 'P');
    await Future.wait([tablet.engine.sync(), pc.engine.sync()]);
    await both();
    await both();
    expect(tablet.contents().values.toSet(), {'T', 'P'});
    expect(pc.contents(), tablet.contents());
  });

  test('verlorene Antwort erzeugt keine doppelte Datei', () async {
    tablet.write('a.bfly', '1');
    drive.failAfter = 0.5;
    for (var i = 0; i < 20; i++) {
      try {
        await tablet.engine.sync();
        break;
      } on RemoteUnavailableException {
        tablet.start();
      }
    }
    drive.failAfter = 0;
    await both();
    expect(pc.contents(), {'a.bfly': '1'});
    expect(drive.files.values.where((f) => f.name == 'a.bfly').length, 1);
  });

  test('verschwundene Ordner und Massenlöschungen löschen nichts', () async {
    for (var i = 0; i < 12; i++) {
      tablet.write('$i.bfly', '$i');
    }
    await both();
    tablet.store.root.deleteSync(recursive: true);
    tablet.start();
    await tablet.engine.sync();
    expect(tablet.contents().length, 12);
    for (var i = 0; i < 11; i++) {
      tablet.file('$i.bfly').deleteSync();
    }
    await expectLater(
      tablet.engine.sync(),
      throwsA(isA<MassDeletionException>()),
    );
    await pc.engine.sync();
    expect(pc.contents().length, 12);
    await tablet.engine.sync(allowMassDeletion: true);
    await pc.engine.sync(allowMassDeletion: true);
    expect(pc.contents().length, 1);
    expect((await pc.trashed()).length, 11);
  });

  test('anderes Google-Konto löscht nichts', () async {
    tablet.write('a.bfly', '1');
    await tablet.engine.sync();
    final other = Device('Tablet', FakeDrive(2), temp)..start(account: 'neu');
    await other.engine.sync();
    expect(tablet.read('a.bfly'), '1');
    expect(other.drive.files.length, 2);
  });

  test('beschädigter Sync-Stand löscht nichts', () async {
    tablet.write('a.bfly', '1');
    await both();
    File(p.join(tablet.folder.path, 'Daten', 'sync.json'))
        .writeAsStringSync('{"acc');
    tablet.start();
    pc.write('a.bfly', '12');
    await both();
    await both();
    expect(tablet.contents().values, contains('12'));
    expect(tablet.contents(), pc.contents());
  });

  test('unerlaubte Zeichen und Groß/Klein-Doppelungen für Windows', () async {
    tablet.write('Was: ist?.bfly', '1');
    tablet.write('Test.bfly', '2');
    tablet.write('test.bfly', '3');
    await both();
    await both();
    final names = pc.contents().keys.map((e) => e.toLowerCase()).toList();
    expect(names.toSet().length, 3);
    expect(names.any((e) => RegExp(r'[:?]').hasMatch(e)), isFalse);
    expect(tablet.contents(), pc.contents());
  });

  test('leere Ordner und große Dateien', () async {
    tablet.store.root.createSync(recursive: true);
    tablet.file('Leer/x').parent.createSync();
    final big = 'x' * (5 * 1024 * 1024);
    tablet.write('gross.bfly', big);
    await both();
    expect(pc.read('gross.bfly'), big);
    expect(pc.file('Leer/x').parent.existsSync(), isTrue);
    pc.file('Leer/x').parent.deleteSync();
    await pc.engine.sync();
    await tablet.engine.sync();
    expect(tablet.file('Leer/x').parent.existsSync(), isFalse);
  });

  test('ohne Änderung kostet der Abgleich nur eine Anfrage', () async {
    tablet.write('a.bfly', '1');
    await both();
    await tablet.engine.syncIfNeeded();
    final before = drive.requests;
    await tablet.engine.syncIfNeeded();
    expect(drive.requests - before, 1);
    pc.write('a.bfly', '12');
    await pc.engine.syncIfNeeded();
    await tablet.engine.syncIfNeeded();
    expect(tablet.read('a.bfly'), '12');
  });

  test('eine veraltete Drive-Liste löscht nichts und holt nichts zurück', () async {
    tablet.write('alt.bfly', '1');
    await tablet.engine.sync();
    tablet.write('neu.bfly', '2');
    drive.stale = 1;
    await tablet.engine.sync();
    await tablet.engine.sync();
    expect(tablet.contents(), {'alt.bfly': '1', 'neu.bfly': '2'});
    expect(await tablet.store.trashEntries(), isEmpty);
    drive.stale = 0;
    await both();
    drive.stale = 1;
    await tablet.store.moveToTrash('neu.bfly');
    await tablet.engine.sync();
    await tablet.engine.sync();
    expect(tablet.contents(), {'alt.bfly': '1'});
  });

  test('ältere Versionen bleiben abrufbar', () async {
    tablet.write('a.bfly', '1');
    await both();
    pc.write('a.bfly', '12');
    await pc.engine.sync();
    await tablet.engine.sync();
    final versions = await tablet.store.versions('a.bfly');
    expect(versions.map((e) => e.file.readAsStringSync()), contains('1'));
  });

  final seeds = int.parse(Platform.environment['SEEDS'] ?? '40');
  final first = int.parse(Platform.environment['FIRST'] ?? '0');
  for (var seed = first; seed < first + seeds; seed++) {
    test('Zufallstest $seed: keine Eingabe geht verloren', () async {
      final random = Random(seed);
      final drive = FakeDrive(seed);
      final devices = [
        for (final name in ['Tablet', 'PC'])
          Device(name, drive, Directory(p.join(temp.path, 'z')), random),
      ];
      final tokens = <String>{};
      var counter = 0;

      Future<void> sync(Device device) async {
        try {
          await device.engine.sync(allowMassDeletion: true);
        } on RemoteUnavailableException {
          // Next time.
        } on Crash {
          device.start();
        }
      }

      void act(Device device) {
        final paths = device.contents().keys.toList()..sort();
        final roll = random.nextInt(10);
        if (paths.isEmpty || roll < 3) {
          final token = '<${counter++}>';
          tokens.add(token);
          final path =
              '${random.nextBool() ? 'Uni/' : ''}N${random.nextInt(5)}.bfly';
          // Like the app: a new note never replaces an existing one.
          if (device.file(path).existsSync()) {
            device.write(path, '${device.read(path)}$token');
          } else {
            device.write(path, token);
          }
          return;
        }
        final path = paths[random.nextInt(paths.length)];
        if (roll < 7) {
          final token = '<${counter++}>';
          tokens.add(token);
          device.write(path, '${device.read(path)}$token');
        } else if (roll == 7 && !device.open.contains(path)) {
          final target = device.file('V${random.nextInt(4)}/M$counter.bfly');
          counter++;
          target.parent.createSync(recursive: true);
          device.file(path).renameSync(target.path);
        } else if (roll == 8) {
          device.open.contains(path)
              ? device.open.remove(path)
              : device.open.add(path);
        }
      }

      for (var step = 0; step < 40; step++) {
        final hard = random.nextInt(3) == 0;
        drive
          ..failBefore = hard ? .1 : 0
          ..failAfter = hard ? .1 : 0
          ..busy = hard ? .1 : 0
          ..truncate = hard ? .1 : 0
          ..stale = hard ? .3 : 0
          ..offline = random.nextInt(12) == 0;
        for (final device in devices) {
          device.store.chance = hard ? .05 : 0;
        }
        final device = devices[random.nextInt(2)];
        act(device);
        if (random.nextInt(8) == 0) {
          final paths = device.contents().keys
              .where((e) => !device.open.contains(e))
              .toList();
          if (paths.isNotEmpty) {
            device.store.chance = 0;
            await device.store.moveToTrash(paths[random.nextInt(paths.length)]);
          }
        }
        switch (random.nextInt(4)) {
          case 0:
            await sync(device);
          case 1:
            await Future.wait(devices.map(sync));
          case 2:
            // The person keeps writing while the sync runs.
            final running = sync(device);
            for (var i = 0; i < 3; i++) {
              await Future<void>.delayed(Duration.zero);
              act(device);
            }
            await running;
        }
      }

      drive
        ..failBefore = 0
        ..failAfter = 0
        ..busy = 0
        ..truncate = 0
        ..stale = 0
        ..offline = false;
      for (final device in devices) {
        device.store.chance = 0;
        device.open.clear();
      }
      for (var i = 0; i < 6; i++) {
        for (final device in devices) {
          await sync(device);
        }
      }
      expect(devices[0].contents(), devices[1].contents());
      final everywhere = [
        ...devices[0].contents().values,
        for (final device in devices) ...await device.trashed(),
      ].join();
      final lost = tokens.where((e) => !everywhere.contains(e)).toList();
      expect(lost, isEmpty, reason: 'verlorene Eingaben');
      expect(utf8.encode(everywhere), isNotEmpty);
    });
  }
}

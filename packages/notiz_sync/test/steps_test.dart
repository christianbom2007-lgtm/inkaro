import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:notiz_sync/notiz_sync.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'fake_drive.dart';
import 'sync_test.dart' show Crash, Device;

Uint8List _bytes(Random random, int length) =>
    Uint8List.fromList(List.generate(length, (_) => random.nextInt(256)));

/// Notes in these tests are rows of marks such as "<7>". Only new ones appear.
Future<Uint8List?> _merge(
  String path,
  Uint8List base,
  Uint8List ours,
  Uint8List theirs,
) async {
  List<String> marks(Uint8List data) => RegExp(
    '<[^>]*>',
  ).allMatches(utf8.decode(data)).map((e) => e[0]!).toList();
  final known = {...marks(base), ...marks(ours)};
  return utf8.encode(
    utf8.decode(ours) + marks(theirs).where((e) => !known.contains(e)).join(),
  );
}

void main() {
  group('Schritte', () {
    test('führen immer genau zum neuen Inhalt', () {
      final random = Random(1);
      for (var i = 0; i < 300; i++) {
        final before = _bytes(random, random.nextInt(3000));
        final after = BytesBuilder();
        for (var j = random.nextInt(6); j > 0; j--) {
          if (random.nextBool() && before.isNotEmpty) {
            final start = random.nextInt(before.length);
            final end = start + random.nextInt(before.length - start + 1);
            after.add(before.sublist(start, end));
          } else {
            after.add(
              random.nextBool()
                  ? _bytes(random, random.nextInt(200))
                  : Uint8List(random.nextInt(400)),
            );
          }
        }
        final target = after.takeBytes();
        final steps = NoteSteps.decode(
          NoteSteps.between(before, target, from: 'a', to: 'b').encode(),
        );
        expect(steps.applyTo(before), target);
      }
    });

    test('sind klein, auch wenn vorn etwas dazukommt', () {
      final random = Random(2);
      final before = _bytes(random, 2000000);
      final after = Uint8List.fromList([
        ..._bytes(random, 5000),
        ...before.sublist(0, 700000),
        1,
        2,
        3,
        ...before.sublist(700010),
      ]);
      final data = NoteSteps.between(
        before,
        after,
        from: 'a',
        to: 'b',
      ).encode();
      expect(data.length, lessThan(5500));
      expect(NoteSteps.decode(data).applyTo(before), after);
      expect(
        () => NoteSteps.decode(data.sublist(0, data.length - 1)),
        throwsFormatException,
      );
      expect(
        () => NoteSteps.decode(data).applyTo(before.sublist(0, 1000)),
        throwsFormatException,
      );
    });
  });

  late Directory temp;
  late FakeDrive drive;
  late Device tablet, pc, old;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('schritte');
    drive = FakeDrive(1, true);
    tablet = Device('Tablet', drive, temp, null, _merge);
    pc = Device('PC', drive, temp, null, _merge);
    old = Device(
      'Alt',
      drive,
      temp,
      null,
      null,
      (_) => DriveRemote(
        client: drive.client(),
        token: ({refresh = false}) async => 'gut',
        retryDelay: Duration.zero,
      ),
    );
  });
  tearDown(() => temp.deleteSync(recursive: true));

  Future<void> sync(List<Device> devices, [int rounds = 1]) async {
    for (var i = 0; i < rounds; i++) {
      for (final device in devices) {
        await device.engine.sync();
      }
    }
  }

  String inDrive(String name) => utf8.decode(
    drive.notes.firstWhere((e) => e.name == name).revisions.last.$2,
  );
  FakeFile steps() =>
      drive.files.values.singleWhere((e) => e.name.endsWith('(Änderungen)'));

  test('eine Änderung an einem großen Heft schickt nur das Neue', () async {
    final random = Random(3);
    final note = _bytes(random, 6000000);
    tablet.file('a.bfly')
      ..createSync(recursive: true)
      ..writeAsBytesSync(note);
    await sync([tablet, pc]);
    drive.sent = 0;
    for (var i = 1; i <= 5; i++) {
      note.setRange(i * 100000, i * 100000 + 3000, _bytes(random, 3000));
      tablet.file('a.bfly').writeAsBytesSync(note);
      await tablet.engine.sync();
      await pc.engine.sync();
      expect(pc.file('a.bfly').readAsBytesSync(), note);
    }
    expect(drive.sent, lessThan(60000));
  });

  test('ein altes Gerät sieht ein ganzes Heft, später das neueste', () async {
    tablet.write('a.bfly', '<1>');
    await sync([tablet, pc, old]);
    tablet.write('a.bfly', '<1><2>');
    await sync([tablet, pc, old]);
    expect(pc.read('a.bfly'), '<1><2>');
    expect(old.contents(), {'a.bfly': '<1>'});
    tablet
      ..finishAfter = Duration.zero
      ..start();
    await sync([tablet, pc, old]);
    expect(inDrive('a.bfly'), '<1><2>');
    expect(old.contents(), {'a.bfly': '<1><2>'});
    expect(tablet.contents(), pc.contents());
  });

  test('ein offenes Heft bleibt bei den Schritten', () async {
    tablet
      ..finishAfter = Duration.zero
      ..start()
      ..open.add('a.bfly')
      ..write('a.bfly', '<1>');
    await sync([tablet]);
    tablet.write('a.bfly', '<1><2>');
    await sync([tablet], 3);
    expect(inDrive('a.bfly'), '<1>');
    tablet.open.clear();
    await sync([tablet]);
    expect(inDrive('a.bfly'), '<1><2>');
  });

  for (final holder in ['Tablet', 'PC']) {
    test('altes Gerät schreibt dazwischen, $holder rettet', () async {
      tablet.write('a.bfly', '<1>');
      await sync([tablet, pc, old]);
      tablet.write('a.bfly', '<1><2>');
      await sync([tablet, pc]);
      old.write('a.bfly', '<1><3>');
      await sync([old]);
      expect(inDrive('a.bfly'), '<1><3>');
      final device = holder == 'PC' ? pc : tablet;
      device
        ..finishAfter = Duration.zero
        ..start();
      await sync([device], 2);
      await sync([tablet, pc, old], 2);
      for (final device in [tablet, pc, old]) {
        expect(device.contents().keys, ['a.bfly']);
        for (final mark in ['<1>', '<2>', '<3>']) {
          expect(device.read('a.bfly'), contains(mark));
        }
      }
    });
  }

  test('gelöschte Schritte nehmen niemandem etwas weg', () async {
    tablet.write('a.bfly', '<1>');
    await sync([tablet, pc]);
    tablet.write('a.bfly', '<1><2>');
    await sync([tablet, pc]);
    steps().trashed = true;
    drive.changes.add(steps().id);
    await sync([pc, tablet], 2);
    expect(tablet.contents(), {'a.bfly': '<1><2>'});
    expect(pc.contents(), {'a.bfly': '<1><2>'});
    pc.write('a.bfly', '<1><2><3>');
    await sync([pc, tablet], 2);
    pc.write('a.bfly', '<1><2><3><4>');
    await sync([pc, tablet], 2);
    expect(tablet.contents(), {'a.bfly': '<1><2><3><4>'});
  });

  test('mit dem Heft gehen auch seine Schritte in den Papierkorb', () async {
    tablet.write('a.bfly', '<1>');
    await sync([tablet, pc]);
    tablet.write('a.bfly', '<1><2>');
    await sync([tablet, pc]);
    await tablet.store.moveToTrash('a.bfly');
    await sync([tablet, pc]);
    expect(pc.contents(), isEmpty);
    expect(await pc.trashed(), ['<1><2>']);
    expect(steps().trashed, isTrue);
  });

  test('zurück zum alten Inhalt', () async {
    tablet.write('a.bfly', '<1>');
    await sync([tablet, pc]);
    tablet.write('a.bfly', '<1><2>');
    await sync([tablet, pc]);
    tablet.write('a.bfly', '<1>');
    await sync([tablet, pc]);
    expect(pc.contents(), {'a.bfly': '<1>'});
    // The same without anything to compare with.
    tablet.write('a.bfly', '<1><2>');
    await sync([tablet, pc]);
    final kept = Directory(p.join(tablet.folder.path, 'Schritte'));
    kept.deleteSync(recursive: true);
    tablet.write('a.bfly', '<1>');
    await sync([tablet, pc], 2);
    expect(pc.contents(), {'a.bfly': '<1>'});
    expect(tablet.contents(), {'a.bfly': '<1>'});
  });

  test('zwei Geräte zugleich: zusammengeführt statt verdoppelt', () async {
    tablet.write('a.bfly', '<1>');
    await sync([tablet, pc]);
    for (var i = 0; i < 4; i++) {
      tablet.write('a.bfly', '${tablet.read('a.bfly')}<t$i>');
      pc.write('a.bfly', '${pc.read('a.bfly')}<p$i>');
      await Future.wait([tablet.engine.sync(), pc.engine.sync()]);
      await sync([tablet, pc], 2);
      expect(tablet.contents().keys, ['a.bfly']);
      expect(pc.contents(), tablet.contents());
      expect(pc.read('a.bfly'), allOf(contains('<t$i>'), contains('<p$i>')));
    }
  });

  test('beide schreiben im offenen Heft und finden danach zusammen', () async {
    tablet.write('a.bfly', '<1>');
    await sync([tablet, pc]);
    tablet.open.add('a.bfly');
    pc.open.add('a.bfly');
    for (var i = 0; i < 4; i++) {
      tablet.write('a.bfly', '${tablet.read('a.bfly')}<t$i>');
      await sync([tablet]);
      pc.write('a.bfly', '${pc.read('a.bfly')}<p$i>');
      await sync([pc]);
    }
    // Nothing was exchanged under anybody's hands.
    expect(tablet.read('a.bfly'), '<1><t0><t1><t2><t3>');
    expect(pc.read('a.bfly'), '<1><p0><p1><p2><p3>');
    tablet.open.clear();
    pc.open.clear();
    await sync([tablet, pc], 2);
    expect(tablet.contents().keys, ['a.bfly']);
    expect(pc.contents(), tablet.contents());
    for (var i = 0; i < 4; i++) {
      expect(pc.read('a.bfly'), allOf(contains('<t$i>'), contains('<p$i>')));
    }
  });

  test('lässt es sich nicht zusammenführen, bleiben beide', () async {
    final tablet = Device('T', drive, temp, null, (_, _, _, _) async => null);
    tablet.write('a.bfly', '<1>');
    await sync([tablet, pc]);
    tablet.write('a.bfly', '<1><t>');
    pc.write('a.bfly', '<1><p>');
    await sync([pc, tablet]);
    await sync([pc, tablet], 2);
    expect(tablet.contents().values.toSet(), {'<1><t>', '<1><p>'});
    expect(pc.contents(), tablet.contents());
  });

  final seeds = int.parse(Platform.environment['SEEDS'] ?? '40');
  final first = int.parse(Platform.environment['FIRST'] ?? '0');
  for (final withOld in [false, true]) {
    for (var seed = first; seed < first + seeds; seed++) {
      test('Zufallstest $seed, altes Gerät: $withOld', () async {
        final random = Random(seed);
        // Sometimes the changes are too large, so that the whole note goes up.
        final drive = FakeDrive(seed, true, 0, seed.isEven ? 1000 : 30);
        final devices = [
          for (final name in ['Tablet', 'PC'])
            Device(name, drive, temp, random, _merge)
              ..finishAfter = Duration(milliseconds: seed % 3 * 20)
              ..start(),
          if (withOld)
            Device(
              'Alt',
              drive,
              temp,
              random,
              null,
              (_) => DriveRemote(
                client: drive.client(),
                token: ({refresh = false}) async => 'gut',
                retryDelay: Duration.zero,
              ),
            ),
        ];
        final marks = <String>{};

        Future<void> run(Device device) async {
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
          if (paths.isNotEmpty && roll == 8) {
            final path = paths[random.nextInt(paths.length)];
            if (!device.open.remove(path)) device.open.add(path);
            return;
          }
          if (paths.isNotEmpty && roll == 9) {
            final path = paths[random.nextInt(paths.length)];
            final target = device.file('V/M${marks.length}.bfly');
            if (device.open.contains(path) || target.existsSync()) return;
            target.parent.createSync(recursive: true);
            device.file(path).renameSync(target.path);
            return;
          }
          final mark = '<${marks.length}>';
          marks.add(mark);
          final path = paths.isEmpty || roll == 0
              ? 'N${random.nextInt(3)}.bfly'
              : paths[random.nextInt(paths.length)];
          device.write(path, '${device.read(path) ?? ''}$mark');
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
          if (random.nextInt(25) == 0) {
            final all = drive.files.values
                .where((e) => e.properties['schritte'] == '1')
                .toList();
            if (all.isNotEmpty) all[random.nextInt(all.length)].trashed = true;
          }
          final device = devices[random.nextInt(devices.length)];
          act(device);
          switch (random.nextInt(4)) {
            case 0:
              await run(device);
            case 1:
              await Future.wait(devices.map(run));
            case 2:
              final running = run(device);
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
          device
            ..finishAfter = Duration.zero
            ..start();
        }
        for (var i = 0; i < 6; i++) {
          for (final device in devices) {
            await run(device);
          }
        }
        for (final device in devices) {
          expect(device.contents(), devices.first.contents());
        }
        expect({
          for (final note in drive.notes)
            if (!drive.isTrashed(note)) utf8.decode(note.revisions.last.$2),
        }, devices.first.contents().values.toSet());
        final everywhere = [
          ...devices.first.contents().values,
          for (final device in devices) ...await device.trashed(),
        ].join();
        expect(
          marks.where((e) => !everywhere.contains(e)),
          isEmpty,
          reason: 'verlorene Eingaben',
        );
      });
    }
  }
}

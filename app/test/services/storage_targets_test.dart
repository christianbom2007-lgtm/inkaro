import 'dart:io';

import 'package:butterfly/dialogs/connections.dart';
import 'package:butterfly/services/drive_sync.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notiz_sync/notiz_sync.dart';

import '../../../packages/notiz_sync/test/fake_webdav.dart';

class _Secrets implements SecretStore {
  final values = <String, String>{};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String? value) async =>
      value == null ? values.remove(key) : values[key] = value;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;
  late _Secrets secrets;
  setUp(() {
    temp = Directory.systemTemp.createTempSync('speicher');
    secrets = _Secrets();
  });
  tearDown(() => temp.deleteSync(recursive: true));

  LocalStore store() => LocalStore(
    Directory('${temp.path}/Dokumente'),
    Directory('${temp.path}/Sicherung'),
  );
  File note(String name) =>
      File('${temp.path}/Dokumente/$name')..createSync(recursive: true);

  DriveSync open([FakeWebDav? server]) {
    final sync = DriveSync(
      secrets: secrets,
      client: server?.client(),
      openStore: () async => store(),
      interval: const Duration(hours: 1),
    );
    addTearDown(sync.close);
    return sync;
  }

  Future<void> settled(DriveSync sync) => Future.doWhile(() async {
    await Future<void>.delayed(const Duration(milliseconds: 5));
    return sync.state.status == DriveStatus.syncing;
  }).timeout(const Duration(seconds: 10));

  test('ein eigener Ordner bleibt nach dem Neustart verbunden', () async {
    note('a.bfly').writeAsStringSync('eins');
    final chosen = Directory('${temp.path}/Stick')..createSync();
    final first = open();
    await first.connectFolder(chosen);
    await settled(first);
    expect(first.state.status, DriveStatus.idle);
    expect(first.state.service, SyncTarget.folder);
    final copy = File('${chosen.path}/Inkaro/a.bfly');
    expect(copy.readAsStringSync(), 'eins');
    await first.close();

    copy.writeAsStringSync('eins zwei');
    final second = open();
    await second.start();
    await settled(second);
    expect(note('a.bfly').readAsStringSync(), 'eins zwei');

    // Unplugged: nothing is deleted, and it goes on by itself later.
    chosen.renameSync('${temp.path}/weg');
    await second.syncNow();
    expect(second.state.status, DriveStatus.offline);
    expect(note('a.bfly').readAsStringSync(), 'eins zwei');

    await second.signOut();
    expect(second.state.status, DriveStatus.signedOut);
    expect(secrets.values, isEmpty);
  });

  test('ein WebDAV-Server mit richtigem und falschem Passwort', () async {
    note('a.bfly').writeAsStringSync('eins');
    final server = FakeWebDav();
    final sync = open(server);
    await expectLater(
      sync.connectServer(FakeWebDav.root, 'ich', 'falsch'),
      throwsA(isA<RemoteAuthException>()),
    );
    expect(sync.state.status, DriveStatus.signedOut);
    expect(secrets.values, isEmpty);

    await sync.connectServer(FakeWebDav.root, 'ich', 'gut');
    await settled(sync);
    expect(sync.state.status, DriveStatus.idle);
    expect(sync.state.email, 'ich auf wolke.test');
    expect(server.nodes.keys, contains('a.bfly'));

    // Changing the place never looks like deleted notes.
    await sync.connectFolder(temp.createTempSync('Neu'));
    await settled(sync);
    expect(sync.state.service, SyncTarget.folder);
    expect(note('a.bfly').readAsStringSync(), 'eins');
    expect(server.nodes.keys, contains('a.bfly'));
  });

  test('Adressen dürfen kurz geschrieben werden', () {
    expect('${serverAddress(' cloud.test/ ')}', 'https://cloud.test');
    expect(
      '${serverAddress('https://a.test/dav/', notesFolder: true)}',
      'https://a.test/dav/Inkaro',
    );
    expect(
      '${serverAddress('http://192.168.0.2:81/Inkaro', notesFolder: true)}',
      'http://192.168.0.2:81/Inkaro',
    );
    expect(serverAddress(''), isNull);
  });

  testWidgets(
    'Gespeichertes geht von selbst hinaus, spätestens beim Weglegen',
    (tester) async {
      await tester.runAsync(() async {
        note('a.bfly').writeAsStringSync('eins');
        final chosen = Directory('${temp.path}/Stick')..createSync();
        final sync = DriveSync(
          secrets: secrets,
          openStore: () async => store(),
          interval: const Duration(milliseconds: 50),
          restingInterval: const Duration(milliseconds: 50),
        );
        addTearDown(sync.close);
        await sync.start();
        await sync.connectFolder(chosen);
        await settled(sync);
        // A note saved here arrives without anyone asking.
        note('a.bfly').writeAsStringSync('eins zwei');
        final copy = File('${chosen.path}/Inkaro/a.bfly');
        for (var i = 0; i < 100 && copy.readAsStringSync() == 'eins'; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
        expect(copy.readAsStringSync(), 'eins zwei');
        // An open one waits, but not when the app goes to the background.
        DriveSync.opened('a.bfly');
        addTearDown(() => DriveSync.closed('a.bfly'));
        note('a.bfly').writeAsStringSync('eins zwei drei');
        await Future<void>.delayed(const Duration(milliseconds: 400));
        expect(copy.readAsStringSync(), 'eins zwei');
        sync.didChangeAppLifecycleState(AppLifecycleState.paused);
        await Future<void>.delayed(const Duration(milliseconds: 900));
        expect(copy.readAsStringSync(), 'eins zwei drei');
      });
    },
  );
}

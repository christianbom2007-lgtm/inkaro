import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:butterfly/services/drive_sync.dart';
import 'package:butterfly/services/note_shares.dart';
import 'package:butterfly/services/trash.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:notiz_sync/notiz_sync.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../packages/notiz_sync/test/fake_drive.dart';

class _Secrets implements SecretStore {
  final Map<String, String> values;
  _Secrets(this.values);
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String? value) async =>
      value == null ? values.remove(key) : values[key] = value;
}

List<int> _note(String name) =>
    NoteData(Archive())
        .setMetadata(FileMetadata(type: NoteFileType.document, name: name))
        .addPage(DocumentPage(), 'Seite 1')
        .$1
        .toFile()
        .data;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp, notes;
  late FakeDrive cloud;
  late DriveSync sync;
  late NoteShares shares;

  LocalStore store() => LocalStore(notes, Directory('${temp.path}/Sicherung'));

  Future<NoteShares> open() async {
    final result = NoteShares(
      sync,
      openStore: () async => store(),
      draw: (note, target, between) async {
        await between();
        await target.writeAsString('%PDF ${note.name}');
      },
    );
    addTearDown(result.close);
    await result.start();
    return result;
  }

  Future<void> start({bool signedIn = true}) async {
    final drive = cloud.client();
    sync = DriveSync(
      secrets: _Secrets(signedIn ? {'token': 'dauerhaft', 'email': 'ich'} : {}),
      client: MockClient((request) async {
        if (request.url.host == 'oauth2.googleapis.com') {
          return http.Response('{"access_token":"gut","expires_in":3600}', 200);
        }
        return http.Response.fromStream(
          await drive.send(
            http.Request(request.method, request.url)
              ..headers.addAll(request.headers)
              ..bodyBytes = request.bodyBytes,
          ),
        );
      }),
      openStore: () async => store(),
      interval: const Duration(hours: 1),
    );
    addTearDown(sync.close);
    await sync.start();
    shares = await open();
  }

  /// What a stranger could look at.
  List<FakeFile> public() => [
    for (final file in cloud.files.values)
      if (file.open) file,
  ];

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    temp = Directory.systemTemp.createTempSync('teilen');
    notes = Directory('${temp.path}/Dokumente')..createSync();
    Directory('${notes.path}/Uni').createSync();
    File('${notes.path}/Uni/Mathe.bfly').writeAsBytesSync(_note('Mathe'));
    File('${notes.path}/Tagebuch.bfly').writeAsBytesSync(_note('Tagebuch'));
    cloud = FakeDrive();
  });
  tearDown(() => temp.deleteSync(recursive: true));

  test('nur das gewählte Notizbuch wird öffentlich', () async {
    await start();
    expect(await shares.load(), isEmpty);
    expect(public(), isEmpty);

    final shared = await shares.share('/Uni/Mathe.bfly');
    expect(shared.link.link.host, 'drive.google.com');
    expect(public().single.name, 'Mathe.pdf');
    expect(utf8.decode(public().single.revisions.last.$2), '%PDF Mathe');
    // The folder around it stays closed.
    final folder = cloud.files[public().single.parent]!;
    expect((folder.name, folder.open), ('Inkaro geteilt', false));

    final found = (await shares.load()).single;
    expect((found.path, found.newer), ('Uni/Mathe.bfly', false));
    expect(shares.countIn(['/Uni']), 1);
    expect(shares.countIn(['Tagebuch.bfly', 'Un']), 0);
  });

  test('neuer Stand erst auf Wunsch und unter demselben Link', () async {
    await start();
    final shared = await shares.share('Uni/Mathe.bfly');
    File('${notes.path}/Uni/Mathe.bfly').writeAsBytesSync(_note('Mathe 2'));

    final older = (await shares.load()).single;
    expect(older.newer, isTrue);
    expect(utf8.decode(public().single.revisions.last.$2), '%PDF Mathe');

    await shares.update(older);
    final now = (await shares.load()).single;
    expect((now.link.link, now.newer), (shared.link.link, false));
    expect(utf8.decode(public().single.revisions.last.$2), '%PDF Mathe 2');
  });

  test('nach dem Beenden ist die Datei weg, der nächste Link neu', () async {
    await start();
    final first = await shares.share('Uni/Mathe.bfly');
    await shares.stop(first.link);
    // Not even in the trash, where Drive would still show it.
    expect(cloud.files[first.link.id], isNull);
    expect(await shares.load(), isEmpty);
    expect(shares.state, isEmpty);
    expect(File('${notes.path}/Uni/Mathe.bfly').existsSync(), isTrue);

    final second = await shares.share('Uni/Mathe.bfly');
    expect(second.link.link, isNot(first.link.link));
  });

  test('umbenannt bleibt es dasselbe geteilte Notizbuch', () async {
    await start();
    final shared = await shares.share('Uni/Mathe.bfly');
    Directory('${notes.path}/Uni').renameSync('${notes.path}/Studium');
    await moveOlderVersions('/Uni', '/Studium', folder: true);
    File('${notes.path}/Studium/Mathe.bfly')
        .renameSync('${notes.path}/Studium/Analysis.bfly');
    await moveOlderVersions('/Studium/Mathe.bfly', '/Studium/Analysis.bfly');
    await pumpEventQueue();

    // Also after the app was closed in between.
    final again = (await (await open()).load()).single;
    expect(again.path, 'Studium/Analysis.bfly');
    expect(again.link.link, shared.link.link);
    expect(public().single.name, 'Analysis.pdf');
  });

  test('gelöscht bleibt es in der Liste und lässt sich beenden', () async {
    await start();
    await shares.share('Uni/Mathe.bfly');
    File('${notes.path}/Uni/Mathe.bfly').deleteSync();
    final left = (await shares.load()).single;
    expect((left.path, left.title), (null, 'Mathe'));
    expect(shares.state, hasLength(1));
    await shares.stop(left.link);
    expect(public(), isEmpty);
  });

  test('verbietet das Konto Links, bleibt nichts liegen', () async {
    await start();
    cloud.canShare = false;
    await expectLater(
      shares.share('Uni/Mathe.bfly'),
      throwsA(
        isA<ShareProblem>().having(
          (e) => e.message,
          'Text',
          contains('Schule'),
        ),
      ),
    );
    expect(await shares.load(), isEmpty);
  });

  test('abgebrochen wird nichts öffentlich', () async {
    await start();
    // Once while drawing, once after the upload.
    for (final after in [0, 1]) {
      var asked = 0;
      await expectLater(
        shares.share('Uni/Mathe.bfly', cancelled: () => asked++ >= after),
        throwsA(isA<ShareCancelled>()),
      );
      expect(public(), isEmpty);
      expect(await shares.load(), isEmpty);
    }
  });

  test('ohne Google Drive gibt es keinen Link', () async {
    await start(signedIn: false);
    await expectLater(
      shares.share('Uni/Mathe.bfly'),
      throwsA(isA<ShareProblem>()),
    );
    expect(cloud.requests, 0);
  });
}

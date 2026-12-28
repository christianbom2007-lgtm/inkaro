import 'dart:convert';
import 'dart:io';

import 'package:butterfly/services/claude_chapters.dart';
import 'package:butterfly/services/drive_sync.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:notiz_sync/notiz_sync.dart';

import '../../../packages/notiz_sync/test/fake_drive.dart';

class _Secrets implements SecretStore {
  final values = {'token': 'dauerhaft', 'email': 'ich'};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String? value) async =>
      value == null ? values.remove(key) : values[key] = value;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('liest nur, was unter einem Notizbuch steht', () {
    // As Google hands it out.
    final notes = ClaudeChapters.parse(
      '\uFEFFInkaro Kapitel\r\nSeite 1: Verirrt\r\n\r\n'
      'Notizbuch: Semester 1/DM1.bfly\r\n'
      'Seite 2 [Seite 2], 6 %: Induktion\r\n'
      '- Seite 2 [Seite 2], 25 %: Summe\r\n'
      'Notizbuch: Leer\r\n',
    );
    expect(notes.keys, ['semester 1/dm1', 'leer']);
    expect(notes['semester 1/dm1'], [
      (number: 2, page: 'Seite 2', share: .06, name: 'Induktion', sub: false),
      (number: 2, page: 'Seite 2', share: .25, name: 'Summe', sub: true),
    ]);
  });

  test('das Dokument kommt auf die Geräte, die Notizen bleiben', () async {
    final temp = await Directory.systemTemp.createTemp('kapitel');
    addTearDown(() => temp.delete(recursive: true));
    final cloud = FakeDrive();
    final drive = cloud.client();
    String? document;
    var version = 1, exports = 0;
    final client = MockClient((request) async {
      final url = request.url;
      http.Response json(Object value) => http.Response.bytes(
        utf8.encode(jsonEncode(value)),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
      if (url.host == 'oauth2.googleapis.com') {
        return json({'access_token': 'gut', 'expires_in': 3600});
      }
      if (url.path.endsWith('/export')) {
        exports++;
        return http.Response.bytes(utf8.encode(document!), 200);
      }
      if (url.queryParameters['q']?.contains(ClaudeChapters.mark) ?? false) {
        return json({
          'files': [
            if (document != null) {'id': 'doc', 'version': '$version'},
          ],
        });
      }
      if (request.method == 'POST' && request.body.contains('.document')) {
        final body = jsonDecode(request.body) as Map;
        expect(body['appProperties'], {ClaudeChapters.mark: '1'});
        document = '';
        return json({'id': 'doc'});
      }
      return http.Response.fromStream(
        await drive.send(
          http.Request(request.method, url)
            ..headers.addAll(request.headers)
            ..bodyBytes = request.bodyBytes,
        ),
      );
    });
    final notes = Directory('${temp.path}/Notizen')..createSync();
    Future<LocalStore> store() async =>
        LocalStore(notes, Directory('${temp.path}/Daten'));
    final sync = DriveSync(
      secrets: _Secrets(),
      client: client,
      openStore: store,
      interval: const Duration(hours: 1),
    );
    addTearDown(sync.close);
    await sync.start();
    await sync.stream.firstWhere((e) => e.status == DriveStatus.idle);

    ClaudeChapters open() =>
        ClaudeChapters(sync, openStore: store, pause: Duration.zero);
    final chapters = open();
    await chapters.start();
    await chapters.look();
    // Nothing is made in somebody's Drive without being asked.
    expect(document, isNull);
    expect(chapters.state.found, isFalse);

    expect(await chapters.create(), isTrue);
    document = 'Notizbuch: Uni/DM1\nSeite 1: A\nSeite 2: B';
    version++;
    await chapters.look();
    expect(chapters.of('/Uni/DM1.bfly').map((e) => e.name), ['A', 'B']);
    final read = exports;
    await chapters.look();
    expect(exports, read, reason: 'nichts Neues');

    await chapters.hide('Uni/DM1.bfly', 'A');
    await chapters.close();

    // The next start knows it without a connection.
    cloud.offline = true;
    final later = open();
    addTearDown(later.close);
    await later.start();
    expect(later.state.found, isTrue);
    expect(later.of('uni/dm1.bfly').map((e) => e.name), ['B']);
    expect(notes.listSync(), isEmpty);
  });
}

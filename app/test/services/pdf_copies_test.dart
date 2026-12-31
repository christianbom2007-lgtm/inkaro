import 'dart:convert';
import 'dart:io';

import 'package:butterfly/dialogs/connections.dart';
import 'package:butterfly/models/defaults.dart';
import 'package:butterfly/services/drive_sync.dart';
import 'package:butterfly/services/obsidian_sync.dart';
import 'package:butterfly/services/note_shares.dart';
import 'package:butterfly/services/pdf_copies.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:notiz_sync/notiz_sync.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
  late Directory temp;
  late FakeDrive cloud;
  late List<String> drawn;

  http.Client client() {
    final drive = cloud.client();
    return MockClient((request) async {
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
    });
  }

  /// One device with its own folder.
  Future<(DriveSync, PdfCopies, Directory)> device(String name) async {
    final folder = Directory('${temp.path}/$name/Dokumente')
      ..createSync(recursive: true);
    LocalStore store() =>
        LocalStore(folder, Directory('${temp.path}/$name/Sicherung'));
    final sync = DriveSync(
      secrets: _Secrets(),
      client: client(),
      openStore: () async => store(),
      interval: const Duration(hours: 1),
    );
    final copies = PdfCopies(
      sync,
      interval: const Duration(hours: 1),
      openStore: () async => store(),
      describe: (note, title) async {
        final text = utf8.decode(note);
        return text.startsWith('geheim') ? null : '---\n---\n$title: $text';
      },
      draw: (note, target, _) async {
        final text = utf8.decode(note);
        if (text.startsWith('geheim')) return false;
        drawn.add('$name: $text');
        await target.writeAsString('%PDF $text');
        return true;
      },
    );
    addTearDown(sync.close);
    addTearDown(copies.close);
    await sync.start();
    return (sync, copies, folder);
  }

  Future<void> settled(DriveSync sync) => Future.doWhile(() async {
    await Future<void>.delayed(const Duration(milliseconds: 5));
    return sync.state.lastSync == null ||
        sync.state.status == DriveStatus.syncing;
  }).timeout(const Duration(seconds: 20));

  Map<String, String> pdfs() => {
    for (final file in cloud.files.values)
      if (file.name.endsWith('.pdf') && !cloud.isTrashed(file))
        file.name: utf8.decode(file.revisions.last.$2),
  };

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    temp = Directory.systemTemp.createTempSync('pdf');
    cloud = FakeDrive();
    drawn = [];
  });
  tearDown(() => temp.deleteSync(recursive: true));

  test('nur wenn gewünscht, und nur ein Gerät zeichnet', () async {
    final (sync, copies, folder) = await device('Tablet');
    File('${folder.path}/Heft.bfly').writeAsStringSync('eins');
    File('${folder.path}/Tagebuch.bfly').writeAsStringSync('geheim');
    await sync.syncNow();
    await settled(sync);
    await copies.updateNow();
    expect(pdfs(), isEmpty);

    await copies.turn(true);
    await copies.updateNow();
    expect(copies.state.message, isNull);
    expect(pdfs(), {'Heft.pdf': '%PDF eins'});

    // Nothing changed: Google is not even asked.
    final before = cloud.requests;
    await copies.updateNow();
    expect(cloud.requests, before);

    final (other, second, there) = await device('PC');
    await settled(other);
    expect(File('${there.path}/Heft.bfly').readAsStringSync(), 'eins');
    // The copies never turn up among the notes.
    expect(there.listSync(), hasLength(2));
    await second.turn(true);
    await second.updateNow();
    expect(drawn, ['Tablet: eins']);

    File('${there.path}/Heft.bfly').writeAsStringSync('zwei');
    await other.syncNow();
    await second.updateNow();
    expect(pdfs(), {'Heft.pdf': '%PDF zwei'});
    expect(second.state.lastUpdate, isNotNull);
  });

  test('ab Werk an, und wer es ausschaltet, behält es aus', () async {
    final (_, copies, _) = await device('Tablet');
    await copies.start();
    expect(copies.state.on, isTrue);
    await copies.turn(false);

    final (_, again, _) = await device('Tablet');
    await again.start();
    expect(again.state.on, isFalse);
  });

  test('neben jedem PDF liegt der Text', () async {
    final (sync, copies, folder) = await device('Tablet');
    File('${folder.path}/Heft.bfly').writeAsStringSync('eins');
    File('${folder.path}/Tagebuch.bfly').writeAsStringSync('geheim');
    await settled(sync);
    await sync.syncNow();
    await copies.turn(true);
    await copies.updateNow();
    final texts = {
      for (final file in cloud.files.values)
        if (file.name.endsWith('.md') && !cloud.isTrashed(file))
          file.name: utf8.decode(file.revisions.last.$2),
    };
    expect(texts, {'Heft.md': '---\n---\nHeft: eins'});
  });

  test('ein neues Gerät ohne Netz räumt nichts weg', () async {
    final (sync, copies, folder) = await device('Tablet');
    File('${folder.path}/Heft.bfly').writeAsStringSync('eins');
    await settled(sync);
    await sync.syncNow();
    await copies.turn(true);
    await copies.updateNow();
    expect(pdfs(), hasLength(1));

    cloud.offline = true;
    final (_, second, _) = await device('Neu');
    await second.turn(true);
    await second.updateNow();
    cloud.offline = false;
    await second.updateNow();
    expect(pdfs(), hasLength(1));
  });

  test('Sicherung testen findet Fehlendes und Unlesbares', () async {
    final (sync, _, folder) = await device('Tablet');
    final note = DocumentDefaults.createDocument(name: 'Heft').exportAsBytes();
    File('${folder.path}/Heft.bfly').writeAsBytesSync(note);
    await settled(sync);
    var check = (await sync.checkBackup())!;
    expect(check.isGood, isTrue);
    expect((check.notes, check.safe), (1, 1));
    expect(check.tried, ['Heft.bfly']);

    // Arrives whole, but nobody could open it.
    File('${folder.path}/Kaputt.bfly').writeAsStringSync('kein Heft');
    check = (await sync.checkBackup())!;
    expect(check.missing, isEmpty);
    expect(check.broken, ['Kaputt.bfly']);
    expect(check.isGood, isFalse);

    // Nothing was changed by looking.
    expect(File('${folder.path}/Heft.bfly').readAsBytesSync(), note);
    await sync.signOut();
    expect(await sync.checkBackup(), isNull);
  });

  test('die Uhrzeit der Sicherung', () {
    final now = DateTime(2026, 3, 1, 8);
    expect(savedAt(null), 'noch nie');
    expect(savedAt(DateTime(2026, 3, 1, 7, 5), now: now), 'heute, 07:05 Uhr');
    expect(
      savedAt(DateTime(2026, 2, 28, 23, 59), now: now),
      'gestern, 23:59 Uhr',
    );
    expect(savedAt(DateTime(2026, 2, 3, 12), now: now), '03.02., 12:00 Uhr');
  });

  testWidgets('der Schalter steht bei Google Drive', (tester) async {
    await tester.runAsync(() async {
      final (sync, copies, _) = await device('Tablet');
      await settled(sync);
      await tester.pumpWidget(
        MultiBlocProvider(
          providers: [
            BlocProvider.value(value: sync),
            BlocProvider.value(value: copies),
            BlocProvider(create: (_) => ObsidianSync()),
            BlocProvider(create: (_) => NoteShares(sync)),
          ],
          child: const MaterialApp(home: Scaffold(body: ConnectionsDialog())),
        ),
      );
      await tester.pump();
      expect(find.textContaining('Inkaro PDF'), findsOneWidget);
      expect(find.text('Geteilte Notizbücher'), findsOneWidget);
      await tester.tap(find.byType(Switch));
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await tester.pump();
      expect(copies.state.on, isTrue);
      expect(tester.takeException(), isNull);
    });
  });
}

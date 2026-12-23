import 'dart:convert';
import 'dart:io';

import 'package:butterfly/services/drive_sync.dart';
import 'package:butterfly/services/google_auth.dart';
import 'package:butterfly/services/google_tasks.dart';
import 'package:butterfly/services/own_tasks.dart';
import 'package:butterfly/services/task_widget.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lw_file_system/lw_file_system.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Secrets implements SecretStore {
  final String? token;
  const _Secrets(this.token);
  @override
  Future<String?> read(String key) async => token;
  @override
  Future<void> write(String key, String? value) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late OwnTasks own;
  final sent = <String>[];
  var offline = false;

  GoogleTasks google({bool signedIn = true}) => GoogleTasks(
    secrets: _Secrets(signedIn ? 'dauerhaft' : null),
    googleClient: () => const GoogleClient('x', 'y'),
    client: MockClient((request) async {
      if (offline) throw http.ClientException('kein Netz');
      if (request.url.host == 'oauth2.googleapis.com') {
        return http.Response('{"access_token":"k","expires_in":3600}', 200);
      }
      if (request.method != 'GET') {
        sent.add('${request.method} ${request.url.path} ${request.body}');
      }
      return http.Response('{"items":[]}', 200);
    }),
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    sent.clear();
    offline = false;
    own = OwnTasks();
    await own.load();
  });
  tearDown(() => own.close());

  test('das Zuletzt-Widget kennt nur Notizbücher auf diesem Gerät', () {
    expect(
      widgetNotes(const [
        AssetLocation(path: 'Uni/Analysis.bfly'),
        AssetLocation(path: 'fern.bfly', remote: 'wolke'),
        AssetLocation(path: '/tmp/fremd.bfly', absolute: true),
        AssetLocation(path: 'Text.tbfly'),
      ]),
      [
        {'path': 'Uni/Analysis.bfly', 'name': 'Analysis'},
        {'path': 'Text.tbfly', 'name': 'Text'},
      ],
    );
  });

  test('jedes Widget ist auch auf der Android-Seite da', () {
    const main = 'android/app/src/main';
    final channel = File('$main/java/dev/linwood/butterfly/TaskChannel.java')
        .readAsStringSync();
    final manifest = File('$main/AndroidManifest.xml').readAsStringSync();
    for (final widget in HomeWidget.values) {
      if (widget.id case final id?) {
        final name = RegExp('case "$id":\\s+return (\\w+)\\.class;')
            .firstMatch(channel)?[1];
        expect(name, isNotNull, reason: id);
        expect(manifest, contains('android:name=".$name"'));
      }
    }
  });

  test(
    'eigene Aufgaben bleiben, im Widget Fälliges zuerst, Zurücknehmen geht',
    () async {
      await own.add('Ohne Datum');
      await own.add('Später', due: DateTime(2027, 2));
      await own.add('Bald', due: DateTime(2027));
      final again = OwnTasks();
      addTearDown(again.close);
      await again.load();
      expect(
        [for (final e in again.state.open) e.title],
        ['Ohne Datum', 'Später', 'Bald'],
      );
      final first = again.state.open.last;
      await again.complete(first.id);
      expect(again.state.open, hasLength(2));
      expect(again.state.done.single.title, 'Bald');
      await again.put(first);
      expect(again.state.open.last.title, 'Bald');
      expect(again.state.done, isEmpty);
      expect(
        [for (final e in widgetTasks(again.state.open, const [])) e['title']],
        ['Bald', 'Später', 'Ohne Datum'],
      );
    },
  );

  test('das Widget hakt eigene Aufgaben ab und legt welche an', () async {
    final tasks = google(signedIn: false);
    addTearDown(tasks.close);
    await tasks.start();
    expect(await tasks.known, isTrue);
    await applyTaskAction(
      {'do': 'add', 'title': ' Milch ', 'due': '2027-01-05'},
      own,
      tasks,
    );
    expect(own.state.open.single.title, 'Milch');
    final shown = widgetTasks(own.state.open, const []);
    expect(shown.single['due'], '2027-01-05');
    await applyTaskAction({'do': 'done', 'id': shown.single['id']}, own, tasks);
    expect(own.state.open, isEmpty);
    expect(sent, isEmpty);
  });

  test('mit Google geht beides dorthin, ohne Netz erst später', () async {
    final tasks = google();
    addTearDown(tasks.close);
    await tasks.start();
    final id = widgetTasks(const [], const [
      GoogleTask(id: 'a/:b', listId: 'L', list: 'Uni', title: 'Übung'),
    ]).single['id'];
    offline = true;
    expect(await applyTaskAction({'do': 'done', 'id': id}, own, tasks), false);
    expect(
      await applyTaskAction({'do': 'add', 'title': 'x'}, own, tasks),
      false,
    );
    expect(own.state.open, isEmpty);
    offline = false;
    expect(await applyTaskAction({'do': 'done', 'id': id}, own, tasks), true);
    expect(
      await applyTaskAction({'do': 'add', 'title': 'x'}, own, tasks),
      true,
    );
    expect(sent.first, startsWith('PATCH /tasks/v1/lists/L/tasks/a'));
    expect(sent.first, contains(jsonEncode('completed')));
    expect(sent.last, contains('"title":"x"'));
  });

  test('ändern und löschen aus dem Widget', () async {
    final tasks = google(signedIn: false);
    addTearDown(tasks.close);
    await tasks.start();
    await own.add('Milch', due: DateTime(2027));
    final id = 'own:${own.state.open.single.id}';
    await applyTaskAction(
      {'do': 'edit', 'id': id, 'title': 'Brot', 'notes': 'Vollkorn'},
      own,
      tasks,
    );
    expect(own.state.open.single.title, 'Brot');
    expect(own.state.open.single.notes, 'Vollkorn');
    expect(own.state.open.single.due, isNull);
    await applyTaskAction({'do': 'delete', 'id': id}, own, tasks);
    expect(own.state.open, isEmpty);
    expect(own.state.done, isEmpty);
    // Was already gone when the change arrived.
    await applyTaskAction({'do': 'edit', 'id': id, 'title': 'x'}, own, tasks);
    expect(own.state.open, isEmpty);
  });

  test('App und Widget überschreiben sich nicht gegenseitig', () async {
    final other = OwnTasks();
    addTearDown(other.close);
    await own.load();
    await other.add('Aus dem Widget');
    await own.add('Aus der App');
    expect(
      [for (final e in own.state.open) e.title],
      ['Aus dem Widget', 'Aus der App'],
    );
  });

  test('Erledigtes von gestern verschwindet', () async {
    var now = DateTime(2027, 3, 1, 23);
    final tasks = OwnTasks(now: () => now);
    addTearDown(tasks.close);
    await tasks.remember('google:x', 'Übung');
    expect(tasks.state.done, hasLength(1));
    now = DateTime(2027, 3, 2, 8);
    await tasks.load();
    expect(tasks.state.done, isEmpty);
  });
}

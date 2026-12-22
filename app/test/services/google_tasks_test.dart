import 'dart:convert';

import 'package:butterfly/services/drive_sync.dart';
import 'package:butterfly/services/google_auth.dart';
import 'package:butterfly/services/google_tasks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _Secrets implements SecretStore {
  final values = <String, String>{'tasks_token': 'dauerhaft'};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String? value) async =>
      value == null ? values.remove(key) : values[key] = value;
}

/// Answers like Google Tasks, two entries at a time.
class _Google {
  final tasks = <Map<String, dynamic>>[
    {'id': 'a', 'title': 'Ohne Datum', 'status': 'needsAction'},
    {'id': 'b', 'title': '', 'status': 'needsAction'},
    {
      'id': 'c',
      'title': 'Übung abgeben',
      'status': 'needsAction',
      'due': '2027-01-05T00:00:00.000Z',
    },
    {
      'id': 'd',
      'title': 'Früher fällig',
      'status': 'needsAction',
      'due': '2027-01-02T00:00:00.000Z',
    },
  ];
  bool offline = false, rejectOnce = false;
  int refreshes = 0;

  Future<http.Response> answer(http.Request request) async {
    if (offline) throw http.ClientException('kein Netz');
    http.Response json(Object body, [int status = 200]) =>
        http.Response.bytes(utf8.encode(jsonEncode(body)), status);
    if (request.url.host == 'oauth2.googleapis.com') {
      refreshes++;
      return json({'access_token': 'kurz$refreshes', 'expires_in': 3600});
    }
    expect(request.headers['authorization'], 'Bearer kurz$refreshes');
    if (rejectOnce) {
      rejectOnce = false;
      return json({}, 401);
    }
    final path = request.url.path;
    if (path.endsWith('/users/@me/lists')) {
      return json({
        'items': [
          {'id': 'L', 'title': 'Uni'},
        ],
      });
    }
    if (request.method == 'POST') {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      tasks.add({...body, 'id': 'neu', 'status': 'needsAction'});
      return json(tasks.last);
    }
    if (request.method == 'DELETE') {
      tasks.removeWhere((e) => path.endsWith('/tasks/${e['id']}'));
      return http.Response('', 204);
    }
    if (request.method == 'PATCH') {
      final task = tasks.singleWhere((e) => path.endsWith('/tasks/${e['id']}'));
      task.addAll(jsonDecode(request.body) as Map<String, dynamic>);
      return json(task);
    }
    expect(request.url.queryParameters['showCompleted'], 'false');
    final open = tasks.where((e) => e['status'] != 'completed').toList();
    final from = int.parse(request.url.queryParameters['pageToken'] ?? '0');
    return json({
      'items': open.skip(from).take(2).toList(),
      if (from + 2 < open.length) 'nextPageToken': '${from + 2}',
    });
  }
}

void main() {
  late _Google google;
  late GoogleTasks tasks;
  setUp(() async {
    google = _Google();
    tasks = GoogleTasks(
      secrets: _Secrets(),
      client: MockClient(google.answer),
      googleClient: () => const GoogleClient('x', 'y'),
    );
    await tasks.start();
    await tasks.reload();
  });
  tearDown(() => tasks.close());

  List<String> titles() => [for (final e in tasks.state.tasks) e.title];

  test('zeigt alle Seiten, Fälliges zuerst, Leeres nicht', () {
    expect(titles(), ['Früher fällig', 'Übung abgeben', 'Ohne Datum']);
    expect(tasks.state.tasks.first.list, 'Uni');
  });

  test('hakt ab und nimmt es zurück', () async {
    final task = tasks.state.tasks.first;
    expect(await tasks.complete(task), isTrue);
    expect(titles(), isNot(contains('Früher fällig')));
    expect(await tasks.complete(task, done: false), isTrue);
    expect(titles(), contains('Früher fällig'));
  });

  test('legt Aufgaben mit Umlauten und Datum an', () async {
    expect(await tasks.add('Prüfung üben', due: DateTime(2027)), isTrue);
    expect(titles().first, 'Prüfung üben');
    expect(google.tasks.last['due'], '2027-01-01T00:00:00.000Z');
  });

  test(
    'ohne Netz bleibt die Liste stehen und nichts gilt als erledigt',
    () async {
      google.offline = true;
      expect(await tasks.complete(tasks.state.tasks.first), isFalse);
      expect(titles(), hasLength(3));
      expect(tasks.state.message, contains('nicht erreichbar'));
    },
  );

  test('ändert und löscht, auch das Datum', () async {
    final task = tasks.state.tasks.first;
    final changed = GoogleTask(
      id: task.id,
      listId: task.listId,
      list: task.list,
      title: 'Neu',
      notes: 'Seite 3',
    );
    expect(await tasks.update(changed), isTrue);
    expect(google.tasks.last, containsPair('due', null));
    expect(google.tasks.last, containsPair('notes', 'Seite 3'));
    expect(await tasks.delete(changed), isTrue);
    expect(titles(), isNot(contains('Neu')));
    expect(google.tasks, hasLength(3));
  });

  test('zeigt alles sofort, noch vor der Antwort von Google', () async {
    final adding = tasks.add('Sofort');
    expect(titles(), contains('Sofort'));
    final ticking = tasks.complete(
      tasks.state.tasks.firstWhere((e) => e.id == 'c'),
    );
    expect(titles(), isNot(contains('Übung abgeben')));
    expect(await adding, isTrue);
    expect(await ticking, isTrue);
    expect(titles().where((e) => e == 'Sofort'), hasLength(1));
    expect(titles(), isNot(contains('Übung abgeben')));
  });

  test('holt sich einen neuen Schlüssel, wenn der alte abläuft', () async {
    google.rejectOnce = true;
    await tasks.reload();
    expect(tasks.state.message, isNull);
    expect(google.refreshes, 2);
  });

  test('Trennen vergisst die Anmeldung', () async {
    await tasks.signOut();
    expect(tasks.state.connected, isFalse);
    expect(tasks.secrets.read('tasks_token'), completion(isNull));
  });
}

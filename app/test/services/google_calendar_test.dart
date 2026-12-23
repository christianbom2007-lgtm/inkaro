import 'dart:convert';

import 'package:butterfly/services/drive_sync.dart';
import 'package:butterfly/services/google_auth.dart';
import 'package:butterfly/services/google_calendar.dart';
import 'package:butterfly/services/google_tasks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _Secrets implements SecretStore {
  final Map<String, String> values;
  _Secrets(this.values);
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String? value) async =>
      value == null ? values.remove(key) : values[key] = value;
}

class _Google {
  final asked = <Uri>[];
  final broken = <String>{};
  bool offline = false, switchedOff = false, rejected = false;
  String scope = '';

  Future<http.Response> answer(http.Request request) async {
    if (offline) throw http.ClientException('kein Netz');
    http.Response json(Object body, [int status = 200]) =>
        http.Response.bytes(utf8.encode(jsonEncode(body)), status);
    if (request.url.host == 'oauth2.googleapis.com') {
      return json({
        'access_token': 'kurz',
        'refresh_token': 'lang',
        'expires_in': 3600,
        'scope': scope,
      });
    }
    asked.add(request.url);
    if (rejected) return json({}, 401);
    if (switchedOff) {
      return json({
        'error': {
          'status': 'PERMISSION_DENIED',
          'reason': 'SERVICE_DISABLED',
          'message': 'Google Calendar API is disabled in project 4711.',
        },
      }, 403);
    }
    final path = request.url.pathSegments;
    if (path.last == 'calendarList') {
      return json({
        'items': [
          {'id': 'ich', 'summary': 'Privat', 'primary': true},
          {
            'id': 'uni@group.calendar.google.com',
            'summary': 'Uni',
            'selected': true,
            'backgroundColor': '#33b679',
          },
          {'id': 'aus', 'summary': 'Ausgeblendet'},
        ],
      });
    }
    if (path.last == 'lists') return json({});
    final calendar = path[path.length - 2];
    if (broken.contains(calendar)) return json({}, 500);
    if (calendar == 'ich') {
      return json({
        'items': [
          {
            'id': '1',
            'summary': 'Zahnarzt',
            'start': {'dateTime': DateTime(2027, 3, 1, 9).toIso8601String()},
            'end': {'dateTime': DateTime(2027, 3, 1, 10).toIso8601String()},
            'location': 'Hauptstraße 1',
          },
          {
            'id': '2',
            'summary': 'Abgesagt von mir',
            'start': {'dateTime': DateTime(2027, 3, 1, 9).toIso8601String()},
            'attendees': [
              {'self': true, 'responseStatus': 'declined'},
            ],
          },
          {
            'id': '3',
            'start': {'date': '2027-03-01'},
            'end': {'date': '2027-03-02'},
          },
        ],
      });
    }
    final second = request.url.queryParameters['pageToken'] == 'zwei';
    return json({
      if (!second) 'nextPageToken': 'zwei',
      'items': [
        {
          'id': second ? 'b' : 'a',
          'summary': second ? 'Nachtfahrt' : 'Vorlesung',
          'start': {
            'dateTime': DateTime(
              2027,
              3,
              second ? 2 : 1,
              second ? 23 : 8,
            ).toIso8601String(),
          },
          'end': {
            'dateTime': DateTime(
              2027,
              3,
              second ? 3 : 1,
              second ? 5 : 9,
            ).toIso8601String(),
          },
        },
      ],
    });
  }
}

void main() {
  late _Google google;
  late _Secrets secrets;
  var now = DateTime(2027, 3, 1, 8);

  GoogleCalendar calendar() {
    final result = GoogleCalendar(
      secrets: secrets,
      client: MockClient(google.answer),
      googleClient: () => const GoogleClient('x', 'y'),
      now: () => now,
    );
    addTearDown(result.close);
    return result;
  }

  setUp(() {
    now = DateTime(2027, 3, 1, 8);
    google = _Google();
    secrets = _Secrets({'calendar_token': 'lang'});
  });

  test('liest alle angezeigten Kalender in der Zeit des Geräts', () async {
    final cubit = calendar();
    await cubit.start();
    final today = cubit.state.on(now);
    expect(today.map((e) => e.title), ['Ohne Titel', 'Vorlesung', 'Zahnarzt']);
    expect(today.first.allDay, isTrue);
    expect(today.last.place, 'Hauptstraße 1');
    expect(today[1].color!.toARGB32(), 0xFF33B679);
    // Whole days end before the next one, a night belongs to both.
    final second = cubit.state.on(DateTime(2027, 3, 2));
    expect(second.map((e) => e.title), ['Nachtfahrt']);
    expect(cubit.state.on(DateTime(2027, 3, 3)).single.title, 'Nachtfahrt');
    expect(google.asked.any((e) => e.path.contains('aus')), isFalse);
    final events = google.asked[1].queryParameters;
    expect(events['singleEvents'], 'true');
    expect(DateTime.parse(events['timeMin']!).toLocal(), DateTime(2027, 3));
  });

  test('fragt erst wieder, wenn die Antwort alt ist', () async {
    final cubit = calendar();
    await cubit.start();
    final before = google.asked.length;
    await cubit.refresh(const Duration(minutes: 5));
    expect(google.asked, hasLength(before));
    now = now.add(const Duration(minutes: 6));
    await cubit.refresh(const Duration(minutes: 5));
    expect(google.asked.length, greaterThan(before));
  });

  test('ohne Netz bleiben die Termine stehen', () async {
    final cubit = calendar();
    await cubit.start();
    google.offline = true;
    await cubit.refresh();
    expect(cubit.state.on(now), hasLength(3));
    expect(cubit.state.message, contains('nicht erreichbar'));
    expect(cubit.state.expired, isFalse);
  });

  test('ein kaputter Kalender nimmt die anderen nicht mit', () async {
    google.broken.add('ich');
    final cubit = calendar();
    await cubit.start();
    expect(cubit.state.on(now).single.title, 'Vorlesung');
    expect(cubit.state.message, contains('Nicht alle'));
  });

  test('sagt, was im Google-Projekt fehlt', () async {
    google.switchedOff = true;
    final cubit = calendar();
    await cubit.start();
    expect(cubit.state.message, contains('Google Calendar API'));
    expect(
      '${cubit.state.switchOn}',
      'https://console.cloud.google.com/apis/library/'
          'calendar-json.googleapis.com?project=4711',
    );
    google
      ..switchedOff = false
      ..rejected = true;
    await cubit.refresh();
    expect(cubit.state.expired, isTrue);
  });

  test('trennen vergisst den Zugang', () async {
    final cubit = calendar();
    await cubit.start();
    await cubit.signOut();
    expect(secrets.values, isEmpty);
    expect(cubit.state.connected, isFalse);
    expect(cubit.state.on(now), isEmpty);
  });

  group('eine Anmeldung für beides', () {
    Future<(String?, GoogleTasks, GoogleCalendar, Uri)> connect(
      String scope, {
      Map<String, String> known = const {},
    }) async {
      google.scope = scope;
      secrets = _Secrets({...known});
      final cubit = calendar();
      final tasks = GoogleTasks(
        secrets: secrets,
        client: cubit.client,
        googleClient: () => const GoogleClient('x', 'y'),
      );
      addTearDown(tasks.close);
      await tasks.start();
      late Uri page;
      final missing = await connectGoogle(
        tasks: tasks,
        calendar: cubit,
        open: (url) async {
          page = url;
          final back = Uri.parse(url.queryParameters['redirect_uri']!);
          http
              .get(
                back.replace(
                  queryParameters: {
                    'code': 'c',
                    'state': ?url.queryParameters['state'],
                  },
                ),
              )
              .ignore();
          return true;
        },
      );
      return (missing, tasks, cubit, page);
    }

    const both = '${GoogleAuth.calendarScope} ${GoogleAuth.tasksScope}';

    test('mit beiden Häkchen', () async {
      final (missing, tasks, calendar, page) = await connect(both);
      expect(missing, isNull);
      expect(tasks.state.connected, isTrue);
      expect(calendar.state.connected, isTrue);
      expect(page.queryParameters['scope'], contains(both));
      expect(secrets.values, {'calendar_token': 'lang', 'tasks_token': 'lang'});
    });

    test('mit nur einem Häkchen', () async {
      final (missing, tasks, calendar, _) = await connect(
        GoogleAuth.tasksScope,
      );
      expect(missing, contains('Beim Kalender'));
      expect(tasks.state.connected, isTrue);
      expect(calendar.state.connected, isFalse);
    });

    test('verbundene Aufgaben werden nicht noch einmal gefragt', () async {
      final (missing, _, calendar, page) = await connect(
        GoogleAuth.calendarScope,
        known: {'tasks_token': 'alt'},
      );
      expect(missing, isNull);
      expect(calendar.state.connected, isTrue);
      expect(page.queryParameters['scope'], isNot(contains('tasks')));
      expect(secrets.values['tasks_token'], 'alt');
    });
  });
}

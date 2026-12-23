import 'dart:convert';
import 'dart:io';

import 'package:butterfly/models/own_event.dart';
import 'package:butterfly/models/repeat.dart';
import 'package:butterfly/services/drive_sync.dart';
import 'package:butterfly/services/google_auth.dart';
import 'package:butterfly/services/google_mirror.dart';
import 'package:butterfly/services/own_events.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Secrets implements SecretStore {
  final values = {'spiegel_token': 'lang'};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String? value) async =>
      value == null ? values.remove(key) : values[key] = value;
}

/// Behaves like Google Calendar, as far as it is documented.
class _Google {
  final calendars = <String, Map<String, Map<String, dynamic>>>{};
  final asked = <String>[];
  bool offline = false;

  Future<http.Response> answer(http.Request request) async {
    if (offline) throw http.ClientException('kein Netz');
    http.Response json(Object body, [int status = 200]) =>
        http.Response.bytes(utf8.encode(jsonEncode(body)), status);
    if (request.url.host == 'oauth2.googleapis.com') {
      return json({'access_token': 'kurz', 'expires_in': 3600});
    }
    final path = request.url.pathSegments.skip(3).toList();
    asked.add('${request.method} ${path.join('/')}');
    final body = request.body.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(request.body) as Map<String, dynamic>;
    if (path.isEmpty) {
      final id = 'k${calendars.length + 1}@group.calendar.google.com';
      calendars[id] = {};
      return json({'id': id});
    }
    final events = calendars[path.first];
    if (events == null) return json({}, 404);
    if (request.method == 'POST') {
      events[body['id'] as String] = body;
      return json(body);
    }
    final id = path.last;
    if (!events.containsKey(id)) return json({}, 404);
    if (request.method == 'DELETE') {
      events.remove(id);
      return http.Response('', 204);
    }
    events[id] = body;
    return json(body);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory folder;
  late OwnEvents own;
  late _Google google;
  late _Secrets secrets;
  late GoogleMirror mirror;
  final event = OwnEvent(
    id: 'abcde1',
    title: 'Klausur',
    start: DateTime.utc(2027, 3, 1, 9),
  );

  setUp(() async {
    folder = await Directory.systemTemp.createTemp('spiegel');
    SharedPreferences.setMockInitialValues({'geraet_kennung': 'aaaaaaaa'});
    own = OwnEvents(folder: () async => folder);
    google = _Google();
    secrets = _Secrets();
    mirror = GoogleMirror(
      own: own,
      secrets: secrets,
      client: MockClient(google.answer),
      googleClient: () => const GoogleClient('id', 'geheim'),
      pause: Duration.zero,
    );
  });
  tearDown(() async {
    await mirror.close();
    await folder.delete(recursive: true);
  });

  test('legt einen Kalender an und schickt nur, was neu ist', () async {
    await own.put([event]);
    await mirror.start();
    await mirror.sync();
    expect(google.calendars, hasLength(1));
    final events = google.calendars.values.single;
    expect(events.keys, ['abcde1']);
    google.asked.clear();
    await mirror.sync();
    expect(google.asked, isEmpty);

    await own.put([event.copyWith(title: 'Klausur 2')]);
    await mirror.sync();
    expect(events['abcde1']!['summary'], 'Klausur 2');
    await own.remove('abcde1');
    await mirror.sync();
    expect(events, isEmpty);
    // All devices find the same calendar.
    expect(own.state.notes[GoogleMirror.calendarKey]?.path, startsWith('k1@'));
    expect(mirror.state.message, isNull);
  });

  test('ohne Netz geht nichts verloren', () async {
    google.offline = true;
    await own.put([event]);
    await mirror.start();
    await mirror.sync();
    expect(mirror.state.message, contains('nicht erreichbar'));
    google.offline = false;
    await mirror.sync();
    expect(google.calendars.values.single, hasLength(1));
  });

  test('ein bei Google gelöschter Kalender kommt nicht von allein', () async {
    await own.put([event]);
    await mirror.start();
    await mirror.sync();
    google.calendars.clear();
    await own.put([event.copyWith(title: 'Neu')]);
    await mirror.sync();
    expect(mirror.state.on, isFalse);
    expect(mirror.state.message, contains('gelöscht'));
    expect(google.calendars, isEmpty);
    expect(secrets.values, isEmpty);
  });

  test('Wiederholungen in der Sprache von Google', () {
    final body = GoogleMirror.eventBody(
      event.copyWith(
        repeat: () => Repeat.parse('FREQ=WEEKLY;BYDAY=MO;UNTIL=20270701'),
        skipped: {'20270308'},
      ),
      'Europe/Berlin',
    );
    expect(body['start'], {
      'dateTime': '2027-03-01T09:00:00',
      'timeZone': 'Europe/Berlin',
    });
    final [rule, without] = body['recurrence'] as List;
    expect(
      rule,
      matches(r'^RRULE:FREQ=WEEKLY;BYDAY=MO;UNTIL=2027070[12]T\d{6}Z$'),
    );
    expect(without, 'EXDATE;TZID=Europe/Berlin:20270308T090000');
    final day = GoogleMirror.eventBody(
      event.copyWith(allDay: true, minutes: 1440),
      'Europe/Berlin',
    );
    expect(day['end'], {'date': '2027-03-02'});
    expect(GoogleMirror.idFor('Mit Leerzeichen'), matches(r'^[0-9a-f]{40}$'));
  });
}

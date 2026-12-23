import 'dart:convert';
import 'dart:io';

import 'package:butterfly/models/own_event.dart';
import 'package:butterfly/models/repeat.dart';
import 'package:butterfly/services/all_events.dart';
import 'package:butterfly/services/calendar_sheet.dart';
import 'package:butterfly/services/drive_sync.dart';
import 'package:butterfly/services/other_calendars.dart';
import 'package:butterfly/services/own_events.dart';
import 'package:butterfly/widgets/time_grid.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Secrets implements SecretStore {
  final values = <String, String>{};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String? value) async =>
      value == null ? values.remove(key) : values[key] = value;
}

OwnEvent _event(String id, String title, [DateTime? start]) =>
    OwnEvent(id: id, title: title, start: start ?? DateTime.utc(2027, 3, 1, 9));

const _file =
    'BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nUID:1\r\nSUMMARY:Ferien\r\n'
    'DTSTART;VALUE=DATE:20270301\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory folder;
  var time = DateTime(2027);

  setUp(() async {
    folder = await Directory.systemTemp.createTemp('termine');
    time = DateTime(2027);
  });
  tearDown(() => folder.delete(recursive: true));

  /// Every device has settings of its own, but the same folder.
  Future<OwnEvents> device(String id) async {
    SharedPreferences.setMockInitialValues({'geraet_kennung': id});
    final events = OwnEvents(folder: () async => folder, now: () => time);
    await events.load();
    return events;
  }

  test('zwei Geräte ändern dasselbe, das Neuere gilt', () async {
    final tablet = await device('aaaaaaaa');
    await tablet.put([_event('1', 'Vom Tablet'), _event('2', 'Bleibt')]);
    final computer = await device('bbbbbbbb');
    expect(computer.state.events, hasLength(2));
    // The clock of this device is behind, but it changed later.
    time = DateTime(2026);
    await computer.put([_event('1', 'Vom Rechner')]);
    await computer.remove('2');
    expect(folder.listSync(), hasLength(2));
    final third = await device('cccccccc');
    expect(third.state.events.map((e) => e.title), ['Vom Rechner']);
    // Taking it back brings it to life again everywhere.
    await third.put([_event('2', 'Bleibt')]);
    expect((await device('aaaaaaaa')).state.events, hasLength(2));
  });

  test('viele Änderungen auf einmal gehen nicht verloren', () async {
    final events = await device('aaaaaaaa');
    await Future.wait([
      for (var i = 0; i < 20; i++) events.put([_event('$i', 'T$i')]),
    ]);
    expect(events.state.events, hasLength(20));
    expect((await device('aaaaaaaa')).state.events, hasLength(20));
  });

  test(
    'eine kaputte Datei bleibt liegen und stört die anderen nicht',
    () async {
      final tablet = await device('aaaaaaaa');
      await tablet.put([_event('1', 'Gut')]);
      final broken = File('${folder.path}/Inkaro Termine bbbbbbbb.json');
      await broken.writeAsString('{"events": [');
      final computer = await device('bbbbbbbb');
      expect(computer.state.events.single.title, 'Gut');
      await computer.put([_event('2', 'Neu')]);
      expect(File('${broken.path}.defekt').readAsStringSync(), '{"events": [');
      expect(OwnEvents.isOurFile('${broken.path}.defekt'), isTrue);
      expect(OwnEvents.isOurFile('Inkaro Termine.bfly'), isFalse);
    },
  );

  test('ein Notizbuch folgt seinem Termin beim Umbenennen', () async {
    final events = await device('aaaaaaaa');
    await events.link('own:1', 'Uni/Analysis.bfly');
    await events.noteMoved('Uni', 'Studium');
    expect(events.state.notes['own:1']?.path, 'Studium/Analysis.bfly');
    await events.link('own:1', null);
    expect((await device('aaaaaaaa')).state.notes['own:1']?.path, isNull);
  });

  test('Fristen zählen herunter, vergangene fallen weg', () async {
    final events = await device('aaaaaaaa');
    OwnEvent deadline(String id, DateTime start) =>
        _event(id, id, start).copyWith(kind: EventKind.deadline);
    await events.put([
      deadline('Klausur', DateTime.utc(2027, 3, 13, 10)),
      deadline('Abgabe', DateTime.utc(2027, 3, 2, 23)),
      deadline('Vorbei', DateTime.utc(2027, 2, 1)),
      _event('Termin', 'Termin'),
    ]);
    final now = DateTime(2027, 3, 1, 12);
    final found = deadlines(events.state, now);
    expect(found.map((e) => (e.title, countdown(e.start, now))), [
      ('Abgabe', 'morgen'),
      ('Klausur', 'noch 12 Tage'),
    ]);
  });

  test('gleichzeitige Termine stehen nebeneinander', () {
    DateTime at(int hour, [int minute = 0]) =>
        DateTime.utc(2027, 3, 1, hour, minute);
    final placed = placeEvents([
      for (final (title, start, minutes) in [
        ('a', at(9), 120),
        ('b', at(10), 30),
        ('c', at(10, 45), 60),
        ('d', at(13), 60),
      ])
        ownOn(_event(title, title, start).copyWith(minutes: minutes), start),
    ]);
    expect(placed.map((e) => (e.event.title, e.column, e.columns)), [
      ('a', 0, 2),
      ('b', 1, 2),
      ('c', 1, 2),
      ('d', 0, 1),
    ]);
  });

  test('Wochen zählen wie in Europa, Namen passen für Dateien', () {
    expect(weekNumber(DateTime(2027)), 53);
    expect(weekNumber(DateTime(2027, 1, 4)), 1);
    expect(weekNumber(DateTime(2026, 12, 31)), 53);
    expect(weekNumber(DateTime(2024, 12, 30)), 1);
    expect(noteNameFor(' Übung: A/B? '), 'Übung A B');
    expect(noteNameFor('...'), 'Termin');
  });

  group('andere Kalender', () {
    test('nur sichere Adressen', () {
      expect(
        '${OtherCalendars.checkLink('webcal://uni.example/plan.ics')}',
        'https://uni.example/plan.ics',
      );
      expect(
        '${OtherCalendars.checkLink('http://uni.example/plan.ics?a=b')}',
        'https://uni.example/plan.ics?a=b',
      );
      for (final text in [
        'file:///etc/passwd',
        'javascript:alert(1)',
        'https://name:pass@uni.example/',
        'plan.ics',
        '',
      ]) {
        expect(OtherCalendars.checkLink(text), isNull, reason: text);
      }
    });

    test('ein Link wird geholt, geheim gehalten und wieder geladen', () async {
      SharedPreferences.setMockInitialValues({});
      final secrets = _Secrets();
      var works = true;
      final client = MockClient((request) async {
        if (!works) throw http.ClientException('kein Netz');
        return request.url.path == '/alt'
            ? http.Response('', 302, headers: {'location': '/plan.ics'})
            : http.Response.bytes(utf8.encode(_file), 200);
      });
      OtherCalendars open() => OtherCalendars(
        secrets: secrets,
        client: client,
        folder: () async => folder,
      );
      final calendars = open();
      expect(
        await calendars.addLink('https://uni.example/alt?geheim=1'),
        isNull,
      );
      expect(calendars.state.single.content!.events.single.title, 'Ferien');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('andere_kalender'), isNot(contains('geheim')));
      expect(secrets.values.values.single, contains('geheim=1'));

      // Without a network the last answer stays.
      works = false;
      final later = open();
      await later.start();
      await later.refresh();
      expect(later.state.single.message, contains('nicht erreichbar'));
      expect(later.state.single.content!.events, hasLength(1));
      expect(
        gatherEvents(
          DateTime(2027, 3),
          DateTime(2027, 4),
          own: const OwnEventsState(),
          others: later.state,
        ).single.title,
        'Ferien',
      );

      await later.remove(later.state.single.id);
      expect(secrets.values, isEmpty);
      expect(folder.listSync(), isEmpty);
    });

    test('eine unsichere Weiterleitung und zu viel werden abgelehnt', () async {
      SharedPreferences.setMockInitialValues({});
      Future<String?> add(http.Response answer) => OtherCalendars(
        secrets: _Secrets(),
        client: MockClient((_) async => answer),
        folder: () async => folder,
      ).addLink('https://uni.example/plan.ics');
      expect(
        await add(
          http.Response('', 302, headers: {'location': 'http://uni.example/'}),
        ),
        contains('sicher'),
      );
      expect(
        await add(http.Response('', 302, headers: {'location': '/plan.ics'})),
        contains('Kreis'),
      );
      expect(await add(http.Response('', 404)), contains('404'));
      expect(
        await add(http.Response('<html>', 200)),
        contains('keine Kalenderdatei'),
      );
      expect(
        await add(http.Response.bytes(List.filled(5300000, 65), 200)),
        contains('zu groß'),
      );
    });
  });

  test('eine Regel lässt sich an einem Tag beenden', () {
    final weekly = _event(
      '1',
      'Analysis',
    ).copyWith(repeat: () => const Repeat(RepeatEvery.week, days: [(0, 1)]));
    final cut = weekly.copyWith(
      repeat: () =>
          weekly.repeat!.copyWith(until: DateTime(2027, 3, 14, 23, 59, 59)),
    );
    expect(cut.starts(DateTime(2027), DateTime(2028)), hasLength(2));
  });
}

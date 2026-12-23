import 'dart:convert';

import 'package:butterfly/models/own_event.dart';
import 'package:butterfly/models/repeat.dart';
import 'package:butterfly/services/ics.dart';
import 'package:flutter_test/flutter_test.dart';

const _berlin = '''
BEGIN:VTIMEZONE
TZID:Europe/Berlin
BEGIN:DAYLIGHT
TZOFFSETFROM:+0100
TZOFFSETTO:+0200
DTSTART:19700329T020000
RRULE:FREQ=YEARLY;BYMONTH=3;BYDAY=-1SU
END:DAYLIGHT
BEGIN:STANDARD
TZOFFSETFROM:+0200
TZOFFSETTO:+0100
DTSTART:19701025T030000
RRULE:FREQ=YEARLY;BYMONTH=10;BYDAY=-1SU
END:STANDARD
END:VTIMEZONE''';

IcsCalendar _read(String events) => IcsCalendar.parse(
  utf8.encode(
    'BEGIN:VCALENDAR\r\nX-WR-CALNAME:Stundenplan\r\n$_berlin\r\n$events\r\n'
    'END:VCALENDAR\r\n',
  ),
);

void main() {
  test('Vorlesungen bleiben über die Zeitumstellung zur selben Uhrzeit', () {
    final calendar = _read('''
BEGIN:VEVENT
UID:1
SUMMARY:Analysis\\, Teil 1
LOCATION:Raum
  12
DTSTART;TZID=Europe/Berlin:20270322T100000
DTEND;TZID=Europe/Berlin:20270322T113000
RRULE:FREQ=WEEKLY;COUNT=4
EXDATE;TZID=Europe/Berlin:20270405T100000
BEGIN:VALARM
SUMMARY:Erinnerung
END:VALARM
END:VEVENT''');
    expect(calendar.name, 'Stundenplan');
    final found = calendar.between(DateTime(2027, 3), DateTime(2027, 5));
    expect(found.map((e) => e.start.toUtc()), [
      DateTime.utc(2027, 3, 22, 9),
      DateTime.utc(2027, 3, 29, 8),
      DateTime.utc(2027, 4, 12, 8),
    ]);
    expect(found.first.event.title, 'Analysis, Teil 1');
    expect(found.first.event.place, 'Raum 12');
    expect(found.first.end.difference(found.first.start).inMinutes, 90);
  });

  test('ein verlegter und ein abgesagter Tag ersetzen den alten', () {
    final calendar = _read('''
BEGIN:VEVENT
UID:1
SUMMARY:Übung
DTSTART:20270301T080000Z
DTEND:20270301T090000Z
RRULE:FREQ=WEEKLY;COUNT=3
END:VEVENT
BEGIN:VEVENT
UID:1
RECURRENCE-ID:20270308T080000Z
SUMMARY:Übung verlegt
DTSTART:20270309T080000Z
DTEND:20270309T090000Z
END:VEVENT
BEGIN:VEVENT
UID:1
RECURRENCE-ID:20270315T080000Z
STATUS:CANCELLED
DTSTART:20270315T080000Z
END:VEVENT''');
    expect(
      calendar
          .between(DateTime(2027, 3), DateTime(2027, 4))
          .map((e) => (e.event.title, e.start.toUtc().day)),
      [('Übung', 1), ('Übung verlegt', 9)],
    );
  });

  test('ganze Tage, Dauer statt Ende und unklare Regeln', () {
    final calendar = _read('''
BEGIN:VEVENT
UID:1
SUMMARY:Ferien
DTSTART;VALUE=DATE:20270329
DTEND;VALUE=DATE:20270410
END:VEVENT
BEGIN:VEVENT
UID:2
SUMMARY:Sprechstunde
DTSTART:20270330T140000
DURATION:PT1H30M
RRULE:FREQ=HOURLY
END:VEVENT''');
    final found = calendar.between(
      DateTime(2027, 3, 30),
      DateTime(2027, 3, 31),
    );
    expect(found.map((e) => (e.start, e.end)), [
      (DateTime(2027, 3, 29), DateTime(2027, 4, 10)),
      (DateTime(2027, 3, 30, 14), DateTime(2027, 3, 30, 15, 30)),
    ]);
    expect(calendar.unclear, 1);
  });

  test('fremde Dateien richten nichts an', () {
    for (final text in ['', '<html></html>', 'BEGIN:VCARD\nEND:VCARD']) {
      expect(() => IcsCalendar.parse(utf8.encode(text)), throwsFormatException);
    }
    expect(
      () => IcsCalendar.parse(List.filled(IcsCalendar.maxBytes + 1, 65)),
      throwsFormatException,
    );
    final broken = _read('''
END:VEVENT
BEGIN:VEVENT
DTSTART:20279999T999999
END:VEVENT
BEGIN:VEVENT
SUMMARY:Text\u202Everdreht${'x' * 2000}
DTSTART:20270301T100000
DTEND:20270201T100000
END:VEVENT
ohne Doppelpunkt''');
    final event = broken.events.single;
    expect(event.title.length, OwnEvent.maxLength);
    expect(event.title.contains('\u202E'), isFalse);
    expect(event.length, Duration.zero);
  });

  test('eigene Termine lassen sich ausgeben und wieder lesen', () {
    final events = [
      OwnEvent(
        id: 'a',
        title: 'Größe; Übung, ${'lang ' * 30}'.trim(),
        place: r'Haus A\B',
        start: DateTime.utc(2027, 3, 1, 9),
        minutes: 45,
        repeat: Repeat.parse('FREQ=WEEKLY;COUNT=3'),
        skipped: const {'20270308'},
      ),
      OwnEvent(
        id: 'b',
        title: 'Klausur',
        start: DateTime.utc(2027, 3, 20),
        minutes: 24 * 60,
        allDay: true,
      ),
      OwnEvent.gone('c', 1),
    ];
    final text = writeIcs(events, DateTime(2027));
    expect(
      text.split('\r\n').every((e) => utf8.encode(e).length <= 75),
      isTrue,
    );
    final read = IcsCalendar.parse(utf8.encode(text));
    final found = read.between(DateTime(2027, 3), DateTime(2027, 4));
    expect(found.map((e) => e.start), [
      DateTime(2027, 3, 1, 9),
      DateTime(2027, 3, 15, 9),
      DateTime(2027, 3, 20),
    ]);
    expect(found.first.event.title, events.first.title);
    expect(found.first.event.place, events.first.place);
    expect(found.last.end, DateTime(2027, 3, 21));
  });
}

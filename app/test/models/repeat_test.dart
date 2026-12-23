import 'package:butterfly/models/own_event.dart';
import 'package:butterfly/models/repeat.dart';
import 'package:flutter_test/flutter_test.dart';

List<String> _days(
  String rule,
  DateTime start, {
  DateTime? from,
  DateTime? to,
}) => [
  for (final e in Repeat.parse(rule)!.between(
    start,
    from ?? start,
    to ?? DateTime.utc(start.year + 1, start.month, start.day),
  ))
    dayKey(e),
];

void main() {
  test('jede Woche an zwei Tagen, auch alle zwei Wochen', () {
    final start = DateTime.utc(2027, 3, 1, 9, 45);
    expect(_days('FREQ=WEEKLY;BYDAY=MO,TH;COUNT=4', start), [
      '20270301',
      '20270304',
      '20270308',
      '20270311',
    ]);
    expect(_days('FREQ=WEEKLY;INTERVAL=2;COUNT=3', start), [
      '20270301',
      '20270315',
      '20270329',
    ]);
    // Weeks begin on Monday, so the Sunday belongs to the first one.
    expect(_days('FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,SU;COUNT=3', start), [
      '20270301',
      '20270307',
      '20270315',
    ]);
  });

  test('das Ende zählt mit, als Tag und als Uhrzeit', () {
    final start = DateTime.utc(2027, 3, 1, 9);
    expect(_days('FREQ=DAILY;UNTIL=20270303', start), hasLength(3));
    expect(_days('FREQ=DAILY;UNTIL=20270303T080000', start), hasLength(2));
    expect(_days('FREQ=DAILY;UNTIL=20270303T090000', start), hasLength(3));
  });

  test('Monate ohne den 31. fallen aus, Schaltjahre ebenso', () {
    expect(_days('FREQ=MONTHLY;COUNT=4', DateTime.utc(2027, 1, 31)), [
      '20270131',
      '20270331',
      '20270531',
      '20270731',
    ]);
    expect(
      _days(
        'FREQ=YEARLY;COUNT=3',
        DateTime.utc(2096, 2, 29),
        to: DateTime.utc(2130),
      ),
      ['20960229', '21040229', '21080229'],
    );
  });

  test('der letzte Freitag und der zweite Dienstag', () {
    final start = DateTime.utc(2027, 1, 1);
    expect(_days('FREQ=MONTHLY;BYDAY=-1FR;COUNT=2', start), [
      '20270129',
      '20270226',
    ]);
    expect(_days('FREQ=MONTHLY;BYDAY=2TU;COUNT=2', start), [
      '20270112',
      '20270209',
    ]);
    expect(
      _days('FREQ=MONTHLY;BYDAY=MO,TU,WE,TH,FR;BYSETPOS=-1;COUNT=2', start),
      ['20270129', '20270226'],
    );
    expect(_days('FREQ=YEARLY;BYMONTH=3;BYDAY=-1SU;COUNT=1', start), [
      '20270328',
    ]);
  });

  test('ein später Ausschnitt gleicht dem Weg vom Anfang', () {
    final start = DateTime.utc(1999, 12, 31, 8);
    final from = DateTime.utc(2027, 2), to = DateTime.utc(2027, 9);
    for (final rule in [
      'FREQ=DAILY;INTERVAL=3',
      'FREQ=WEEKLY;INTERVAL=2;BYDAY=TU,SA',
      'FREQ=MONTHLY',
      'FREQ=MONTHLY;INTERVAL=5;BYMONTHDAY=-1',
      'FREQ=YEARLY;BYMONTH=6',
    ]) {
      final all = Repeat.parse(rule)!
          .between(start, start, to)
          .where((e) => !e.isBefore(from));
      expect(
        Repeat.parse(rule)!.between(start, from, to),
        orderedEquals(all),
        reason: rule,
      );
    }
  });

  test('Unverständliches wird nicht geraten', () {
    for (final rule in [
      '',
      'FREQ=HOURLY',
      'FREQ=WEEKLY;INTERVAL=0',
      'FREQ=WEEKLY;BYDAY=XX',
      'FREQ=YEARLY;BYWEEKNO=20',
      'FREQ=DAILY;COUNT=viel',
      'FREQ=DAILY;UNTIL=morgen',
      'quatsch',
    ]) {
      expect(Repeat.parse(rule), isNull, reason: rule);
    }
    // A rule that never fits must come to an end.
    expect(
      _days('FREQ=YEARLY;BYMONTH=2;BYMONTHDAY=30', DateTime.utc(2027)),
      isEmpty,
    );
  });

  test('Regeln und Termine überstehen Speichern und Laden', () {
    const rule = 'FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,TH;UNTIL=20270701T235959';
    expect(Repeat.parse(rule)!.toRule(), rule);
    final event = OwnEvent(
      id: 'a',
      title: 'Analysis',
      start: DateTime.utc(2027, 3, 1, 9, 45),
      minutes: 90,
      kind: EventKind.lesson,
      color: 0x33B679,
      repeat: Repeat.parse(rule),
      skipped: const {'20270315'},
      changed: 5,
    );
    final loaded = OwnEvent.read(event.toJson())!;
    expect(loaded.toJson(), event.toJson());
    expect(
      loaded
          .starts(DateTime(2027, 3), DateTime(2027, 4))
          .map((e) => '${e.day}'),
      ['1', '4', '18', '29'],
    );
    expect(OwnEvent.read({'id': 'a', 'start': 'x'}), isNull);
    expect(OwnEvent.read([]), isNull);
    expect(
      OwnEvent.read({'id': 'a', 'deleted': true, 'changed': 7})!.deleted,
      isTrue,
    );
  });
}

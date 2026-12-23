import 'package:butterfly/models/time_groups.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('jeder Tag steht unter der richtigen Überschrift', () {
    // A Wednesday.
    final now = DateTime(2026, 12, 23, 9);
    for (final (day, title) in [
      (DateTime(2026, 12, 24), 'Heute'),
      (DateTime(2026, 12, 23, 0, 1), 'Heute'),
      (DateTime(2026, 12, 22, 23, 59), 'Gestern'),
      (DateTime(2026, 12, 21), 'Diese Woche'),
      (DateTime(2026, 12, 20), 'Letzte Woche'),
      (DateTime(2026, 12, 14), 'Letzte Woche'),
      (DateTime(2026, 12, 13), 'Dezember'),
      (DateTime(2026, 3, 1), 'März'),
      (DateTime(2025, 12, 23), 'Dezember 2025'),
      (null, 'Ohne Datum'),
    ]) {
      expect(timeGroup(day, now), title, reason: '$day');
    }
    // On a Monday yesterday belongs to the week before, but is still said.
    expect(
      timeGroup(DateTime(2026, 12, 20), DateTime(2026, 12, 21)),
      'Gestern',
    );
  });

  test('gleiche Überschriften stehen nur einmal da', () {
    final now = DateTime(2026, 12, 23);
    final groups = inTime(
      [now, now, DateTime(2026, 11, 2), DateTime(2026, 11)],
      (e) => e,
      now,
    );
    expect(
      [for (final (title, items) in groups) (title, items.length)],
      [('Heute', 2), ('November', 2)],
    );
  });
}

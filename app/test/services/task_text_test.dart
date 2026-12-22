import 'package:butterfly/services/task_text.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // A Tuesday.
  final now = DateTime(2026, 12, 22, 18, 30);
  void reads(String text, String title, DateTime due) {
    final found = parseTaskText(text, now);
    expect(found?.title, title, reason: text);
    expect(found?.due, due, reason: text);
  }

  test('versteht, wann etwas fällig ist', () {
    reads('Milch kaufen heute', 'Milch kaufen', DateTime(2026, 12, 22));
    reads('Morgen Milch kaufen', 'Milch kaufen', DateTime(2026, 12, 23));
    reads('Bericht bis übermorgen', 'Bericht', DateTime(2026, 12, 24));
    reads(
      'Übungsblatt abgeben bis Freitag',
      'Übungsblatt abgeben',
      DateTime(2026, 12, 25),
    );
    reads('am nächsten Dienstag anrufen', 'anrufen', DateTime(2026, 12, 29));
    reads('Buch in 2 Wochen zurück', 'Buch zurück', DateTime(2027, 1, 5));
    reads('Lernen nächste Woche', 'Lernen', DateTime(2026, 12, 28));
    reads('Klausur am 14.1.', 'Klausur', DateTime(2027, 1, 14));
    reads(
      'Klausur 14.01.2028 schreiben',
      'Klausur schreiben',
      DateTime(2028, 1, 14),
    );
  });

  test('lässt alles andere in Ruhe', () {
    for (final text in [
      'Guten Morgen Karte',
      'Kapitel 1.2 lesen',
      'Version 1.2.3 laden',
      'Freitagsrunde planen',
      'Morgenmantel waschen',
      'heute',
      'Party am 31.2.',
      '',
    ]) {
      expect(parseTaskText(text, now), isNull, reason: text);
    }
  });

  test('ordnet nach Tagen und zählt richtig über die Zeitumstellung', () {
    final today = DateTime(2027, 3, 27);
    expect(TaskGroup.of(DateTime(2027, 3, 26), today), TaskGroup.overdue);
    expect(TaskGroup.of(DateTime.utc(2027, 3, 27), today), TaskGroup.today);
    expect(TaskGroup.of(DateTime(2027, 3, 28), today), TaskGroup.tomorrow);
    expect(TaskGroup.of(DateTime(2027, 4, 2), today), TaskGroup.week);
    expect(TaskGroup.of(DateTime(2027, 4, 3), today), TaskGroup.later);
    expect(TaskGroup.of(null, today), TaskGroup.none);
    expect(shortDay(DateTime(2027, 3, 28), today), 'morgen');
    expect(nextWeek(DateTime(2026, 12, 28)), DateTime(2027, 1, 4));
  });
}

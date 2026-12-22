const _months = [
  'Januar', 'Februar', 'März', 'April', 'Mai', 'Juni', 'Juli', //
  'August', 'September', 'Oktober', 'November', 'Dezember',
];
const _days = [
  'Montag', 'Dienstag', 'Mittwoch', 'Donnerstag', //
  'Freitag', 'Samstag', 'Sonntag',
];

DateTime dayOf(DateTime time) => DateTime(time.year, time.month, time.day);

/// Whole days, also when the clocks change in between.
int daysUntil(DateTime day, DateTime today) => DateTime.utc(
  day.year,
  day.month,
  day.day,
).difference(DateTime.utc(today.year, today.month, today.day)).inDays;

String longDay(DateTime day) =>
    '${_days[day.weekday - 1]}, ${day.day}. ${_months[day.month - 1]}';

/// How the date of a task is said: "heute", "Freitag", "24. Januar".
String shortDay(DateTime day, DateTime today) =>
    switch (daysUntil(day, today)) {
      -1 => 'gestern',
      0 => 'heute',
      1 => 'morgen',
      > 1 && < 7 => _days[day.weekday - 1],
      _ =>
        '${day.day}. ${_months[day.month - 1]}'
            '${day.year == today.year ? '' : ' ${day.year}'}',
    };

enum TaskGroup {
  overdue('Überfällig'),
  today('Heute'),
  tomorrow('Morgen'),
  week('In den nächsten Tagen'),
  later('Später'),
  none('Ohne Datum');

  final String label;
  const TaskGroup(this.label);

  static TaskGroup of(DateTime? due, DateTime today) => due == null
      ? none
      : switch (daysUntil(due, today)) {
          < 0 => overdue,
          0 => TaskGroup.today,
          1 => tomorrow,
          < 7 => week,
          _ => later,
        };
}

/// The next Monday, never today.
DateTime nextWeek(DateTime today) =>
    DateTime(today.year, today.month, today.day + 8 - today.weekday);

final _date = RegExp(
  r'(?<![\wäöüß.])(?:(?:bis|am|zum|für)\s+)?(?:'
  r'(?<word>heute|übermorgen|morgen|nächste\s+woche)'
  r'|(?:(?:nächsten|kommenden|diesen)\s+)?'
  r'(?<weekday>montag|dienstag|mittwoch|donnerstag|freitag|samstag|sonntag)'
  r'|in\s+(?<count>\d{1,2}|einem|einer|zwei|drei)\s+(?<unit>tagen?|wochen?)'
  r'|(?<day>\d{1,2})\.\s?(?<month>\d{1,2})\.(?<year>20\d\d)?'
  r')(?![\wäöüß]|\.\d)',
  caseSensitive: false,
);

/// Finds a date that was typed along with a task: "Übung abgeben bis Freitag".
({String title, DateTime due})? parseTaskText(String text, DateTime now) {
  final today = dayOf(now);
  DateTime plus(int days) =>
      DateTime(today.year, today.month, today.day + days);
  for (final match in _date.allMatches(text)) {
    String? part(String name) => match.namedGroup(name)?.toLowerCase();
    DateTime? due;
    if (part('word') case final word?) {
      final said = match.namedGroup('word')!;
      // "Guten Morgen" and "am Morgen" mean the time of day.
      if (word == 'morgen' &&
          said != 'morgen' &&
          text.substring(0, match.start).trim().isNotEmpty) {
        continue;
      }
      due = switch (word) {
        'heute' => today,
        'morgen' => plus(1),
        'übermorgen' => plus(2),
        _ => nextWeek(today),
      };
    } else if (part('weekday') case final name?) {
      final wanted = _days.indexWhere((e) => e.toLowerCase() == name) + 1;
      final ahead = (wanted - today.weekday) % 7;
      due = plus(ahead == 0 ? 7 : ahead);
    } else if (part('count') case final count?) {
      final number =
          int.tryParse(count) ??
          const {'einem': 1, 'einer': 1, 'zwei': 2, 'drei': 3}[count]!;
      due = plus(part('unit')!.startsWith('w') ? number * 7 : number);
    } else {
      final day = int.parse(part('day')!), month = int.parse(part('month')!);
      final year = int.tryParse(part('year') ?? '');
      due = DateTime(year ?? today.year, month, day);
      // The 31st of February does not exist.
      if (due.day != day || due.month != month) continue;
      if (year == null && due.isBefore(today)) {
        due = DateTime(today.year + 1, month, day);
      }
    }
    final title = (text.substring(0, match.start) + text.substring(match.end))
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    // Only a date is no task yet.
    if (title.isEmpty) continue;
    return (title: title, due: due);
  }
  return null;
}

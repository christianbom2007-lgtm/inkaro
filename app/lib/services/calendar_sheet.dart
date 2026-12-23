import 'dart:math';

import 'package:butterfly/models/paper.dart';
import 'package:butterfly/services/day_page.dart';
import 'package:butterfly/services/google_calendar.dart';
import 'package:butterfly/services/task_text.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:intl/intl.dart';
import 'package:lw_file_system/lw_file_system.dart';

const plannerNote = 'Planer';

DateTime weekOf(DateTime day) =>
    DateTime(day.year, day.month, day.day - day.weekday + 1);

/// The number of the week as it is counted in Europe.
int weekNumber(DateTime day) {
  // The Thursday decides which year a week belongs to.
  final thursday = DateTime.utc(day.year, day.month, day.day - day.weekday + 4);
  return thursday.difference(DateTime.utc(thursday.year)).inDays ~/ 7 + 1;
}

String monthName(DateTime month) =>
    '${longDay(month).split(' ').last} ${month.year}';

String _line(CalendarEvent event) => event.allDay
    ? event.title
    : '${DateFormat('HH:mm').format(event.start)} ${event.title}';

/// As much of [text] as fits on one line of this width in millimetres.
String _fit(String text, double width, double size) {
  final signs = max(4, (width * unitsPerMm / (size * .56)).floor());
  final line = text.replaceAll('\n', ' ');
  return line.length <= signs
      ? line
      : '${line.substring(0, signs - 1).trimRight()}…';
}

/// A week to write on. What is known already stands in its column.
DocumentPage buildWeekSheet(
  DateTime monday,
  List<CalendarEvent> events,
  Paper paper,
) {
  final column = (paper.widthMm - 20) / 7;
  final (:ink, :soft, :accent) = inksFor(paper);
  final sunday = DateTime(monday.year, monday.month, monday.day + 6);
  return _sheet(paper, 'KW ${weekNumber(monday)}', [
    writeOnPage(
      'Woche ${weekNumber(monday)}',
      10,
      5,
      20,
      accent,
      width: column * 2,
    ),
    writeOnPage(
      '${monday.day}. ${longDay(monday).split(' ').last} bis '
      '${sunday.day}. ${monthName(sunday)}',
      10 + column * 1.5,
      6.5,
      14,
      soft,
      width: column * 4,
    ),
    for (var i = 0; i < 7; i++) ...[
      writeOnPage(
        '${DateTime(monday.year, monday.month, monday.day + i).day}.',
        12 + i * column,
        17,
        13,
        soft,
        width: 12,
      ),
      // Half of the column stays free for writing.
      for (final (row, event)
          in events
              .where(
                (e) =>
                    e.isOn(DateTime(monday.year, monday.month, monday.day + i)),
              )
              .take(((paper.heightMm - 40) / 16).floor())
              .indexed)
        writeOnPage(
          _fit(_line(event), column - 4, 12),
          12 + i * column,
          27.6 + row * 8,
          12,
          ink,
          width: column - 3,
        ),
    ],
  ]);
}

/// A month to write on.
DocumentPage buildMonthSheet(
  DateTime month,
  List<CalendarEvent> events,
  Paper paper,
) {
  final column = (paper.widthMm - 20) / 7, row = (paper.heightMm - 35) / 6;
  final (:ink, :soft, :accent) = inksFor(paper);
  final first = DateTime(month.year, month.month);
  final length = DateTime(month.year, month.month + 1, 0).day;
  return _sheet(paper, monthName(month), [
    writeOnPage(monthName(month), 10, 5, 20, accent, width: column * 3),
    for (var i = 0; i < length; i++)
      ...() {
        final cell = first.weekday - 1 + i;
        final x = 10 + cell % 7 * column, y = 25 + cell ~/ 7 * row;
        final day = DateTime(month.year, month.month, i + 1);
        return [
          writeOnPage('${i + 1}', x + 2, y + 1.5, 14, soft, width: 12),
          for (final (line, event)
              in events
                  .where((e) => e.isOn(day))
                  .take(max(1, ((row / 2 - 8) / 4.6).floor()))
                  .indexed)
            writeOnPage(
              _fit(_line(event), column - 4, 10),
              x + 2,
              y + 8 + line * 4.6,
              10,
              ink,
              width: column - 3,
            ),
        ];
      }(),
  ]);
}

DocumentPage _sheet(Paper paper, String name, List<PadElement> content) =>
    DocumentPage(
      backgrounds: [paper.toBackground()],
      areas: [paper.toArea(name)],
      layers: [DocumentLayer(id: createUniqueId(), content: content)],
    );

/// The sheet of a week or a month in the planner. One that is there already is
/// opened as it is, with everything that was written on it.
Future<({String path, String page})> preparePlanner(
  TypedDirectoryFileSystem<NoteFile> system,
  DateTime day,
  List<CalendarEvent> events, {
  required bool month,
  required Paper like,
}) {
  final paper = Paper(
    size: like.size,
    dark: like.dark,
    landscape: true,
    ruling: month ? PaperRuling.month : PaperRuling.week,
  );
  final monday = weekOf(day);
  // The year of the week, which is not always the one of the day.
  final year = DateTime(monday.year, monday.month, monday.day + 3).year;
  return preparePage(
    system,
    note: plannerNote,
    name: month ? monthName(day) : 'Woche ${weekNumber(day)}, $year',
    paper: paper,
    build: () => month
        ? buildMonthSheet(day, events, paper)
        : buildWeekSheet(monday, events, paper),
  );
}

/// The name of a notebook for [title], without what no file may contain.
String noteNameFor(String title) {
  final name = title
      .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(RegExp(r'^[. ]+|[. ]+$'), '');
  return name.isEmpty
      ? 'Termin'
      : name.length > 80
      ? name.substring(0, 80).trimRight()
      : name;
}

/// The first lines of the page that belongs to one day of an event.
DocumentPage buildEventPage(CalendarEvent event, Paper paper) {
  final framed = paper.marginLeft != null || paper.marginRight != null;
  final left = (paper.marginLeft ?? 10) + 5;
  final width = paper.widthMm - (paper.marginRight ?? 10) - 5 - left;
  final top = framed ? 17.5 : 15.0;
  final inks = inksFor(paper);
  return _sheet(paper, dayName(event.start), [
    writeOnPage(
      _fit(event.title, width, 28),
      left,
      top + 1,
      28,
      inks.accent,
      width: width,
    ),
    writeOnPage(
      [
        '${longDay(event.start)} ${event.start.year}',
        if (!event.allDay)
          '${DateFormat('HH:mm').format(event.start)} bis '
              '${DateFormat('HH:mm').format(event.end)}',
        if (event.place.isNotEmpty) event.place,
      ].join(', '),
      left,
      top + 11.5,
      14,
      inks.soft,
      width: width,
    ),
  ]);
}

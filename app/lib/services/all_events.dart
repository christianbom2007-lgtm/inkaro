import 'package:butterfly/models/own_event.dart';
import 'package:butterfly/models/repeat.dart';
import 'package:butterfly/services/google_calendar.dart';
import 'package:butterfly/services/other_calendars.dart';
import 'package:butterfly/services/google_mirror.dart';
import 'package:butterfly/services/ics.dart';
import 'package:butterfly/services/own_events.dart';
import 'package:butterfly/services/task_text.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

const ownCalendar = 'Inkaro';

/// One day of an event of this app.
CalendarEvent ownOn(OwnEvent event, DateTime start) => CalendarEvent(
  id: '${event.id}@${wallText(start)}',
  key: 'own:${event.id}',
  title: event.title,
  place: event.place,
  calendar: ownCalendar,
  start: atWall(start),
  end: event.endOf(start),
  allDay: event.allDay,
  color: event.color == null ? null : Color(0xFF000000 | event.color!),
  own: event,
);

/// Everything from all calendars between two moments, in the order of time.
List<CalendarEvent> gatherEvents(
  DateTime from,
  DateTime to, {
  required OwnEventsState own,
  CalendarState google = const CalendarState(),
  List<OtherCalendar> others = const [],
}) {
  bool within(DateTime start, DateTime end) =>
      start.isBefore(to) &&
      (end.isAfter(from) || end == start && !start.isBefore(from));
  final mirrored = {
    for (final id in own.all.keys) 'google:${GoogleMirror.idFor(id)}',
  };
  return [
    for (final event in own.events)
      for (final start in event.starts(from, to))
        if (within(atWall(start), event.endOf(start))) ownOn(event, start),
    for (final event in google.events ?? const <CalendarEvent>[])
      // What this app itself put there is already in the list.
      if (within(event.start, event.end) && !mirrored.contains(event.key))
        event,
    for (final calendar in others)
      if (calendar.shown)
        for (final e
            in calendar.content?.between(from, to) ?? const <IcsMoment>[])
          if (within(e.start, e.end))
            CalendarEvent(
              id: '${calendar.id}:${e.event.uid}@${e.start.toIso8601String()}',
              key: 'ics:${e.event.uid}',
              title: e.event.title,
              place: e.event.place,
              calendar: calendar.name,
              start: e.start,
              end: e.end,
              allDay: e.event.allDay,
              color: Color(0xFF000000 | calendar.color),
            ),
  ]..sort((a, b) {
    if (a.allDay != b.allDay) return a.allDay ? -1 : 1;
    final order = a.start.compareTo(b.start);
    return order != 0 ? order : a.title.compareTo(b.title);
  });
}

/// The same with what this app knows right now. Rebuilds when it changes.
List<CalendarEvent> watchEvents(
  BuildContext context,
  DateTime from,
  DateTime to,
) => gatherEvents(
  from,
  to,
  own: context.watch<OwnEvents>().state,
  google: context.watch<GoogleCalendar>().state,
  others: context.watch<OtherCalendars>().state,
);

/// Deadlines and exams that are still to come, the next one first.
List<CalendarEvent> deadlines(OwnEventsState own, DateTime now) {
  final today = dayOf(now);
  return [
    for (final event in own.events)
      if (event.kind == EventKind.deadline)
        if (event
                .starts(today, DateTime(today.year + 1, today.month, today.day))
                .where((e) => !event.endOf(e).isBefore(now))
                .firstOrNull
            case final start?)
          ownOn(event, start),
  ]..sort((a, b) => a.start.compareTo(b.start));
}

/// "heute", "morgen", "noch 12 Tage".
String countdown(DateTime day, DateTime now) =>
    switch (daysUntil(day, dayOf(now))) {
      0 => 'heute',
      1 => 'morgen',
      final days => 'noch $days Tage',
    };

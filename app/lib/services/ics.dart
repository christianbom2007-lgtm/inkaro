import 'dart:convert';

import 'package:butterfly/models/own_event.dart';
import 'package:butterfly/models/repeat.dart';

/// One event of a calendar file.
class IcsEvent {
  final String uid, title, place;

  /// What the clocks of its own time zone show.
  final DateTime start;
  final Duration length;
  final bool allDay;
  final Repeat? repeat;
  final Set<DateTime> extra;

  /// Days that are left out. In UTC they are moments, otherwise clock times.
  final Set<DateTime> without;

  /// The time zone, "UTC", or empty for the clocks of the person.
  final String zone;

  /// Stands for this one day of a repeated event.
  final DateTime? instead;
  const IcsEvent({
    required this.uid,
    required this.title,
    required this.start,
    this.length = Duration.zero,
    this.allDay = false,
    this.place = '',
    this.repeat,
    this.without = const {},
    this.extra = const {},
    this.zone = '',
    this.instead,
  });
}

typedef _Change = ({DateTime start, Duration offset, Repeat? repeat});
typedef IcsMoment = ({IcsEvent event, DateTime start, DateTime end});

/// A calendar file, as universities, schools and other calendars give it out.
/// It may come from anywhere: nothing in it is ever run, opened or loaded.
class IcsCalendar {
  static const maxBytes = 5 * 1024 * 1024, maxEvents = 20000;

  final String name;
  final List<IcsEvent> events;
  final Map<String, List<_Change>> _zones;

  /// Events whose repetition this app does not understand. Only their first
  /// day is shown.
  final int unclear;
  const IcsCalendar._(this.name, this.events, this._zones, this.unclear);

  /// Throws a [FormatException] if it is no calendar.
  static IcsCalendar parse(List<int> bytes) {
    if (bytes.length > maxBytes) {
      throw const FormatException('Der Kalender ist zu groß.');
    }
    final text = utf8.decode(bytes, allowMalformed: true);
    // Long lines go on in the next one after a space.
    final lines = text
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .replaceAll(RegExp(r'\n[ \t]'), '')
        .split('\n');
    if (!lines
        .take(20)
        .any((e) => e.toUpperCase().trim().endsWith('BEGIN:VCALENDAR'))) {
      throw const FormatException('Das ist keine Kalenderdatei.');
    }
    var name = '';
    var unclear = 0;
    final events = <IcsEvent>[];
    final zones = <String, List<_Change>>{};
    final open = <String>[];
    var fields = <String, List<_Line>>{};
    var zone = '';
    for (final raw in lines) {
      final line = _Line.read(raw);
      if (line == null) continue;
      if (line.name == 'BEGIN') {
        open.add(line.value.toUpperCase());
        // An alarm within an event has a description of its own.
        if (const {'VEVENT', 'STANDARD', 'DAYLIGHT'}.contains(open.last)) {
          fields = {};
        }
        continue;
      }
      final part = open.lastOrNull;
      if (line.name == 'END') {
        if (open.isNotEmpty) open.removeLast();
        if (part == 'VEVENT') {
          final event = _event(fields);
          if (event != null) {
            if (events.length == maxEvents) {
              throw const FormatException('Der Kalender hat zu viele Termine.');
            }
            events.add(event);
            if (event.repeat == null && fields.containsKey('RRULE')) unclear++;
          }
        } else if (part == 'STANDARD' || part == 'DAYLIGHT') {
          final start = parseIcsTime(fields['DTSTART']?.first.value ?? '');
          final offset = _offset(fields['TZOFFSETTO']?.first.value ?? '');
          final rule = fields['RRULE']?.first.value;
          if (start != null && offset != null && zone.isNotEmpty) {
            (zones[zone] ??= []).add((
              start: wallOf(start),
              offset: offset,
              repeat: rule == null ? null : Repeat.parse(rule),
            ));
          }
        }
        continue;
      }
      if (part == 'VCALENDAR' && line.name == 'X-WR-CALNAME') {
        name = _text(line.value, 80);
      } else if (part == 'VTIMEZONE' && line.name == 'TZID') {
        zone = line.value;
      } else if (const {'VEVENT', 'STANDARD', 'DAYLIGHT'}.contains(part)) {
        (fields[line.name] ??= []).add(line);
      }
    }
    return IcsCalendar._(name, events, zones, unclear);
  }

  static Duration? _offset(String text) {
    final match = RegExp(r'^([+-])(\d\d)(\d\d)(\d\d)?$').firstMatch(text);
    if (match == null) return null;
    final offset = Duration(
      hours: int.parse(match.group(2)!),
      minutes: int.parse(match.group(3)!),
      seconds: int.parse(match.group(4) ?? '0'),
    );
    return match.group(1) == '-' ? -offset : offset;
  }

  static String _text(String value, int limit) {
    final text = value
        .replaceAllMapped(
          RegExp(r'\\(.)'),
          (e) => switch (e.group(1)!) {
            'n' || 'N' => ' ',
            final other => other,
          },
        )
        // Invisible characters can turn a line of text around.
        .replaceAll(
          RegExp('[\u0000-\u001f\u007f\u200e\u200f\u202a-\u202e\u2066-\u2069]'),
          ' ',
        )
        .trim();
    return text.length > limit ? text.substring(0, limit) : text;
  }

  static Duration? _duration(String text) {
    final match = RegExp(
      r'^\+?P(?:(\d+)W)?(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?)?$',
    ).firstMatch(text.toUpperCase());
    if (match == null) return null;
    int part(int i) => int.tryParse(match.group(i) ?? '0') ?? 0;
    return Duration(
      days: part(1) * 7 + part(2),
      hours: part(3),
      minutes: part(4),
      seconds: part(5),
    );
  }

  static IcsEvent? _event(Map<String, List<_Line>> fields) {
    String value(String key) => fields[key]?.first.value ?? '';
    if (value('STATUS').toUpperCase() == 'CANCELLED' &&
        !fields.containsKey('RECURRENCE-ID')) {
      return null;
    }
    final begin = fields['DTSTART']?.first;
    final start = begin == null ? null : parseIcsTime(begin.value);
    if (start == null) return null;
    final allDay = begin!.value.trim().length == 8;
    final end = parseIcsTime(value('DTEND'));
    var length = end != null
        ? wallOf(end).difference(wallOf(start))
        : _duration(value('DURATION')) ??
              (allDay ? const Duration(days: 1) : Duration.zero);
    if (length.isNegative || length.inDays > 400) length = Duration.zero;
    Set<DateTime> days(String key) => {
      for (final line in fields[key] ?? const <_Line>[])
        for (final text in line.value.split(',').take(2000))
          ?parseIcsTime(text),
    };
    final title = _text(value('SUMMARY'), OwnEvent.maxLength);
    final instead = parseIcsTime(value('RECURRENCE-ID'));
    final cancelled = value('STATUS').toUpperCase() == 'CANCELLED';
    return IcsEvent(
      uid: value('UID'),
      title: cancelled
          ? ''
          : title.isEmpty
          ? 'Ohne Titel'
          : title,
      place: _text(value('LOCATION'), OwnEvent.maxLength),
      start: wallOf(start),
      length: length,
      allDay: allDay,
      zone: start.isUtc ? 'UTC' : begin.zone,
      repeat: fields.containsKey('RRULE') ? Repeat.parse(value('RRULE')) : null,
      without: days('EXDATE'),
      extra: {for (final e in days('RDATE')) wallOf(e)},
      instead: instead,
    );
  }

  /// The moment, in the time of this device.
  DateTime _moment(DateTime wall, String zone) {
    if (zone == 'UTC') return wall.toLocal();
    final changes = _zones[zone];
    if (changes == null) return atWall(wall);
    // Of all changes of the clocks the last one before counts.
    _Change? valid;
    DateTime? since;
    for (final change in changes) {
      var last = change.start;
      if (change.repeat case final repeat?) {
        for (final time in repeat.between(
          change.start,
          DateTime.utc(wall.year - 1),
          wall.add(const Duration(seconds: 1)),
          moment: (e) => e,
        )) {
          last = time;
        }
      }
      if (last.isAfter(wall)) continue;
      if (since == null || last.isAfter(since)) {
        since = last;
        valid = change;
      }
    }
    valid ??= changes.first;
    return wall.subtract(valid.offset).toLocal();
  }

  /// Whether [named] means the time that begins at [start].
  bool _means(DateTime named, DateTime start, String zone) => named.isUtc
      ? _moment(start, zone).isAtSameMomentAs(named)
      : wallOf(named) == start ||
            wallOf(named) == DateTime.utc(start.year, start.month, start.day);

  /// What takes place between two moments.
  List<IcsMoment> between(DateTime from, DateTime to) {
    // A zone can be most of a day away.
    final first = wallOf(from).subtract(const Duration(days: 1));
    final last = wallOf(to).add(const Duration(days: 1));
    final moved = <String, Set<DateTime>>{};
    for (final event in events) {
      if (event.instead case final day?) (moved[event.uid] ??= {}).add(day);
    }
    final result = <IcsMoment>[];
    for (final event in events) {
      if (event.title.isEmpty) continue;
      final begin = first.subtract(event.length);
      final starts = <DateTime>{
        ...event.repeat?.between(
              event.start,
              begin,
              last,
              moment: (e) => _moment(e, event.zone),
            ) ??
            [event.start],
        ...event.extra,
      };
      for (final start in starts) {
        if (start.isBefore(begin) || !start.isBefore(last)) continue;
        if (event.instead == null &&
            [
              ...event.without,
              ...?moved[event.uid],
            ].any((e) => _means(e, start, event.zone))) {
          continue;
        }
        final DateTime at, end;
        if (event.allDay) {
          at = atWall(start);
          end = atWall(start.add(event.length));
        } else {
          at = _moment(start, event.zone);
          end = at.add(event.length);
        }
        if (!at.isBefore(to) || end.isBefore(from)) continue;
        result.add((event: event, start: at, end: end));
      }
    }
    return result;
  }
}

class _Line {
  final String name, value, zone;
  const _Line(this.name, this.value, this.zone);

  static _Line? read(String line) {
    // A colon within quotes belongs to a parameter.
    var quoted = false;
    for (var i = 0; i < line.length; i++) {
      final sign = line[i];
      if (sign == '"') quoted = !quoted;
      if (sign != ':' || quoted) continue;
      final head = line.substring(0, i).split(';');
      final zone = head
          .skip(1)
          .where((e) => e.toUpperCase().startsWith('TZID='))
          .map((e) => e.substring(5).replaceAll('"', ''))
          .firstOrNull;
      return _Line(
        head.first.replaceAll('\ufeff', '').trim().toUpperCase(),
        line.substring(i + 1).trim(),
        zone ?? '',
      );
    }
    return null;
  }
}

/// The own events as a file that any other calendar can open.
String writeIcs(Iterable<OwnEvent> events, DateTime now) {
  String escape(String text) => text
      .replaceAll(r'\', r'\\')
      .replaceAll(';', r'\;')
      .replaceAll(',', r'\,')
      .replaceAll('\r', '')
      .replaceAll('\n', r'\n');
  final buffer = StringBuffer();
  void line(String text) {
    // No line may be longer than 75 bytes.
    var bytes = 0;
    for (final sign in text.runes) {
      final letter = String.fromCharCode(sign);
      final size = utf8.encode(letter).length;
      if (bytes + size > 74) {
        buffer.write('\r\n ');
        bytes = 1;
      }
      buffer.write(letter);
      bytes += size;
    }
    buffer.write('\r\n');
  }

  line('BEGIN:VCALENDAR');
  line('VERSION:2.0');
  line('PRODID:-//Inkaro//Kalender//DE');
  line('X-WR-CALNAME:Inkaro');
  for (final event in events) {
    if (event.deleted) continue;
    final end = event.start.add(Duration(minutes: event.minutes));
    line('BEGIN:VEVENT');
    line('UID:${event.id}@inkaro');
    line('DTSTAMP:${icsTime(now.toUtc())}');
    if (event.allDay) {
      line('DTSTART;VALUE=DATE:${dayKey(event.start)}');
      line('DTEND;VALUE=DATE:${dayKey(end)}');
    } else {
      line('DTSTART:${wallText(event.start)}');
      line('DTEND:${wallText(end)}');
    }
    line('SUMMARY:${escape(event.title)}');
    if (event.place.isNotEmpty) line('LOCATION:${escape(event.place)}');
    if (event.notes.isNotEmpty) line('DESCRIPTION:${escape(event.notes)}');
    if (event.repeat case final repeat?) line('RRULE:${repeat.toRule()}');
    for (final day in event.skipped) {
      line(
        event.allDay
            ? 'EXDATE;VALUE=DATE:$day'
            : 'EXDATE:$day${wallText(event.start).substring(8)}',
      );
    }
    line('END:VEVENT');
  }
  line('END:VCALENDAR');
  return buffer.toString();
}

import 'package:butterfly/models/repeat.dart';
import 'package:collection/collection.dart';

enum EventKind {
  event('Termin'),
  lesson('Stunde'),
  deadline('Frist oder Klausur'),
  block('Zeitblock');

  final String label;
  const EventKind(this.label);
}

/// An event that belongs to this app, or a trace that it was deleted.
class OwnEvent {
  static const maxLength = 500, maxMinutes = 60 * 24 * 60;

  final String id, title, place, notes;
  final EventKind kind;

  /// What the clocks show, see [wallOf].
  final DateTime start;

  /// How long it takes. For whole days the number of days in minutes.
  final int minutes;
  final bool allDay;

  /// 0xRRGGBB, or null for the colour of the app.
  final int? color;
  final Repeat? repeat;

  /// Days on which a repeated event does not take place.
  final Set<String> skipped;

  /// When it was changed last, in milliseconds. The newest one counts when two
  /// devices changed the same event.
  final int changed;
  final bool deleted;

  const OwnEvent({
    required this.id,
    required this.title,
    required this.start,
    this.minutes = 60,
    this.allDay = false,
    this.kind = EventKind.event,
    this.place = '',
    this.notes = '',
    this.color,
    this.repeat,
    this.skipped = const {},
    this.changed = 0,
    this.deleted = false,
  });

  /// Null if it is not worth keeping. The file may come from anywhere.
  static OwnEvent? read(Object? json) {
    if (json is! Map) return null;
    String text(String key, [int limit = maxLength]) {
      final value = json[key];
      return value is! String
          ? ''
          : value.length > limit
          ? value.substring(0, limit)
          : value;
    }

    int? number(String key) => json[key] is int ? json[key] as int : null;
    final id = text('id', 80), changed = number('changed') ?? 0;
    if (id.isEmpty || changed < 0) return null;
    if (json['deleted'] == true) return OwnEvent.gone(id, changed);
    final start = parseIcsTime(text('start'));
    if (start == null) return null;
    final repeat = text('repeat');
    return OwnEvent(
      id: id,
      title: text('title'),
      start: wallOf(start),
      minutes: (number('minutes') ?? 60).clamp(0, maxMinutes),
      allDay: json['allDay'] == true,
      kind: EventKind.values.asNameMap()[json['kind']] ?? EventKind.event,
      place: text('place'),
      notes: text('notes', 10000),
      color: number('color')?.clamp(0, 0xFFFFFF),
      repeat: repeat.isEmpty ? null : Repeat.parse(repeat),
      skipped: {
        for (final day
            in json['skipped'] is List ? json['skipped'] as List : const [])
          if (day is String && day.length == 8) day,
      },
      changed: changed,
    );
  }

  OwnEvent.gone(this.id, this.changed)
    : title = '',
      place = '',
      notes = '',
      kind = EventKind.event,
      start = DateTime.utc(2000),
      minutes = 0,
      allDay = false,
      color = null,
      repeat = null,
      skipped = const {},
      deleted = true;

  Map<String, dynamic> toJson() => deleted
      ? {'id': id, 'deleted': true, 'changed': changed}
      : {
          'id': id,
          'title': title,
          'start': wallText(start),
          'minutes': minutes,
          'changed': changed,
          if (allDay) 'allDay': true,
          if (kind != EventKind.event) 'kind': kind.name,
          if (place.isNotEmpty) 'place': place,
          if (notes.isNotEmpty) 'notes': notes,
          'color': ?color,
          'repeat': ?repeat?.toRule(),
          if (skipped.isNotEmpty) 'skipped': skipped.sorted(),
        };

  OwnEvent copyWith({
    String? id,
    String? title,
    String? place,
    String? notes,
    DateTime? start,
    int? minutes,
    bool? allDay,
    EventKind? kind,
    int? Function()? color,
    Repeat? Function()? repeat,
    Set<String>? skipped,
    int? changed,
  }) => OwnEvent(
    id: id ?? this.id,
    title: title ?? this.title,
    place: place ?? this.place,
    notes: notes ?? this.notes,
    start: start ?? this.start,
    minutes: minutes ?? this.minutes,
    allDay: allDay ?? this.allDay,
    kind: kind ?? this.kind,
    color: color == null ? this.color : color(),
    repeat: repeat == null ? this.repeat : repeat(),
    skipped: skipped ?? this.skipped,
    changed: changed ?? this.changed,
  );

  /// The beginnings between two moments, in what the clocks show.
  Iterable<DateTime> starts(DateTime from, DateTime to) sync* {
    if (deleted) return;
    // What began earlier may still be going on.
    final first = wallOf(from).subtract(Duration(minutes: minutes));
    final last = wallOf(to);
    final repeat = this.repeat;
    if (repeat == null) {
      if (!start.isBefore(first) && start.isBefore(last)) yield start;
      return;
    }
    for (final time in repeat.between(start, first, last)) {
      if (!skipped.contains(dayKey(time))) yield time;
    }
  }

  DateTime endOf(DateTime start) =>
      atWall(start.add(Duration(minutes: minutes)));
}

/// Without the mark for a moment, because it is only what the clocks show.
String wallText(DateTime wall) => icsTime(wall).replaceAll('Z', '');

String dayKey(DateTime day) => icsTime(day).substring(0, 8);

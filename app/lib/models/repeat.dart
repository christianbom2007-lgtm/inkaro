enum RepeatEvery {
  day('DAILY'),
  week('WEEKLY'),
  month('MONTHLY'),
  year('YEARLY');

  final String rule;
  const RepeatEvery(this.rule);
}

/// The hands of a clock without a time zone. Kept in UTC, because there every
/// day has 24 hours and nothing shifts while counting.
DateTime wallOf(DateTime time) => DateTime.utc(
  time.year,
  time.month,
  time.day,
  time.hour,
  time.minute,
  time.second,
);

/// The moment at which clocks here show [wall].
DateTime atWall(DateTime wall) => DateTime(
  wall.year,
  wall.month,
  wall.day,
  wall.hour,
  wall.minute,
  wall.second,
);

/// How something comes back, in the words of calendar files (RFC 5545).
class Repeat {
  final RepeatEvery every;
  final int interval;

  /// Monday is 1. The number says which one of the month or the year, -1 the
  /// last one and 0 every one.
  final List<(int nth, int weekday)> days;
  final List<int> monthDays, months, positions;
  final int weekStart;
  final int? count;

  /// Nothing begins after this moment. In UTC it is a moment, otherwise what
  /// the clocks show.
  final DateTime? until;

  const Repeat(
    this.every, {
    this.interval = 1,
    this.days = const [],
    this.monthDays = const [],
    this.months = const [],
    this.positions = const [],
    this.weekStart = 1,
    this.count,
    this.until,
  });

  static const _names = ['MO', 'TU', 'WE', 'TH', 'FR', 'SA', 'SU'];

  /// Null for a rule that this app does not understand. Showing wrong days
  /// would be worse than showing one.
  static Repeat? parse(String rule) {
    final parts = <String, String>{};
    for (final part in rule.trim().toUpperCase().split(';')) {
      if (part.isEmpty) continue;
      final at = part.indexOf('=');
      if (at < 1) return null;
      parts[part.substring(0, at)] = part.substring(at + 1);
    }
    final name = parts.remove('FREQ');
    final found = RepeatEvery.values.where((e) => e.rule == name).firstOrNull;
    if (found == null) return null;
    List<int>? numbers(String key, int limit) {
      final text = parts.remove(key);
      if (text == null) return const [];
      final result = [for (final e in text.split(',')) int.tryParse(e)];
      return result.any((e) => e == null || e == 0 || e.abs() > limit)
          ? null
          : result.nonNulls.toList();
    }

    final interval = int.tryParse(parts.remove('INTERVAL') ?? '1');
    final countText = parts.remove('COUNT');
    final count = countText == null ? null : int.tryParse(countText);
    final untilText = parts.remove('UNTIL');
    final until = untilText == null ? null : parseIcsTime(untilText);
    final start = _names.indexOf(parts.remove('WKST') ?? 'MO') + 1;
    final monthDays = numbers('BYMONTHDAY', 31);
    final months = numbers('BYMONTH', 12);
    final positions = numbers('BYSETPOS', 366);
    final days = <(int, int)>[];
    for (final text in (parts.remove('BYDAY') ?? '').split(',')) {
      if (text.isEmpty) continue;
      if (text.length < 2) return null;
      final day = _names.indexOf(text.substring(text.length - 2)) + 1;
      final nth = text.length == 2
          ? 0
          : int.tryParse(text.substring(0, text.length - 2));
      if (day == 0 || nth == null || nth.abs() > 53) return null;
      days.add((nth, day));
    }
    if (parts.isNotEmpty ||
        interval == null ||
        interval < 1 ||
        interval > 1000 ||
        (countText != null && (count == null || count < 1)) ||
        (untilText != null && until == null) ||
        start == 0 ||
        monthDays == null ||
        months == null ||
        positions == null) {
      return null;
    }
    return Repeat(
      found,
      interval: interval,
      days: days,
      monthDays: monthDays,
      months: months,
      positions: positions,
      weekStart: start,
      count: count,
      until: until == null
          ? null
          : untilText!.length > 8
          ? until
          // A whole day is meant up to its end.
          : DateTime(until.year, until.month, until.day, 23, 59, 59),
    );
  }

  String toRule() => [
    'FREQ=${every.rule}',
    if (interval > 1) 'INTERVAL=$interval',
    if (days.isNotEmpty)
      'BYDAY=${days.map((e) => '${e.$1 == 0 ? '' : e.$1}${_names[e.$2 - 1]}').join(',')}',
    if (monthDays.isNotEmpty) 'BYMONTHDAY=${monthDays.join(',')}',
    if (months.isNotEmpty) 'BYMONTH=${months.join(',')}',
    if (positions.isNotEmpty) 'BYSETPOS=${positions.join(',')}',
    if (weekStart != 1) 'WKST=${_names[weekStart - 1]}',
    if (count != null) 'COUNT=$count',
    if (until case final until?) 'UNTIL=${icsTime(until)}',
  ].join(';');

  Repeat copyWith({DateTime? until}) => Repeat(
    every,
    interval: interval,
    days: days,
    monthDays: monthDays,
    months: months,
    positions: positions,
    weekStart: weekStart,
    count: until == null ? count : null,
    until: until ?? this.until,
  );

  static DateTime _day(int year, int month, int day) =>
      DateTime.utc(year, month, day);

  static int _length(int year, int month) => _day(year, month + 1, 0).day;

  Iterable<int> _inMonth(int year, int month, DateTime start) sync* {
    final length = _length(year, month);
    final first = _day(year, month, 1).weekday;
    final numbered = {
      for (final e in monthDays)
        if (e > 0 && e <= length)
          e
        else if (e < 0 && -e <= length)
          length + 1 + e,
    };
    final named = <int>{};
    for (final (nth, weekday) in days) {
      final all = [
        for (var d = 1 + (weekday - first) % 7; d <= length; d += 7) d,
      ];
      if (nth == 0) {
        named.addAll(all);
      } else if (nth.abs() <= all.length) {
        named.add(all[nth > 0 ? nth - 1 : all.length + nth]);
      }
    }
    if (monthDays.isEmpty && days.isEmpty) {
      if (start.day <= length) yield start.day;
    } else if (monthDays.isEmpty) {
      yield* named;
    } else if (days.isEmpty) {
      yield* numbered;
    } else {
      yield* numbered.intersection(named);
    }
  }

  /// All days that the period with this number offers, in order.
  List<DateTime> _period(DateTime start, int number) {
    final step = number * interval;
    final result = <DateTime>[];
    switch (every) {
      case RepeatEvery.day:
        final day = _day(start.year, start.month, start.day + step);
        if ((days.isEmpty || days.any((e) => e.$2 == day.weekday)) &&
            (monthDays.isEmpty ||
                monthDays.contains(day.day) ||
                monthDays.contains(
                  day.day - _length(day.year, day.month) - 1,
                ))) {
          result.add(day);
        }
      case RepeatEvery.week:
        final first = _day(
          start.year,
          start.month,
          start.day - (start.weekday - weekStart) % 7 + step * 7,
        );
        for (var i = 0; i < 7; i++) {
          final day = _day(first.year, first.month, first.day + i);
          if (days.isEmpty
              ? day.weekday == start.weekday
              : days.any((e) => e.$2 == day.weekday)) {
            result.add(day);
          }
        }
      case RepeatEvery.month:
        final month = _day(start.year, start.month + step, 1);
        for (final day in _inMonth(month.year, month.month, start)) {
          result.add(_day(month.year, month.month, day));
        }
      case RepeatEvery.year:
        final year = start.year + step;
        if (months.isEmpty && monthDays.isEmpty && days.isNotEmpty) {
          for (final (nth, weekday) in days) {
            final all = [
              for (
                var d = _day(
                  year,
                  1,
                  1 + (weekday - _day(year, 1, 1).weekday) % 7,
                );
                d.year == year;
                d = _day(d.year, d.month, d.day + 7)
              )
                d,
            ];
            if (nth == 0) {
              result.addAll(all);
            } else if (nth.abs() <= all.length) {
              result.add(all[nth > 0 ? nth - 1 : all.length + nth]);
            }
          }
        } else {
          for (final month
              in months.isNotEmpty
                  ? months
                  : monthDays.isNotEmpty
                  ? [for (var i = 1; i <= 12; i++) i]
                  : [start.month]) {
            for (final day in _inMonth(year, month, start)) {
              result.add(_day(year, month, day));
            }
          }
        }
    }
    if (months.isNotEmpty) result.removeWhere((e) => !months.contains(e.month));
    result.sort();
    if (positions.isEmpty) return result;
    return {
      for (final e in positions)
        if (e.abs() <= result.length) result[e > 0 ? e - 1 : result.length + e],
    }.toList()..sort();
  }

  /// The number of a period that surely lies before [day].
  int _periodBefore(DateTime start, DateTime day) {
    final days = day.difference(start).inDays;
    if (days <= 0) return 0;
    final length = switch (every) {
      RepeatEvery.day => 1,
      RepeatEvery.week => 7,
      RepeatEvery.month => 31,
      RepeatEvery.year => 366,
    };
    return (days ~/ (length * interval) - 1).clamp(0, 1 << 30);
  }

  /// When it begins between [from] and [to], in what the clocks show. [moment]
  /// tells when that is, for an end that is given as a moment.
  Iterable<DateTime> between(
    DateTime start,
    DateTime from,
    DateTime to, {
    DateTime Function(DateTime wall) moment = atWall,
  }) sync* {
    assert(start.isUtc && from.isUtc && to.isUtc);
    var left = count ?? -1;
    var empty = 0;
    // Only what is counted has to be gone through from the beginning.
    var number = count == null ? _periodBefore(start, from) : 0;
    for (; empty < 1500; number++) {
      final offered = _period(start, number);
      // The 29th of February leaves many years out, but not a thousand.
      empty = offered.isEmpty ? empty + 1 : 0;
      for (final day in offered) {
        final time = DateTime.utc(
          day.year,
          day.month,
          day.day,
          start.hour,
          start.minute,
          start.second,
        );
        if (time.isBefore(start)) continue;
        if (!time.isBefore(to)) return;
        if (until case final until?
            when until.isUtc
                ? moment(time).isAfter(until)
                : wallOf(time).isAfter(wallOf(until))) {
          return;
        }
        if (left == 0) return;
        left--;
        if (!time.isBefore(from)) yield time;
      }
    }
  }
}

/// 20270301, 20270301T090000 or 20270301T080000Z. Only the last one is a
/// moment and comes back in UTC, the others are what a clock shows.
DateTime? parseIcsTime(String text) {
  final match = RegExp(r'^(\d{4})(\d\d)(\d\d)(?:T(\d\d)(\d\d)(\d\d)?(Z)?)?$')
      .firstMatch(text.trim().toUpperCase());
  if (match == null) return null;
  int part(int i) => int.parse(match.group(i) ?? '0');
  final wall = DateTime.utc(
    part(1),
    part(2),
    part(3),
    part(4),
    part(5),
    part(6).clamp(0, 59),
  );
  // The 31st of February does not exist.
  if (wall.month != part(2) || wall.day != part(3) || part(4) > 23) return null;
  return match.group(7) == null ? atWall(wall) : wall;
}

String icsTime(DateTime time) {
  String two(int n) => '$n'.padLeft(2, '0');
  return '${'${time.year}'.padLeft(4, '0')}${two(time.month)}${two(time.day)}'
      'T${two(time.hour)}${two(time.minute)}${two(time.second)}'
      '${time.isUtc ? 'Z' : ''}';
}

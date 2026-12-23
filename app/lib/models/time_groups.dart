/// The headlines of the timeline, from today backwards.
String timeGroup(DateTime? changed, DateTime now) {
  if (changed == null) return 'Ohne Datum';
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(changed.year, changed.month, changed.day);
  DateTime before(int days) =>
      DateTime(today.year, today.month, today.day - days);
  // The clock of another device may be ahead.
  if (!day.isBefore(today)) return 'Heute';
  if (day == before(1)) return 'Gestern';
  final monday = before(now.weekday - 1);
  if (!day.isBefore(monday)) return 'Diese Woche';
  if (!day.isBefore(before(now.weekday + 6))) return 'Letzte Woche';
  const months = [
    'Januar',
    'Februar',
    'März',
    'April',
    'Mai',
    'Juni',
    'Juli',
    'August',
    'September',
    'Oktober',
    'November',
    'Dezember',
  ];
  final month = months[day.month - 1];
  return day.year == now.year ? month : '$month ${day.year}';
}

/// [items] below their headlines. They are already in order.
List<(String, List<T>)> inTime<T>(
  Iterable<T> items,
  DateTime? Function(T) changed,
  DateTime now,
) {
  final groups = <(String, List<T>)>[];
  for (final item in items) {
    final title = timeGroup(changed(item), now);
    if (groups.isEmpty || groups.last.$1 != title) groups.add((title, []));
    groups.last.$2.add(item);
  }
  return groups;
}

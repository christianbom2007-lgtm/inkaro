/// Parts of a page in the order somebody gave them, and whether each is seen.
/// Unknown names are left out, parts of a newer version stand at the end.
List<(T, bool)> orderOf<T extends Enum>(
  List<String> stored,
  List<T> parts, {
  Set<T> always = const {},
  Set<T> hiddenAtFirst = const {},
}) {
  final order = <T, bool>{};
  for (final name in stored) {
    final hidden = name.startsWith('-');
    final part = parts
        .where((e) => e.name == (hidden ? name.substring(1) : name))
        .firstOrNull;
    if (part != null) order[part] = !hidden || always.contains(part);
  }
  for (final part in parts) {
    order.putIfAbsent(part, () => !hiddenAtFirst.contains(part));
  }
  return [for (final e in order.entries) (e.key, e.value)];
}

List<String> writeOrder<T extends Enum>(List<(T, bool)> order) => [
  for (final (part, shown) in order) '${shown ? '' : '-'}${part.name}',
];

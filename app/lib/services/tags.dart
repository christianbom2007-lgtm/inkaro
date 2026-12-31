/// Where a notebook keeps its tags, and the notebooks it was connected with on
/// the map. Both lie in the notebook itself, so that every device knows them.
const tagsKey = 'schlagwoerter', bondsKey = 'verbindungen';

final _forbidden = RegExp(r'[^\p{L}\p{N}_/-]+', unicode: true);
final _letter = RegExp(r'\p{L}', unicode: true);
final _typed = RegExp(r'(?<![^\s(])#([\p{L}\p{N}_/-]+)', unicode: true);
final _color = RegExp(r'^(?=.*\d)(?:[0-9a-f]{3}|[0-9a-f]{6}|[0-9a-f]{8})$');

/// A tag as Obsidian also understands it: without spaces, and never only a
/// number. Empty if nothing is left of it.
String cleanTag(String value) {
  final tag = value
      .trim()
      .replaceAll(RegExp(r'\s+'), '-')
      .replaceAll(_forbidden, '')
      .replaceAll(RegExp(r'^[-/]+|[-/]+$'), '');
  return _letter.hasMatch(tag) ? tag : '';
}

/// "Klausur" and "klausur" are the same tag. The first way to write it stays.
List<String> uniqueTags(Iterable<String> tags) {
  final seen = <String>{};
  return [
    for (final tag in tags.map(cleanTag))
      if (tag.isNotEmpty && seen.add(tag.toLowerCase())) tag,
  ];
}

/// Tags that were typed on a page, such as "#klausur". A colour is none.
Iterable<String> typedTags(String text) => _typed
    .allMatches(text)
    .map((e) => e.group(1)!)
    .where((e) => !_color.hasMatch(e.toLowerCase()))
    .map(cleanTag)
    .where((e) => e.isNotEmpty);

List<String> _strings(Object? value) => [
  if (value is List)
    for (final entry in value)
      if (entry is String && entry.isNotEmpty) entry,
];

List<String> tagsIn(Map<String, dynamic> extra) =>
    uniqueTags(_strings(extra[tagsKey]));

List<String> bondsIn(Map<String, dynamic> extra) => _strings(extra[bondsKey]);

Map<String, dynamic> _withList(
  Map<String, dynamic> extra,
  String key,
  List<String> list,
) => {
  for (final entry in extra.entries)
    if (entry.key != key) entry.key: entry.value,
  if (list.isNotEmpty) key: list,
};

Map<String, dynamic> withTags(
  Map<String, dynamic> extra,
  Iterable<String> tags,
) => _withList(extra, tagsKey, uniqueTags(tags));

Map<String, dynamic> withBonds(
  Map<String, dynamic> extra,
  Iterable<String> bonds,
) => _withList(extra, bondsKey, {...bonds}.toList());

/// Whether a search for [query] means one of [tags]. "#" alone means any.
bool tagFits(String query, Iterable<String> tags) {
  final wanted = query.trim().toLowerCase();
  if (wanted.startsWith('#')) {
    return tags.any((e) => e.toLowerCase().startsWith(wanted.substring(1)));
  }
  return wanted.isNotEmpty && tags.any((e) => e.toLowerCase().contains(wanted));
}

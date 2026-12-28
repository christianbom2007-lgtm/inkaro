import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:butterfly_api/butterfly_api.dart';
import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart' show compute;

/// Puts two versions of a notebook together that both come from [base], for
/// the sync: page by page, and stroke by stroke where both wrote on the same
/// page. Nothing that one of them added is lost. Where both changed the same
/// thing in different ways, the page of the other device is put behind ours.
///
/// Null if the files cannot be compared that way. Then both are kept.
Future<Uint8List?> mergeNotes(
  String path,
  Uint8List base,
  Uint8List ours,
  Uint8List theirs,
) => path.toLowerCase().endsWith('.bfly')
    ? compute(_mergeAll, (base, ours, theirs))
    : Future.value();

Future<Uint8List?> _mergeAll((Uint8List, Uint8List, Uint8List) files) async {
  try {
    final notes = [
      for (final data in [files.$1, files.$2, files.$3]) _read(data),
    ];
    if (notes.contains(null)) return null;
    final merged = _merge(notes[0]!, notes[1]!, notes[2]!);
    if (merged == null) return null;
    // Packed like a note that is saved, so that unchanged pages stay the same.
    final result = BytesBuilder(copy: false);
    await merged.exportAsStream().forEach(result.add);
    return result.takeBytes();
  } catch (_) {
    return null;
  }
}

NoteData? _read(Uint8List data) {
  if (data.isEmpty ||
      data[0] != kArchiveSignature ||
      NoteFile(data).isEncrypted()) {
    return null;
  }
  // An older format gets new ids when it is read, different ones each time.
  final meta = SimpleNoteDisplay.fromData(data).getMetadata();
  return meta?.fileVersion == kFileVersion ? NoteData.fromData(data) : null;
}

const _same = ListEquality<int>(), _deep = DeepCollectionEquality();

/// Both changed the same thing.
class _Clash implements Exception {
  const _Clash();
}

class _Page {
  /// The name with its place in front, as in the file.
  final String id;
  final Uint8List data;
  _Page(this.id, this.data);

  String get name => NoteData.getPageNameFromRealName(id);
  int? get index => id.contains('.') ? int.tryParse(id.split('.').first) : null;

  /// Read as the app does, so that only real changes count.
  late final Map<String, dynamic> json = () {
    final raw = jsonDecode(utf8.decode(data)) as Map<String, dynamic>;
    for (final layer in raw['layers'] as List? ?? const []) {
      for (final element in layer['content'] as List? ?? const []) {
        // It would get another one each time.
        if ((element['id'] as String? ?? '').isEmpty) throw const _Clash();
      }
    }
    return jsonDecode(jsonEncode(DocumentPage.fromJson(raw).toJson()))
        as Map<String, dynamic>;
  }();

  late final Set<String> elements = () {
    try {
      return {
        for (final layer in json['layers'] as List)
          for (final element in layer['content'] as List)
            element['id'] as String,
      };
    } on _Clash {
      return <String>{};
    }
  }();

  bool isLike(_Page other) =>
      _same.equals(data, other.data) ||
      elements.isEmpty ||
      other.elements.isEmpty ||
      elements.any(other.elements.contains);
}

/// The pages of one side, and which of them were there in the base.
class _Side {
  final List<_Page> pages;

  /// Page of the base to page here. Missing: deleted here.
  final known = <_Page, _Page>{};
  late final List<_Page> added;

  _Side(this.pages, List<_Page> base) {
    final names = {for (final page in pages) page.name: page};
    final before = {for (final page in base) page.name};
    final free = {
      for (final page in pages)
        if (!before.contains(page.name)) page,
    };
    for (final page in base) {
      final now = names[page.name];
      if (now != null && now.isLike(page)) known[page] = now;
    }
    for (final page in base) {
      if (known.containsKey(page)) continue;
      // Renamed. It may even have given its name to another page.
      final now = free.firstWhereOrNull(
        (e) =>
            _same.equals(e.data, page.data) ||
            e.elements.any(page.elements.contains),
      );
      if (now == null) continue;
      known[page] = now;
      free.remove(now);
    }
    final old = known.values.toSet();
    added = [
      for (final page in pages)
        if (!old.contains(page)) page,
    ];
  }

  /// Whether the pages of the base are still in their order.
  bool get isInOrder =>
      known.values.map(pages.indexOf).isSorted((a, b) => a.compareTo(b));
}

List<_Page>? _pagesOf(NoteData note) {
  final pages = [
    for (final (_, id) in note.getPagesWithNames())
      _Page(id, note.getAsset('$kPagesArchiveDirectory/$id.json')!),
  ];
  // The name is all there is to tell pages apart.
  return pages.map((e) => e.name).toSet().length == pages.length ? pages : null;
}

const _otherDevice = ' (anderes Gerät)';

NoteData? _merge(NoteData base, NoteData ours, NoteData theirs) {
  final before = _pagesOf(base), oursNow = _pagesOf(ours);
  final theirsNow = _pagesOf(theirs);
  if (before == null || oursNow == null || theirsNow == null) return null;
  final left = _Side(oursNow, before), right = _Side(theirsNow, before);

  // What becomes of every page, by the page of either side that stands for it.
  final contents = Map<_Page, Uint8List>.identity();
  final names = Map<_Page, String>.identity();
  final behind = Map<_Page, _Page>.identity();
  final twin = Map<_Page, _Page>.identity();
  void put(_Page page, Uint8List data, [String? name]) {
    contents[page] = data;
    names[page] = name ?? page.name;
  }

  for (final page in before) {
    final a = left.known[page], b = right.known[page];
    if (a == null && b == null) continue;
    if (a == null || b == null) {
      // Deleted on one side. It only stays if the other one wrote on it.
      final rest = (a ?? b)!;
      if (!_same.equals(rest.data, page.data)) put(rest, rest.data);
      continue;
    }
    twin[b] = a;
    final name = a.name == page.name ? b.name : a.name;
    try {
      put(a, _mergePage(page, a, b), name);
    } on _Clash {
      final copy = right.added.firstWhereOrNull(
        (e) => e.name == '${b.name}$_otherDevice' && e.isLike(a),
      );
      if (copy != null) {
        // Both were kept before. That page is the one of this device.
        put(a, b.data, name);
        put(copy, a.data);
      } else {
        put(a, a.data, name);
        put(b, b.data, '${b.name}$_otherDevice');
        behind[b] = a;
        twin.remove(b);
      }
    }
  }
  for (final page in left.added) {
    put(page, page.data);
  }
  for (final page in right.added) {
    final same = left.added.firstWhereOrNull(
      (e) => _same.equals(e.data, page.data) && e.name == page.name,
    );
    same == null
        ? contents.containsKey(page)
              ? null
              : put(page, page.data)
        : twin[page] = same;
  }

  // The order of the side that changed it. The new pages of the other one go
  // behind the page they were behind there, or to the end if they were there.
  final fromRight = left.isInOrder && !right.isInOrder;
  final main = [
    for (final page in fromRight ? right.pages : left.pages) twin[page] ?? page,
  ];
  final order = [
    for (final page in main)
      if (contents.containsKey(page)) page,
  ];
  final others = [
    for (final page in fromRight ? left.pages : right.pages)
      if (contents.containsKey(twin[page] ?? page)) twin[page] ?? page,
  ];
  final end = others.lastIndexWhere(order.contains);
  _Page? last;
  for (final (index, page) in others.indexed) {
    if (!order.contains(page)) {
      final place = behind[page] ?? last;
      order.insert(
        place == null
            ? 0
            : index > end && !behind.containsKey(page)
            ? order.length
            : order.indexOf(place) + 1,
        page,
      );
    }
    last = page;
  }

  var result = ours.removeAssets([
    for (final page in left.pages) '$kPagesArchiveDirectory/${page.id}.json',
  ]);
  final taken = <String>{};
  // Our names stay, the editor may still be open with them.
  final given = Map<_Page, String>.identity();
  final all = names.values.toSet();
  for (final page in [
    ...order.where(left.pages.contains),
    ...order.whereNot(left.pages.contains),
  ]) {
    given[page] = _freeName(names[page]!, taken, all);
    taken.add(given[page]!);
  }
  var index = -1;
  for (final page in order) {
    index = max(index + 1, page.index ?? 0);
    result = result.setAsset(
      '$kPagesArchiveDirectory/$index.${given[page]}.json',
      contents[page]!,
    );
  }
  return _mergeRest(base, ours, theirs, result);
}

String _freeName(String name, Set<String> taken, Set<String> all) {
  if (!taken.contains(name)) return name;
  bool isFree(String name) => !taken.contains(name) && !all.contains(name);
  // Pages without a name of their own are simply counted.
  final counted = int.tryParse(name) != null;
  for (var i = counted ? 1 : 2; ; i++) {
    final next = counted ? '$i' : '$name $i';
    if (isFree(next)) return next;
  }
}

Uint8List _mergePage(_Page base, _Page ours, _Page theirs) {
  if (_same.equals(theirs.data, base.data)) return ours.data;
  if (_same.equals(ours.data, base.data)) return theirs.data;
  if (_same.equals(ours.data, theirs.data)) return ours.data;
  final merged = _mergeJson(base.json, ours.json, theirs.json, strict: true);
  return utf8.encode(jsonEncode(merged));
}

/// With [strict] it throws a [_Clash] where both changed the same, otherwise
/// ours wins.
Object? _mergeJson(
  Object? base,
  Object? ours,
  Object? theirs, {
  required bool strict,
}) {
  if (_deep.equals(ours, theirs) || _deep.equals(theirs, base)) return ours;
  if (_deep.equals(ours, base)) return theirs;
  if (ours is Map && theirs is Map) {
    final before = base is Map ? base : const {};
    final result = <String, dynamic>{};
    for (final key in {...ours.keys, ...theirs.keys}) {
      final hasOurs = ours.containsKey(key),
          hasTheirs = theirs.containsKey(key);
      if (hasOurs && hasTheirs) {
        result[key as String] = _mergeJson(
          before[key],
          ours[key],
          theirs[key],
          strict: strict,
        );
        continue;
      }
      // Removed on one side, if the other one did not change it.
      final rest = hasOurs ? ours[key] : theirs[key];
      if (before.containsKey(key) && _deep.equals(rest, before[key])) continue;
      result[key as String] = rest;
    }
    return result;
  }
  if (ours is List && theirs is List) {
    return _mergeList(
      base is List ? base : const [],
      ours,
      theirs,
      strict: strict,
    );
  }
  if (strict) throw const _Clash();
  return ours;
}

/// What tells the entries apart: the id, else the name, else everything.
Object _keyOf(Object? entry) => entry is Map
    ? entry['id'] ?? entry['name'] ?? jsonEncode(entry)
    : jsonEncode(entry);

List<Object?> _mergeList(
  List base,
  List ours,
  List theirs, {
  required bool strict,
}) {
  Map<Object, Object?> byKey(List list) {
    final result = {for (final entry in list) _keyOf(entry): entry};
    if (result.length != list.length) throw const _Clash();
    return result;
  }

  final Map<Object, Object?> before, a, b;
  try {
    (before, a, b) = (byKey(base), byKey(ours), byKey(theirs));
  } on _Clash {
    if (strict) rethrow;
    return ours;
  }
  bool changed(Object key, Map<Object, Object?> now) =>
      !before.containsKey(key) || !_deep.equals(before[key], now[key]);

  final result = <Object, Object?>{};
  for (final key in a.keys) {
    if (b.containsKey(key)) {
      final isLayer = a[key] is Map && (a[key] as Map)['content'] is List;
      if (!changed(key, b) || _deep.equals(a[key], b[key])) {
        result[key] = a[key];
      } else if (!changed(key, a)) {
        result[key] = b[key];
      } else if (isLayer || !strict) {
        result[key] = _mergeJson(before[key], a[key], b[key], strict: strict);
      } else {
        // A half of one stroke and a half of the other would be neither.
        throw const _Clash();
      }
    } else if (changed(key, a)) {
      result[key] = a[key];
    }
  }
  // New ones lie on top, as they would have been written afterwards.
  for (final key in b.keys) {
    if (!a.containsKey(key) && changed(key, b)) result[key] = b[key];
  }
  return result.values.toList();
}

/// Everything besides the pages. [result] already has what is ours.
NoteData? _mergeRest(
  NoteData base,
  NoteData ours,
  NoteData theirs,
  NoteData result,
) {
  Set<String> namesOf(NoteData note) => {
    for (final file in note.archive)
      if (file.isFile && !file.name.startsWith('$kPagesArchiveDirectory/'))
        file.name,
  };
  bool same(Uint8List? a, Uint8List? b) =>
      a == null || b == null ? a == b : _same.equals(a, b);
  final before = namesOf(base), a = namesOf(ours), b = namesOf(theirs);
  for (final name in {...a, ...b}) {
    if (name == kThumbnailArchiveFile && a.contains(name)) continue;
    final old = before.contains(name) ? base.getAsset(name) : null;
    final mine = a.contains(name) ? ours.getAsset(name) : null;
    final other = b.contains(name) ? theirs.getAsset(name) : null;
    if (same(mine, other)) continue;
    if (name == kMetaArchiveFile || name == kInfoArchiveFile) {
      final merged = _mergeJson(
        _jsonOf(old),
        _jsonOf(mine),
        _jsonOf(other),
        strict: false,
      );
      result = result.setAsset(name, utf8.encode(jsonEncode(merged)));
      continue;
    }
    // A picture may still be needed by a page of the other side.
    final isPicture = validAssetPaths.any((e) => name.startsWith('$e/'));
    if (mine == null) {
      if (isPicture || !same(old, other)) {
        result = result.setAsset(name, other!);
      }
    } else if (other == null) {
      if (!isPicture && same(old, mine)) result = result.removeAsset(name);
    } else if (same(old, mine)) {
      result = result.setAsset(name, other);
    } else if (!same(old, other)) {
      return null;
    }
  }
  return result;
}

Object? _jsonOf(Uint8List? data) =>
    data == null ? null : jsonDecode(utf8.decode(data));

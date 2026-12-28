import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:butterfly/cubits/transform.dart';
import 'package:butterfly/helpers/rect.dart';
import 'package:butterfly/models/paper.dart';
import 'package:butterfly/models/viewport.dart';
import 'package:butterfly/services/asset.dart';
import 'package:butterfly/services/note_export.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter/foundation.dart' show compute, listEquals;

/// What happened to something between two states of a notebook.
enum Change {
  added('dazu', '+'),
  removed('weg', '−'),
  changed('geändert', '~');

  final String label, sign;
  const Change(this.label, this.sign);
}

/// How one page differs. The numbers count through everything on the page,
/// layer by layer, as [DocumentPage.content] does.
class PageDifference {
  final String name;

  /// The ids of the page then and now, null where it did not exist.
  final String? before, after;
  final Map<int, Change> marksBefore, marksAfter;
  final bool paper, layers;

  const PageDifference({
    required this.name,
    this.before,
    this.after,
    this.marksBefore = const {},
    this.marksAfter = const {},
    this.paper = false,
    this.layers = false,
  });

  bool get isNew => before == null;
  bool get isGone => after == null;
  bool get isSame =>
      !isNew &&
      !isGone &&
      !paper &&
      !layers &&
      marksBefore.isEmpty &&
      marksAfter.isEmpty;

  int count(Change change) =>
      (change == Change.removed ? marksBefore : marksAfter).values
          .where((e) => e == change)
          .length;

  /// "3 dazu, 1 weg", or what else there is to say.
  String get summary {
    if (isNew) return 'Neue Seite';
    if (isGone) return 'Gibt es nicht mehr';
    if (isSame) return 'Unverändert';
    return [
      for (final change in Change.values)
        if (count(change) case final count when count > 0)
          '$count ${change.label}',
      if (paper) 'anderes Papier',
      if (layers) 'Ebenen anders eingestellt',
    ].join(', ');
  }
}

typedef Comparison = ({
  NoteData? before,
  NoteData? after,
  List<PageDifference> pages,
});

/// Compares two files away from the picture. A note is null if it cannot be
/// read without a password.
Future<Comparison> compareFiles(Uint8List before, Uint8List after) =>
    compute(_compareFiles, (before, after));

Comparison _compareFiles((Uint8List, Uint8List) files) {
  NoteData? load(Uint8List bytes) {
    final file = NoteFile(bytes);
    return file.isEncrypted() ? null : file.load();
  }

  final before = load(files.$1), after = load(files.$2);
  return (
    before: before,
    after: after,
    pages: before == null || after == null
        ? const []
        : compareNotes(before, after),
  );
}

/// All pages in their order of today, then those that are gone.
List<PageDifference> compareNotes(NoteData before, NoteData after) {
  // The id of a page changes when it is moved, its name does not.
  final old = {for (final (name, id) in before.getPagesWithNames()) name: id};
  final now = after.getPagesWithNames();
  final pairs = <String, String>{
    for (final (name, id) in now) id: ?old.remove(name),
  };
  // A page that only got another name is still the same page.
  for (final (_, id) in now) {
    if (pairs.containsKey(id)) continue;
    final raw = after.getRawPage(id);
    final same = old.entries
        .where((e) => listEquals(before.getRawPage(e.value), raw))
        .firstOrNull;
    if (same == null) continue;
    pairs[id] = same.value;
    old.remove(same.key);
  }
  return [
    for (final (name, id) in now)
      if (pairs[id] case final was?)
        _comparePage(
          name,
          was,
          id,
          before.getRawPage(was),
          after.getRawPage(id),
        )
      else
        PageDifference(name: name, after: id),
    for (final MapEntry(key: name, value: id) in old.entries)
      PageDifference(name: name, before: id),
  ];
}

Map<String, dynamic> _json(Uint8List? raw) => raw == null
    ? const {}
    : jsonDecode(utf8.decode(raw)) as Map<String, dynamic>;

List<Map<String, dynamic>> _layers(Map<String, dynamic> page) => [
  for (final layer in page['layers'] as List? ?? const [])
    layer as Map<String, dynamic>,
];

/// How the layers look apart from what is on them.
String _layerLook(Map<String, dynamic> page) => jsonEncode([
  for (final layer in _layers(page))
    if ((layer['content'] as List? ?? const []).isNotEmpty)
      [
        layer['opacity'] ?? 1,
        layer['blend'] ?? 'normal',
        layer['masked'] ?? false,
      ],
]);

PageDifference _comparePage(
  String name,
  String before,
  String after,
  Uint8List? rawBefore,
  Uint8List? rawAfter,
) {
  if (listEquals(rawBefore, rawAfter)) {
    return PageDifference(name: name, before: before, after: after);
  }
  final pageBefore = _json(rawBefore), pageAfter = _json(rawAfter);
  List<Map<String, dynamic>> content(Map<String, dynamic> page) => [
    for (final layer in _layers(page))
      for (final element in layer['content'] as List? ?? const [])
        element as Map<String, dynamic>,
  ];
  final old = content(pageBefore), now = content(pageAfter);
  final marksBefore = <int, Change>{}, marksAfter = <int, Change>{};

  // Whatever looks the same is the same, even if it got another id.
  String look(Map<String, dynamic> element) =>
      jsonEncode({...element}..remove('id'));
  final byLook = <String, List<int>>{};
  final looksBefore = [for (final element in old) look(element)];
  for (final (index, text) in looksBefore.indexed) {
    (byLook[text] ??= []).add(index);
  }
  final left = {for (var i = 0; i < old.length; i++) i};
  final open = <int>[];
  for (final (index, element) in now.indexed) {
    final same = byLook[look(element)];
    if (same == null || same.isEmpty) {
      open.add(index);
    } else {
      // The one with the same id first, or a copy would take its place.
      final id = element['id'];
      final at = max(0, same.indexWhere((e) => old[e]['id'] == id));
      left.remove(same.removeAt(at));
    }
  }
  final byId = <Object, int>{
    for (final index in left)
      if (old[index]['id'] case final Object id) id: index,
  };
  for (final index in open) {
    final was = byId.remove(now[index]['id']);
    if (was == null) {
      marksAfter[index] = Change.added;
    } else {
      left.remove(was);
      marksBefore[was] = marksAfter[index] = Change.changed;
    }
  }
  for (final index in left) {
    marksBefore[index] = Change.removed;
  }
  return PageDifference(
    name: name,
    before: before,
    after: after,
    marksBefore: marksBefore,
    marksAfter: marksAfter,
    paper:
        jsonEncode(pageBefore['backgrounds'] ?? const []) !=
        jsonEncode(pageAfter['backgrounds'] ?? const []),
    layers: _layerLook(pageBefore) != _layerLook(pageAfter),
  );
}

/// A page as a picture, with frames around what is different.
class ComparedPicture {
  final ui.Image image;

  /// In shares of the picture, so that they fit at every size.
  final List<(Change, ui.Rect)> frames;
  const ComparedPicture(this.image, this.frames);
}

/// Both states of a page. A whiteboard shows the same part of it twice.
Future<(ComparedPicture?, ComparedPicture?)> drawDifference(
  NoteData before,
  NoteData after,
  PageDifference difference, {
  double longest = 1200,
}) async {
  final old = await _measure(before, difference.before);
  final now = await _measure(after, difference.after);
  ui.Rect? part;
  if ((old == null || old.sheet == null) &&
      (now == null || now.sheet == null)) {
    part = [
      ...?old?.rects.nonNulls,
      ...?now?.rects.nonNulls,
    ].expandRects()?.inflate(40);
  }
  final first = await _draw(before, old, difference.marksBefore, part, longest);
  try {
    return (
      first,
      await _draw(after, now, difference.marksAfter, part, longest),
    );
  } catch (_) {
    first?.image.dispose();
    rethrow;
  }
}

typedef _Measured = ({DocumentPage page, ui.Rect? sheet, List<ui.Rect?> rects});

/// Where everything lies on the page.
Future<_Measured?> _measure(NoteData note, String? id) async {
  final page = id == null ? null : note.getPage(id);
  if (page == null) return null;
  final assets = AssetService(), transform = TransformCubit(1);
  CameraViewport? viewport;
  try {
    viewport = await CameraViewport.build(transform, note, assets, page);
    return (
      page: page,
      // As [drawPage] decides it.
      sheet: isPaper(page.backgrounds) || page.areas.length == 1
          ? page.areas.firstOrNull?.rect
          : null,
      rects: [
        for (final renderer in viewport.unbakedElements) renderer.expandedRect,
      ],
    );
  } finally {
    for (final renderer in [
      ...?viewport?.backgrounds,
      ...?viewport?.unbakedElements,
    ]) {
      renderer.dispose();
    }
    viewport?.disposeImages();
    await transform.close();
    await assets.dispose();
  }
}

Future<ComparedPicture?> _draw(
  NoteData note,
  _Measured? measured,
  Map<int, Change> marks,
  ui.Rect? part,
  double longest,
) async {
  if (measured == null) return null;
  late ui.Rect shown;
  final image = await drawPage(
    note,
    measured.page,
    part: part,
    scaleFor: (bounds) {
      shown = bounds;
      return min(2, longest / bounds.longestSide);
    },
  );
  return ComparedPicture(image, [
    for (final change in Change.values)
      for (final rect in mergeNear([
        for (final MapEntry(key: index, value: what) in marks.entries)
          if (what == change && index < measured.rects.length)
            ?measured.rects[index],
      ], 10))
        if (rect.overlaps(shown))
          (
            change,
            ui.Rect.fromLTRB(
              (rect.left - shown.left) / shown.width,
              (rect.top - shown.top) / shown.height,
              (rect.right - shown.left) / shown.width,
              (rect.bottom - shown.top) / shown.height,
            ),
          ),
  ]);
}

/// Joins what lies closer together than twice [gap], so that a written word
/// gets one frame and not one around every stroke.
List<ui.Rect> mergeNear(Iterable<ui.Rect> rects, double gap) {
  final result = <ui.Rect>[];
  for (final rect in rects) {
    var joined = rect.inflate(gap);
    // A frame that grew may touch others now.
    for (var i = 0; i < result.length;) {
      if (result[i].overlaps(joined)) {
        joined = joined.expandToInclude(result.removeAt(i));
        i = 0;
      } else {
        i++;
      }
    }
    result.add(joined);
  }
  return result;
}

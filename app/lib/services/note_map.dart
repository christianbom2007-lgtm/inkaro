import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:butterfly/services/tags.dart';
import 'package:butterfly/services/terms.dart';
import 'package:butterfly/views/note_links.dart';
import 'package:butterfly_api/butterfly_api.dart';

/// A note as it stands in the sky.
class const NoteStar({
  required final String path,
  final int pages = 1,
  final List<String> links = const [],

  /// Connections that were drawn on the map and stand on no page.
  final List<String> bonds = const [],

  /// The ones of the notebook come first, then those typed on its pages.
  final List<String> tags = const [],

  /// How many of [tags] belong to the notebook itself.
  final int ownTags = 0,

  /// Terms that are explained in it.
  final List<String> terms = const [],

  /// What it is about, as far as something was typed.
  final Set<String> words = const {},
  final DateTime? created,
}) {
  String get name => path.split('/').last.replaceFirst(RegExp(r'\.bfly$'), '');
  String get folder =>
      path.contains('/') ? path.substring(0, path.lastIndexOf('/')) : '';

  /// The outermost folder. All notes in it form one galaxy.
  String get galaxy => folder.split('/').first;
}

RegExp _value(String key) => RegExp('"$key"\\s*:\\s*("(?:[^"\\\\]|\\\\.)*")');
final _link = _value(noteLinkKey), _text = _value('text');
final _word = RegExp(r'\p{L}{5,}', unicode: true);

/// Words that say nothing about a subject.
const _common = {
  'aber', 'alles', 'andere', 'anderen', 'beide', 'beiden', 'beispiel',
  'bereits', 'besonders', 'damit', 'danach', 'dabei', 'daher', 'dafür',
  'dadurch', 'daraus', 'davon', 'dazu', 'denen', 'deren', 'dessen', 'diese',
  'diesem', 'diesen', 'dieser', 'dieses', 'durch', 'einem', 'einen', 'einer',
  'eines', 'einfach', 'etwas', 'folgende', 'folgenden', 'ganze', 'gegen',
  'genau', 'gibt', 'haben', 'heißt', 'hinter', 'immer', 'jeder', 'jedes',
  'jedoch', 'kann', 'keine', 'keinen', 'können', 'liegt', 'machen', 'mehrere',
  'meist', 'müssen', 'nicht', 'nichts', 'notiz', 'notizen', 'oder', 'ohne',
  'seite', 'seiten', 'sehr', 'seine', 'seiner', 'sowie', 'sollte', 'über',
  'unter', 'viele', 'warum', 'weitere', 'welche', 'welcher', 'wenig', 'wenn',
  'werden', 'wichtig', 'wieder', 'wird', 'wurde', 'wurden', 'zwischen',
  'zuerst', 'about', 'after', 'other', 'their', 'there', 'these', 'thing',
  'those', 'which', 'would', 'where', 'could', 'should', //
};

/// The words of [text] that may name a subject.
Iterable<String> wordsIn(String text) => _word
    .allMatches(text.toLowerCase())
    .map((e) => e.group(0)!)
    .where((e) => !_common.contains(e));

/// Looks for links without decoding the strokes, which are nearly all there is
/// in a note.
NoteStar readStar((String, Uint8List) input) {
  final (path, bytes) = input;
  final file = NoteFile(bytes);
  final note = file.isEncrypted() ? null : file.load();
  if (note == null) return NoteStar(path: path);
  final pages = note.getPages(true), links = <String>{};
  final typed = <String>[], count = <String, int>{};
  for (final page in pages) {
    final raw = note.getRawPage(page);
    if (raw == null) continue;
    final content = utf8.decode(raw, allowMalformed: true);
    for (final match in _link.allMatches(content)) {
      if (jsonDecode(match.group(1)!) case final String target) {
        links.add(target);
      }
    }
    for (final match in _text.allMatches(content)) {
      final String text;
      try {
        text = jsonDecode(match.group(1)!) as String;
      } on FormatException {
        continue;
      }
      typed.addAll(typedTags(text));
      for (final word in wordsIn(text)) {
        count[word] = (count[word] ?? 0) + 1;
      }
    }
  }
  final extra = note.getInfo()?.extra ?? const <String, dynamic>{};
  final own = tagsIn(extra);
  final often = count.keys.toList()
    ..sort((a, b) {
      final more = count[b]!.compareTo(count[a]!);
      return more == 0 ? a.compareTo(b) : more;
    });
  return NoteStar(
    path: path,
    pages: pages.length,
    links: links.toList(),
    bonds: bondsIn(extra),
    tags: uniqueTags([...own, ...typed]),
    ownTags: own.length,
    terms: {for (final e in termsIn(note, path).meanings) e.term}.toList(),
    words: often.take(120).toSet(),
    created: note.getMetadata()?.createdAt?.toLocal(),
  );
}

/// Where the stars stand, and which of them are connected.
class const Sky({
  required final List<NoteStar> stars,
  required final List<Point<double>> places,
  required final List<(int, int)> lines,

  /// Those of [lines] that were drawn on the map.
  final Set<(int, int)> bonds = const {},
  required final double width,
  required final double height,
}) {
  Iterable<int> neighbours(int index) => lines
      .where((e) => e.$1 == index || e.$2 == index)
      .map((e) => e.$1 == index ? e.$2 : e.$1);
}

({Set<(int, int)> lines, Set<(int, int)> bonds}) _linesOf(
  List<NoteStar> stars,
) {
  final paths = [for (final star in stars) star.path];
  final places = {for (final (index, path) in paths.indexed) path: index};
  final written = <(int, int)>{}, drawn = <(int, int)>{};
  for (final (index, star) in stars.indexed) {
    for (final (targets, into) in [
      (star.links, written),
      (star.bonds, drawn),
    ]) {
      for (final link in targets) {
        final other = places[resolveNoteLink(link, paths)];
        if (other == null || other == index) continue;
        into.add((min(index, other), max(index, other)));
      }
    }
  }
  return (lines: {...written, ...drawn}, bonds: drawn.difference(written));
}

/// The same places with what is known about the notes by now, or null if there
/// are others than before. Nothing jumps because of a new line.
Sky? renewSky(Sky old, List<NoteStar> all) {
  if (all.length != old.stars.length) return null;
  final stars = [...all]..sort((a, b) => a.path.compareTo(b.path));
  for (final (index, star) in stars.indexed) {
    if (star.path != old.stars[index].path) return null;
  }
  final (:lines, :bonds) = _linesOf(stars);
  return Sky(
    stars: stars,
    places: old.places,
    lines: lines.toList(),
    bonds: bonds,
    width: old.width,
    height: old.height,
  );
}

/// Two notes that may belong together, and why.
class const Suggestion({
  required final int a,
  required final int b,
  required final String reason,
  required final double score,
});

/// Names a pair of notes in any order.
String pairOf(String a, String b) => a.compareTo(b) < 0 ? '$a|$b' : '$b|$a';

/// Notes without a line between them that have something in common. The best
/// come first. [refused] are pairs that nobody wants to see again.
List<Suggestion> suggestLines(
  Sky sky, {
  Set<String> refused = const {},
  int most = 8,
}) {
  final stars = sky.stars, count = stars.length;
  final tags = <String, List<int>>{}, words = <String, List<int>>{};
  final all = [
    for (final star in stars) {...star.words, ...wordsIn(star.name)},
  ];
  for (final (index, star) in stars.indexed) {
    for (final tag in star.tags) {
      (tags[tag.toLowerCase()] ??= []).add(index);
    }
    for (final word in all[index]) {
      (words[word] ??= []).add(index);
    }
  }
  final sharedTags = <(int, int), List<String>>{};
  final sharedWords = <(int, int), List<String>>{};
  void collect(
    Map<String, List<int>> from,
    Map<(int, int), List<String>> into,
    int limit,
  ) {
    for (final MapEntry(key: name, value: members) in from.entries) {
      // What nearly everything has in common connects nothing.
      if (members.length < 2 || members.length > limit) continue;
      for (final (i, a) in members.indexed) {
        for (final b in members.skip(i + 1)) {
          (into[(a, b)] ??= []).add(name);
        }
      }
    }
  }

  collect(tags, sharedTags, max(3, count ~/ 3));
  collect(words, sharedWords, max(2, min(12, count ~/ 5)));
  final lines = sky.lines.toSet();
  final found = <Suggestion>[];
  for (final pair in {...sharedTags.keys, ...sharedWords.keys}) {
    final (a, b) = pair;
    if (lines.contains(pair) ||
        refused.contains(pairOf(stars[a].path, stars[b].path))) {
      continue;
    }
    final same = sharedTags[pair] ?? const <String>[];
    final common = (sharedWords[pair] ?? const <String>[]).toList()
      ..sort((x, y) => words[x]!.length.compareTo(words[y]!.length));
    // One of them writes about what the other one is called.
    final named = [
      for (final (from, to) in [(a, b), (b, a)])
        if (wordsIn(stars[to].name).any(stars[from].words.contains)) (from, to),
    ].firstOrNull;
    if (same.isEmpty && named == null && common.length < 3) continue;
    found.add(
      Suggestion(
        a: a,
        b: b,
        score:
            same.length * 3 +
            (named == null ? 0 : 4) +
            min(4, common.length * .5),
        reason: named != null
            ? '„${stars[named.$2].name}“ kommt in „${stars[named.$1].name}“ vor'
            : same.isNotEmpty
            ? 'Beide tragen ${same.take(2).map((e) => '#$e').join(' und ')}'
            : 'Gemeinsame Wörter: ${common.take(3).join(', ')}',
      ),
    );
  }
  found.sort((x, y) {
    final better = y.score.compareTo(x.score);
    return better != 0
        ? better
        : x.a != y.a
        ? x.a.compareTo(y.a)
        : x.b.compareTo(y.b);
  });
  // One note must not fill the whole list.
  final often = <int, int>{}, result = <Suggestion>[];
  for (final entry in found) {
    if (result.length == most) break;
    if ((often[entry.a] ?? 0) == 3 || (often[entry.b] ?? 0) == 3) continue;
    often.update(entry.a, (e) => e + 1, ifAbsent: () => 1);
    often.update(entry.b, (e) => e + 1, ifAbsent: () => 1);
    result.add(entry);
  }
  return result;
}

const _apart = 150.0;

/// Connected notes come close to each other, notes of a folder form a group.
/// The same notes always give the same sky.
Sky arrangeSky(List<NoteStar> all) {
  final stars = [...all]..sort((a, b) => a.path.compareTo(b.path));
  final (:lines, :bonds) = _linesOf(stars);
  final galaxies = <String, List<int>>{};
  for (final (index, star) in stars.indexed) {
    (galaxies[star.galaxy] ??= []).add(index);
  }
  final places = List.filled(stars.length, const Point(0.0, 0.0));
  final groups = <_Galaxy>[];
  final home = <int, int>{};
  for (final members in galaxies.values) {
    final inside = _arrangeGalaxy(stars, members, lines);
    for (final (i, index) in members.indexed) {
      places[index] = inside[i];
      home[index] = groups.length;
    }
    groups.add(
      _Galaxy(
        members,
        inside.map((e) => e.magnitude).fold(0.0, max) + _apart * .75,
      ),
    );
  }
  _arrangeGalaxies(groups, {
    for (final (a, b) in lines)
      if (home[a] != home[b]) (home[a]!, home[b]!),
  });
  for (final group in groups) {
    for (final index in group.members) {
      places[index] += group.center;
    }
  }
  // The whole glow is in the picture, not only the stars.
  double end(double Function(_Galaxy) of, double Function(double, double) by) =>
      groups.isEmpty ? 0 : groups.map(of).reduce(by);
  const edge = 10.0;
  final left = end((e) => e.center.x - e.radius, min) - edge;
  final top = end((e) => e.center.y - e.radius, min) - edge;
  return Sky(
    stars: stars,
    lines: lines.toList(),
    bonds: bonds,
    places: [for (final place in places) Point(place.x - left, place.y - top)],
    width: end((e) => e.center.x + e.radius, max) - left + edge,
    height: end((e) => e.center.y + e.radius, max) - top + edge,
  );
}

class _Galaxy {
  final List<int> members;
  final double radius;
  Point<double> center = const Point(0, 0);
  _Galaxy(this.members, this.radius);
}

/// Side by side without a gap, the largest in the middle. Those with lines
/// between them become neighbours. The sky gets wider than high, as screens
/// are.
void _arrangeGalaxies(List<_Galaxy> all, Set<(int, int)> lines) {
  final order = [for (var i = 0; i < all.length; i++) i]
    ..sort((a, b) {
      final larger = all[b].radius.compareTo(all[a].radius);
      return larger == 0 ? a.compareTo(b) : larger;
    });
  final placed = <int>[];
  for (final index in order) {
    final galaxy = all[index];
    var best = double.infinity;
    for (final other in placed) {
      final reach = all[other].radius + galaxy.radius;
      for (var step = 0; step < 48; step++) {
        final angle = step * pi / 24;
        final at =
            all[other].center + Point(cos(angle) * reach, sin(angle) * reach);
        if (placed.any(
          (e) =>
              at.distanceTo(all[e].center) <
              all[e].radius + galaxy.radius - 1e-6,
        )) {
          continue;
        }
        var cost = sqrt(at.x * at.x + 2.6 * at.y * at.y);
        for (final near in placed) {
          if (lines.contains((index, near)) || lines.contains((near, index))) {
            cost += at.distanceTo(all[near].center) * .8;
          }
        }
        if (cost < best - 1e-6) {
          best = cost;
          galaxy.center = at;
        }
      }
    }
    placed.add(index);
  }
}

/// The places of [members] around their common middle.
List<Point<double>> _arrangeGalaxy(
  List<NoteStar> stars,
  List<int> members,
  Set<(int, int)> allLines,
) {
  final count = members.length;
  final own = {for (final (i, index) in members.indexed) index: i};
  final lines = [
    for (final (a, b) in allLines)
      if (own[a] != null && own[b] != null) (own[a]!, own[b]!),
  ];
  final folders = <String, List<int>>{};
  for (final (i, index) in members.indexed) {
    (folders[stars[index].folder] ??= []).add(i);
  }
  final x = Float64List(count), y = Float64List(count);
  for (var i = 0; i < count; i++) {
    final far = _apart * sqrt(i) * .9;
    x[i] = cos(i * 2.39996) * far;
    y[i] = sin(i * 2.39996) * far;
  }
  final steps = count > 250 ? 90 : 220;
  for (var step = 0; step < steps; step++) {
    final heat = _apart * .5 * (1 - step / steps);
    final dx = Float64List(count), dy = Float64List(count);
    for (var a = 0; a < count; a++) {
      for (var b = a + 1; b < count; b++) {
        var ox = x[a] - x[b], oy = y[a] - y[b];
        if (ox == 0 && oy == 0) (ox, oy) = (.1 * (a + 1), .1);
        final push = _apart * _apart / (ox * ox + oy * oy);
        dx[a] += ox * push;
        dy[a] += oy * push;
        dx[b] -= ox * push;
        dy[b] -= oy * push;
      }
    }
    void pull(int a, double tx, double ty, double force) {
      dx[a] += (tx - x[a]) * force;
      dy[a] += (ty - y[a]) * force;
    }

    for (final (a, b) in lines) {
      pull(a, x[b], y[b], .55);
      pull(b, x[a], y[a], .55);
    }
    if (folders.length > 1) {
      for (final folder in folders.values) {
        var sx = 0.0, sy = 0.0;
        for (final i in folder) {
          sx += x[i];
          sy += y[i];
        }
        for (final i in folder) {
          pull(i, sx / folder.length, sy / folder.length, .28);
        }
      }
    }
    for (var i = 0; i < count; i++) {
      pull(i, 0, 0, .3);
      final length = sqrt(dx[i] * dx[i] + dy[i] * dy[i]);
      if (length == 0) continue;
      final move = min(length, heat) / length;
      x[i] += dx[i] * move;
      y[i] += dy[i] * move;
    }
  }
  final mx = x.fold(0.0, (a, b) => a + b) / count;
  final my = y.fold(0.0, (a, b) => a + b) / count;
  return [for (var i = 0; i < count; i++) Point(x[i] - mx, y[i] - my)];
}

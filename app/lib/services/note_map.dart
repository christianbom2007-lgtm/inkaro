import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:butterfly/views/note_links.dart';
import 'package:butterfly_api/butterfly_api.dart';

/// A note as it stands in the sky.
class const NoteStar({
  required final String path,
  final int pages = 1,
  final List<String> links = const [],
}) {
  String get name => path.split('/').last.replaceFirst(RegExp(r'\.bfly$'), '');
  String get folder =>
      path.contains('/') ? path.substring(0, path.lastIndexOf('/')) : '';
}

final _link = RegExp('"$noteLinkKey"\\s*:\\s*("(?:[^"\\\\]|\\\\.)*")');

/// Looks for links without decoding the strokes, which are nearly all there is
/// in a note.
NoteStar readStar((String, Uint8List) input) {
  final (path, bytes) = input;
  final file = NoteFile(bytes);
  final note = file.isEncrypted() ? null : file.load();
  if (note == null) return NoteStar(path: path);
  final pages = note.getPages(true), links = <String>{};
  for (final page in pages) {
    final raw = note.getRawPage(page);
    if (raw == null) continue;
    for (final match in _link.allMatches(
      utf8.decode(raw, allowMalformed: true),
    )) {
      if (jsonDecode(match.group(1)!) case final String target) {
        links.add(target);
      }
    }
  }
  return NoteStar(path: path, pages: pages.length, links: links.toList());
}

/// Where the stars stand, and which of them are connected.
class const Sky({
  required final List<NoteStar> stars,
  required final List<Point<double>> places,
  required final List<(int, int)> lines,
  required final double width,
  required final double height,
}) {
  Iterable<int> neighbours(int index) => lines
      .where((e) => e.$1 == index || e.$2 == index)
      .map((e) => e.$1 == index ? e.$2 : e.$1);
}

/// Connected notes come close to each other, notes of a folder form a group.
/// The same notes always give the same sky.
Sky arrangeSky(List<NoteStar> all) {
  final stars = [...all]..sort((a, b) => a.path.compareTo(b.path));
  final paths = [for (final star in stars) star.path];
  final lines = <(int, int)>{};
  for (final (index, star) in stars.indexed) {
    for (final link in star.links) {
      final target = resolveNoteLink(link, paths);
      final other = target == null ? -1 : paths.indexOf(target);
      if (other >= 0 && other != index) {
        lines.add((min(index, other), max(index, other)));
      }
    }
  }
  const apart = 150.0;
  final count = stars.length;
  final x = Float64List(count), y = Float64List(count);
  final folders = {for (final star in stars) star.folder}.toList();
  for (var i = 0; i < count; i++) {
    // Folders start around the middle, their notes around the folder.
    final folder = folders.indexOf(stars[i].folder);
    final far = apart * sqrt(folder) * 1.6;
    x[i] = cos(folder * 2.39996) * far + cos(i * 2.39996) * apart * sqrt(i % 9);
    y[i] = sin(folder * 2.39996) * far + sin(i * 2.39996) * apart * sqrt(i % 9);
  }
  final steps = count > 250 ? 90 : 220;
  for (var step = 0; step < steps; step++) {
    final heat = apart * .5 * (1 - step / steps);
    final dx = Float64List(count), dy = Float64List(count);
    for (var a = 0; a < count; a++) {
      for (var b = a + 1; b < count; b++) {
        var ox = x[a] - x[b], oy = y[a] - y[b];
        if (ox == 0 && oy == 0) (ox, oy) = (.1 * (a + 1), .1);
        final square = ox * ox + oy * oy;
        final push = apart * apart / square;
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
    for (final folder in folders) {
      var sx = 0.0, sy = 0.0, members = 0;
      for (var i = 0; i < count; i++) {
        if (stars[i].folder != folder) continue;
        sx += x[i];
        sy += y[i];
        members++;
      }
      for (var i = 0; i < count; i++) {
        if (stars[i].folder == folder) {
          pull(i, sx / members, sy / members, .28);
        }
      }
    }
    for (var i = 0; i < count; i++) {
      pull(i, 0, 0, .03);
      final length = sqrt(dx[i] * dx[i] + dy[i] * dy[i]);
      if (length == 0) continue;
      final move = min(length, heat) / length;
      x[i] += dx[i] * move;
      y[i] += dy[i] * move;
    }
  }
  const edge = 120.0;
  final left = count == 0 ? 0 : x.reduce(min),
      top = count == 0 ? 0 : y.reduce(min);
  return Sky(
    stars: stars,
    lines: lines.toList(),
    places: [
      for (var i = 0; i < count; i++)
        Point(x[i] - left + edge, y[i] - top + edge),
    ],
    width: (count == 0 ? 0 : x.reduce(max) - left) + 2 * edge,
    height: (count == 0 ? 0 : y.reduce(max) - top) + 2 * edge,
  );
}

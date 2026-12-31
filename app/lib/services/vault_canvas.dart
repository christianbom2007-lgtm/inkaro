import 'dart:convert';
import 'dart:math';
import 'dart:ui';

import 'package:butterfly/services/note_map.dart';
import 'package:crypto/crypto.dart';

const _width = 380.0, _height = 280.0, _gap = 60.0;

/// The map keeps its stars 150 apart. The cards of a canvas need more room.
const _stretch = 2.8;

String _id(String kind, String name) =>
    'inkaro-$kind-${md5.convert(utf8.encode(name)).toString().substring(0, 12)}';

String _pair(String a, String b) => a.compareTo(b) < 0 ? '$a|$b' : '$b|$a';

Rect _rectOf(Map node) {
  double number(String key, double other) => switch (node[key]) {
    final num value => value.toDouble(),
    _ => other,
  };
  return Rect.fromLTWH(
    number('x', 0),
    number('y', 0),
    number('width', _width),
    number('height', _height),
  );
}

Map<String, int> _toJson(Rect rect) => {
  'x': rect.left.round(),
  'y': rect.top.round(),
  'width': rect.width.round(),
  'height': rect.height.round(),
};

List<Map<String, dynamic>> _entries(Object? list) => [
  if (list is List)
    for (final entry in list)
      if (entry is Map) {...entry.cast<String, dynamic>()},
];

/// The map of all notebooks as a canvas for Obsidian (JSON Canvas 1.0).
///
/// Whatever the person did with an [old] one stays: moved, coloured and own
/// cards, and also that something was deleted. [placed] remembers what the app
/// has put there before, and is returned renewed. [moved] are notebooks that
/// got another name.
({Map<String, dynamic> canvas, Set<String> placed}) renewCanvas(
  Map<String, dynamic>? old,
  Sky sky, {
  required String Function(String path) fileOf,
  Set<String> placed = const {},
  Map<String, String> moved = const {},
}) {
  if (old == null) placed = const {};
  final renamed = {
    for (final MapEntry(:key, :value) in moved.entries)
      fileOf(key): fileOf(value),
  };
  String follow(String entry) {
    final files = [for (final e in entry.split('|')) renamed[e] ?? e];
    return files.length == 2 ? _pair(files[0], files[1]) : files.join('|');
  }

  final before = {for (final entry in placed) follow(entry)};
  final after = <String>{};
  final files = [for (final star in sky.stars) fileOf(star.path)];
  final wanted = files.toSet();

  final nodes = _entries(old?['nodes']);
  for (final node in nodes) {
    if (renamed[node['file']] case final file?) node['file'] = file;
  }
  nodes.removeWhere(
    (e) => before.contains(e['file']) && !wanted.contains(e['file']),
  );
  final byFile = <String, Map<String, dynamic>>{
    for (final node in nodes)
      if (node['file'] case final String file) file: node,
  };
  final ids = {for (final node in nodes) node['id']};

  Offset spot(int index) =>
      Offset(sky.places[index].x, sky.places[index].y) * _stretch;

  final galaxies = <String, List<int>>{};
  for (final (index, star) in sky.stars.indexed) {
    (galaxies[star.galaxy] ??= []).add(index);
  }
  final groups = <Map<String, dynamic>>[];
  final groupIds = <String>{};
  for (final (number, MapEntry(key: name, value: members))
      in galaxies.entries.indexed) {
    final there = [
      for (final index in members)
        if (byFile[files[index]] case final node?)
          _rectOf(node).topLeft - spot(index),
    ];
    final others = nodes.map(_rectOf);
    // New cards join the others of their folder, wherever those are now.
    final Offset shift;
    if (there.isNotEmpty) {
      shift = there.reduce((a, b) => a + b) / there.length.toDouble();
    } else if (old == null || others.isEmpty) {
      shift = Offset.zero;
    } else {
      shift = Offset(
        others.map((e) => e.right).reduce(max) +
            4 * _gap -
            members.map((e) => spot(e).dx).reduce(min),
        0,
      );
    }
    final added = <Rect>[];
    for (final index in members) {
      final file = files[index];
      after.add(file);
      if (byFile.containsKey(file) || before.contains(file)) continue;
      var rect = spot(index) + shift & const Size(_width, _height);
      while (nodes.any(
        (e) =>
            e['type'] != 'group' && _rectOf(e).inflate(_gap / 2).overlaps(rect),
      )) {
        rect = rect.translate(0, _gap);
      }
      var id = _id('n', file);
      while (!ids.add(id)) {
        id = '$id-2';
      }
      final node = {
        'id': id,
        'type': 'file',
        'file': file,
        ..._toJson(rect),
        'color': '${number % 6 + 1}',
      };
      nodes.add(node);
      byFile[file] = node;
      added.add(rect);
    }
    if (name.isEmpty) continue;
    final id = _id('g', name);
    groupIds.add(id);
    after.add(id);
    final group = nodes.where((e) => e['id'] == id).firstOrNull;
    if (group != null) {
      if (added.isNotEmpty) {
        group.addAll(
          _toJson(
            added
                .map((e) => e.inflate(_gap))
                .fold(_rectOf(group), (a, b) => a.expandToInclude(b)),
          ),
        );
      }
    } else if (!before.contains(id) && added.isNotEmpty) {
      groups.add({
        'id': id,
        'type': 'group',
        'label': name,
        ..._toJson(
          members
              .map((e) => byFile[files[e]])
              .nonNulls
              .map((e) => _rectOf(e).inflate(_gap))
              .reduce((a, b) => a.expandToInclude(b)),
        ),
        'color': '${number % 6 + 1}',
      });
    }
  }
  nodes.removeWhere(
    (e) => before.contains(e['id']) && !groupIds.contains(e['id']),
  );
  // Groups lie below the cards.
  nodes.insertAll(0, groups);

  final fileOfId = {
    for (final MapEntry(:key, :value) in byFile.entries) '${value['id']}': key,
  };
  final lines = {
    for (final (a, b) in sky.lines) _pair(files[a], files[b]): (a, b),
  };
  final all = {for (final node in nodes) node['id']};
  String? ends(Map edge) {
    final a = fileOfId['${edge['fromNode']}'];
    final b = fileOfId['${edge['toNode']}'];
    return a == null || b == null ? null : _pair(a, b);
  }

  final edges = _entries(old?['edges'])
    ..removeWhere(
      (e) =>
          !all.contains(e['fromNode']) ||
          !all.contains(e['toNode']) ||
          // Only what the app has drawn itself goes with its link.
          '${e['id']}'.startsWith('inkaro-') && !lines.containsKey(ends(e)),
    );
  final drawn = {for (final edge in edges) ends(edge)};
  for (final MapEntry(key: pair, value: (a, b)) in lines.entries) {
    after.add(pair);
    final from = byFile[files[a]], to = byFile[files[b]];
    if (from == null || to == null) continue;
    if (drawn.contains(pair) || before.contains(pair)) continue;
    edges.add({
      'id': _id('e', pair),
      'fromNode': from['id'],
      'toNode': to['id'],
      'toEnd': 'none',
    });
  }
  return (canvas: {...?old, 'nodes': nodes, 'edges': edges}, placed: after);
}

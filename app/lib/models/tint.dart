import 'dart:math';

import 'package:flutter/painting.dart';

/// Everything that has a colour of its own.
enum Part {
  ground('Hintergrund', 'Startseite und alles hinter dem Blatt'),
  panel('Fenster', 'Karten, Menüs und Listen'),
  ink('Text', 'Schrift und Symbole der Oberfläche'),
  accent('Akzent', 'Wichtige Knöpfe und was gewählt ist'),
  line('Linien', 'Rahmen und Trennlinien'),
  bar('Leiste', 'Die Fläche hinter den Knöpfen'),
  symbol('Symbole', 'Knöpfe und Text der Leisten'),
  mark('Auswahl', 'Das Werkzeug in der Hand');

  final String label, hint;
  const Part(this.label, this.hint);

  static const ofApp = [ground, panel, ink, accent, line];
  static const ofBars = [bar, symbol, mark];
}

typedef Tints = Map<Part, Tint>;

/// A colour, or another part that is followed a little lighter or darker.
class Tint {
  final Color? color;
  final Part? like;

  /// From -100, black, to 100, white.
  final int shift;
  const Tint(Color this.color) : like = null, shift = 0;
  const Tint.like(Part this.like, [this.shift = 0]) : color = null;

  static final _pattern = RegExp(r'^([a-z]{1,10})([+-]\d{1,3})$');

  static Tint? parse(Object? value) {
    if (value is! String || value.length > 16) return null;
    if (readHex(value) case final color?) return Tint(color);
    final match = _pattern.firstMatch(value);
    final part = Part.values
        .where((e) => e.name == match?.group(1))
        .firstOrNull;
    if (match == null || part == null || value.endsWith('\n')) return null;
    return Tint.like(part, int.parse(match.group(2)!).clamp(-100, 100));
  }

  @override
  String toString() => switch (color) {
    final color? => writeHex(color),
    _ => '${like!.name}${shift < 0 ? '' : '+'}$shift',
  };

  @override
  bool operator ==(Object other) =>
      other is Tint && other.toString() == toString();

  @override
  int get hashCode => toString().hashCode;
}

/// Only complete colours, nothing that could mean something else.
Color? readHex(Object? value) =>
    value is String &&
        value.length == 7 &&
        RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(value)
    ? Color(0xFF000000 | int.parse(value.substring(1), radix: 16))
    : null;

String writeHex(Color color) =>
    '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

Tints readTints(Object? json, List<Part> parts) => json is! Map
    ? const {}
    : {for (final part in parts) part: ?Tint.parse(json[part.name])};

Map<String, String> writeTints(Tints tints) => {
  for (final part in Part.values)
    if (tints[part] case final tint?) part.name: '$tint',
};

/// The colour of [part]. [usual] says what a part looks like that nobody
/// changed. Parts that follow each other in a circle count as unchanged.
Color colorOf(Part part, Tints tints, Color Function(Part part) usual) {
  final seen = <Part>{};
  Color? find(Part part) {
    final tint = tints[part];
    if (tint == null) return usual(part);
    if (tint.color case final color?) return color;
    if (!seen.add(part)) return null;
    final base = find(tint.like!);
    return base == null ? null : shade(base, tint.shift);
  }

  return find(part) ?? usual(part);
}

Color shade(Color color, int shift) => Color.lerp(
  color,
  shift < 0 ? const Color(0xFF000000) : const Color(0xFFFFFFFF),
  shift.abs() / 100,
)!;

/// How well two colours can be told apart, from 1 to 21. Text needs 4.5 and
/// symbols 3.
double contrastOf(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (max(x, y) + .05) / (min(x, y) + .05);
}

/// [color] itself if it can be seen on [ground], else the nearest shade of it
/// that can.
Color readableOn(Color ground, Color color, {double least = 3}) {
  if (contrastOf(ground, color) >= least) return color;
  final to =
      contrastOf(ground, const Color(0xFFFFFFFF)) >
          contrastOf(ground, const Color(0xFF000000))
      ? const Color(0xFFFFFFFF)
      : const Color(0xFF000000);
  for (var i = 1; i < 20; i++) {
    final shade = Color.lerp(color, to, i / 20)!;
    if (contrastOf(ground, shade) >= least) return shade;
  }
  return to;
}

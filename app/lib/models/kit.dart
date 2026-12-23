import 'dart:convert';
import 'dart:math';
import 'dart:ui';

/// How the bars are drawn. Glass is a look of the whole app and stands in the
/// settings on its own.
enum BarLook {
  filled('Gefüllt'),
  line('Nur Rahmen'),
  bare('Ohne Fläche');

  final String label;
  const BarLook(this.label);
}

/// What the bars do while the pen is on the page.
enum WhileWriting {
  stay('Bleiben stehen', 'Nichts bewegt sich'),
  pale('Werden blass', 'Das Blatt scheint durch'),
  dodge('Weichen aus', 'Nur die Leiste in der Nähe des Stifts'),
  hide('Verschwinden', 'Nach dem Absetzen sind sie wieder da');

  final String label, hint;
  const WhileWriting(this.label, this.hint);
}

/// Where the settings of a tool open.
enum OptionsPlace {
  corner('In der Ecke'),
  beside('Neben der Leiste'),
  sheet('Unten in der Mitte');

  final String label;
  const OptionsPlace(this.label);
}

/// The buttons beside the title. What is hidden stands in the menu of the note.
enum TitleButton {
  link('Notiz oder Whiteboard verknüpfen'),
  import('PDF, Bild oder Datei importieren'),
  scan('Scannen'),
  peek('Seite daneben zeigen'),
  calculator('Taschenrechner');

  final String label;
  const TitleButton(this.label);
}

/// How somebody arranged and coloured the bars. It only holds values from
/// fixed choices and never code or addresses, and every one of them is checked
/// when it is read, no matter where it comes from.
class Kit {
  final BarLook look;
  final WhileWriting writing;
  final OptionsPlace options;

  /// Round corners, distance to the edge of the screen and height above the
  /// page, in logical pixels.
  final double radius, inset, shadow;

  /// Bars at the same edge are one bar.
  final bool merged;

  /// The middle of the tool bar as a part of the screen, null at an edge.
  final (double, double)? place;

  /// A free bar stands upright.
  final bool upright;

  /// Only one small button is left of the tool bar.
  final bool folded;

  /// The bar can be taken at its handle.
  final bool handle;

  /// Null follows the colours of the app.
  final Color? bar, symbol, mark;
  final List<TitleButton> buttons;

  const Kit({
    this.look = BarLook.filled,
    this.writing = WhileWriting.stay,
    this.options = OptionsPlace.corner,
    this.radius = 16,
    this.inset = 6,
    this.shadow = 6,
    this.merged = false,
    this.place,
    this.upright = false,
    this.folded = false,
    this.handle = true,
    this.bar,
    this.symbol,
    this.mark,
    this.buttons = TitleButton.values,
  });

  static const radiusRange = (0.0, 28.0);
  static const insetRange = (0.0, 24.0);
  static const shadowRange = (0.0, 16.0);

  /// Nothing of this kind is ever longer.
  static const maxLength = 20000;

  static (String, Kit) _last = ('', const Kit());

  /// Never fails: what is unknown or wrong falls back to how it was made.
  static Kit parse(String source) {
    if (source.isEmpty || source.length > maxLength) return const Kit();
    if (_last.$1 == source) return _last.$2;
    Object? json;
    try {
      json = jsonDecode(source);
    } catch (_) {}
    final kit = json is Map ? Kit.fromJson(json) : const Kit();
    _last = (source, kit);
    return kit;
  }

  factory Kit.fromJson(Map<Object?, Object?> json) {
    const usual = Kit();
    T one<T extends Enum>(String key, List<T> values, T fallback) =>
        values.where((e) => e.name == json[key]).firstOrNull ?? fallback;
    double number(String key, (double, double) range, double fallback) =>
        switch (json[key]) {
          final num n when n.isFinite => n.toDouble().clamp(range.$1, range.$2),
          _ => fallback,
        };
    bool flag(String key, bool fallback) => switch (json[key]) {
      final bool value => value,
      _ => fallback,
    };
    Color? color(String key) => switch (json[key]) {
      final String s when RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(s) => Color(
        0xFF000000 | int.parse(s.substring(1), radix: 16),
      ),
      _ => null,
    };
    return Kit(
      look: one('look', BarLook.values, usual.look),
      writing: one('writing', WhileWriting.values, usual.writing),
      options: one('options', OptionsPlace.values, usual.options),
      radius: number('radius', radiusRange, usual.radius),
      inset: number('inset', insetRange, usual.inset),
      shadow: number('shadow', shadowRange, usual.shadow),
      merged: flag('merged', usual.merged),
      place: switch (json['place']) {
        [final num x, final num y] when x.isFinite && y.isFinite => (
          x.toDouble().clamp(0, 1),
          y.toDouble().clamp(0, 1),
        ),
        _ => null,
      },
      upright: flag('upright', usual.upright),
      folded: flag('folded', usual.folded),
      handle: flag('handle', usual.handle),
      bar: color('bar'),
      symbol: color('symbol'),
      mark: color('mark'),
      buttons: switch (json['buttons']) {
        final List list => {
          for (final name in list)
            ...TitleButton.values.where((e) => e.name == name),
        }.toList(),
        _ => usual.buttons,
      },
    );
  }

  Map<String, Object?> toJson() {
    String? hex(Color? color) => color == null
        ? null
        : '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
    return {
      'look': look.name,
      'writing': writing.name,
      'options': options.name,
      'radius': radius,
      'inset': inset,
      'shadow': shadow,
      'merged': merged,
      if (place case (final x, final y)) 'place': [x, y],
      'upright': upright,
      'folded': folded,
      'handle': handle,
      'bar': ?hex(bar),
      'symbol': ?hex(symbol),
      'mark': ?hex(mark),
      'buttons': [for (final button in buttons) button.name],
    };
  }

  @override
  String toString() => jsonEncode(toJson());

  @override
  bool operator ==(Object other) =>
      other is Kit && other.toString() == toString();

  @override
  int get hashCode => toString().hashCode;

  Kit copyWith({
    BarLook? look,
    WhileWriting? writing,
    OptionsPlace? options,
    double? radius,
    double? inset,
    double? shadow,
    bool? merged,
    (double, double)? Function()? place,
    bool? upright,
    bool? folded,
    bool? handle,
    Color? Function()? bar,
    Color? Function()? symbol,
    Color? Function()? mark,
    List<TitleButton>? buttons,
  }) => Kit(
    look: look ?? this.look,
    writing: writing ?? this.writing,
    options: options ?? this.options,
    radius: radius ?? this.radius,
    inset: inset ?? this.inset,
    shadow: shadow ?? this.shadow,
    merged: merged ?? this.merged,
    place: place == null ? this.place : place(),
    upright: upright ?? this.upright,
    folded: folded ?? this.folded,
    handle: handle ?? this.handle,
    bar: bar == null ? this.bar : bar(),
    symbol: symbol == null ? this.symbol : symbol(),
    mark: mark == null ? this.mark : mark(),
    buttons: buttons ?? this.buttons,
  );
}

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

/// Where a tool bar comes to rest that was let go at [at].
enum BarEdge { top, bottom, left, right }

const barSnap = 96.0;

BarEdge? edgeAt(Offset at, Size size) {
  final distances = {
    BarEdge.left: at.dx,
    BarEdge.right: size.width - at.dx,
    BarEdge.top: at.dy,
    BarEdge.bottom: size.height - at.dy,
  };
  final nearest = distances.entries.reduce((a, b) => b.value < a.value ? b : a);
  return nearest.value <= barSnap ? nearest.key : null;
}

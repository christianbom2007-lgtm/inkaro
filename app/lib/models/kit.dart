import 'dart:convert';
import 'dart:ui';

import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/models/edition.dart';
import 'package:butterfly/models/quick.dart';
import 'package:butterfly/models/tint.dart';
export 'package:butterfly/models/tint.dart';

/// How the bars are drawn. Glass is a look of the whole app and stands in the
/// settings on its own.
enum BarLook {
  filled('Gefüllt'),
  line('Nur Rahmen'),
  bare('Ohne Fläche');

  final String label;
  const BarLook(this.label);
}

/// How the symbols of the app are drawn.
enum SymbolStyle {
  fine('Fein'),
  bold('Kräftig'),
  filled('Gefüllt'),
  duo('Zweifarbig');

  final String label;
  const SymbolStyle(this.label);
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

/// Which part of its edge a bar takes.
enum BarAlign {
  start('Anfang', 0),
  middle('Mitte', .5),
  end('Ende', 1);

  final String label;

  /// From 0 to 1 along the edge.
  final double part;
  const BarAlign(this.label, this.part);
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

  /// Without the ones that are switched off as a whole.
  bool isOn(ButterflySettings settings) =>
      this != calculator || AppPart.calculator.isOn(settings);
}

/// What lies behind the paper and on the start page.
enum Backdrop {
  plain('Einfarbig'),
  gradient('Verlauf'),
  dots('Punkte'),
  squares('Karo'),
  waves('Wellen'),
  picture('Eigenes Bild');

  final String label;
  const Backdrop(this.label);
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

  /// Which part of its edge the tool bar takes. Null is how it was made: beside
  /// the title at the end, at every other edge in the middle.
  final BarAlign? align;

  /// The middle of the bar with the colours once it floats.
  final (double, double)? colorsPlace;

  /// No bar can be moved until somebody unlocks them.
  final bool locked;

  /// A free bar stands upright.
  final bool upright;

  /// Only one small button is left of the tool bar.
  final bool folded;

  /// The bar can be taken at its handle.
  final bool handle;

  /// Colours somebody chose. Those of the bars count always, those of the
  /// rest of the app in the bright or in the dark look. What is missing
  /// follows the colours of the app.
  final Tints bars, light, dark;
  final SymbolStyle symbols;

  /// How fast everything moves, 1 is how it was made.
  final double tempo;

  /// Headings in the other font of the app.
  final bool otherHeadings;
  final List<TitleButton> buttons;

  /// The bar with favourites, and its middle once it was moved.
  final List<QuickButton> quick;
  final (double, double)? quickPlace;

  /// The tools stand behind three tabs instead of in one long row.
  final bool tabs;

  /// How clearly the backdrop can be seen, from 0 to 1.
  final Backdrop backdrop;
  final double backdropStrength;

  /// The sidebar of the start page in the order somebody gave it, a minus
  /// before what is hidden. Empty as long as nobody changed it.
  final List<String> sections;

  /// The same for the fields of the day page.
  final List<String> dayParts;

  const Kit({
    this.look = BarLook.filled,
    this.writing = WhileWriting.stay,
    this.options = OptionsPlace.corner,
    this.radius = 16,
    this.inset = 6,
    this.shadow = 6,
    this.merged = false,
    this.place,
    this.align,
    this.colorsPlace,
    this.locked = false,
    this.upright = false,
    this.folded = false,
    this.handle = true,
    this.bars = const {},
    this.light = const {},
    this.dark = const {},
    this.symbols = SymbolStyle.fine,
    this.tempo = 1,
    this.otherHeadings = false,
    this.buttons = TitleButton.values,
    this.quick = const [],
    this.quickPlace,
    this.tabs = false,
    this.backdrop = Backdrop.plain,
    this.backdropStrength = .4,
    this.sections = const [],
    this.dayParts = const [],
  });

  static const radiusRange = (0.0, 28.0);
  static const insetRange = (0.0, 24.0);
  static const shadowRange = (0.0, 16.0);
  static const tempoRange = (.5, 2.0);

  Tints tints(bool isDark) => isDark ? dark : light;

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
    (double, double)? spot(String key) => switch (json[key]) {
      [final num x, final num y] when x.isFinite && y.isFinite => (
        x.toDouble().clamp(0, 1),
        y.toDouble().clamp(0, 1),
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
      place: spot('place'),
      align: BarAlign.values.where((e) => e.name == json['align']).firstOrNull,
      colorsPlace: spot('colorsPlace'),
      locked: flag('locked', usual.locked),
      quick: QuickButton.readAll(json['quick']),
      quickPlace: spot('quickPlace'),
      tabs: flag('tabs', usual.tabs),
      backdrop: one('backdrop', Backdrop.values, usual.backdrop),
      backdropStrength: number('backdropStrength', (
        0,
        1,
      ), usual.backdropStrength),
      sections: _names(json['sections']),
      dayParts: _names(json['dayParts']),
      upright: flag('upright', usual.upright),
      folded: flag('folded', usual.folded),
      handle: flag('handle', usual.handle),
      bars: readTints(json, Part.ofBars),
      light: readTints(json['light'], Part.ofApp),
      dark: readTints(json['dark'], Part.ofApp),
      symbols: one('symbols', SymbolStyle.values, usual.symbols),
      tempo: number('tempo', tempoRange, usual.tempo),
      otherHeadings: flag('otherHeadings', usual.otherHeadings),
      buttons: switch (json['buttons']) {
        final List list => {
          for (final name in list)
            ...TitleButton.values.where((e) => e.name == name),
        }.toList(),
        _ => usual.buttons,
      },
    );
  }

  /// Only what differs from how it was made, so that a design stays small.
  Map<String, Object?> toJson() {
    const usual = Kit();
    final all = {
      'look': (look.name, usual.look.name),
      'writing': (writing.name, usual.writing.name),
      'options': (options.name, usual.options.name),
      'radius': (radius, usual.radius),
      'inset': (inset, usual.inset),
      'shadow': (shadow, usual.shadow),
      'merged': (merged, usual.merged),
      'locked': (locked, usual.locked),
      'upright': (upright, usual.upright),
      'folded': (folded, usual.folded),
      'handle': (handle, usual.handle),
      'symbols': (symbols.name, usual.symbols.name),
      'tempo': (tempo, usual.tempo),
      'otherHeadings': (otherHeadings, usual.otherHeadings),
      'tabs': (tabs, usual.tabs),
      'backdrop': (backdrop.name, usual.backdrop.name),
      'backdropStrength': (backdropStrength, usual.backdropStrength),
    };
    return {
      for (final MapEntry(:key, value: (value, normal)) in all.entries)
        if (value != normal) key: value,
      if (place case (final x, final y)) 'place': [x, y],
      if (align case final align?) 'align': align.name,
      if (colorsPlace case (final x, final y)) 'colorsPlace': [x, y],
      if (quickPlace case (final x, final y)) 'quickPlace': [x, y],
      if (quick.isNotEmpty) 'quick': [for (final e in quick) e.toJson()],
      ...writeTints(bars),
      if (light.isNotEmpty) 'light': writeTints(light),
      if (dark.isNotEmpty) 'dark': writeTints(dark),
      if (!_sameButtons(buttons))
        'buttons': [for (final button in buttons) button.name],
      if (sections.isNotEmpty) 'sections': sections,
      if (dayParts.isNotEmpty) 'dayParts': dayParts,
    };
  }

  static List<String> _names(Object? json) => [
    if (json is List)
      for (final name in json.take(24))
        if (name is String && _section.hasMatch(name)) name,
  ];

  static final _section = RegExp(r'^-?[a-z]{1,20}$');

  static bool _sameButtons(List<TitleButton> buttons) =>
      buttons.length == TitleButton.values.length &&
      buttons.indexed.every((e) => e.$2.index == e.$1);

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
    BarAlign? Function()? align,
    (double, double)? Function()? colorsPlace,
    bool? locked,
    bool? upright,
    bool? folded,
    bool? handle,
    Tints? bars,
    Tints? light,
    Tints? dark,
    SymbolStyle? symbols,
    double? tempo,
    bool? otherHeadings,
    List<TitleButton>? buttons,
    List<QuickButton>? quick,
    (double, double)? Function()? quickPlace,
    bool? tabs,
    Backdrop? backdrop,
    double? backdropStrength,
    List<String>? sections,
    List<String>? dayParts,
  }) => Kit(
    look: look ?? this.look,
    writing: writing ?? this.writing,
    options: options ?? this.options,
    radius: radius ?? this.radius,
    inset: inset ?? this.inset,
    shadow: shadow ?? this.shadow,
    merged: merged ?? this.merged,
    place: place == null ? this.place : place(),
    align: align == null ? this.align : align(),
    colorsPlace: colorsPlace == null ? this.colorsPlace : colorsPlace(),
    locked: locked ?? this.locked,
    upright: upright ?? this.upright,
    folded: folded ?? this.folded,
    handle: handle ?? this.handle,
    bars: bars ?? this.bars,
    light: light ?? this.light,
    dark: dark ?? this.dark,
    symbols: symbols ?? this.symbols,
    tempo: tempo ?? this.tempo,
    otherHeadings: otherHeadings ?? this.otherHeadings,
    buttons: buttons ?? this.buttons,
    quick: quick ?? this.quick,
    quickPlace: quickPlace == null ? this.quickPlace : quickPlace(),
    tabs: tabs ?? this.tabs,
    backdrop: backdrop ?? this.backdrop,
    backdropStrength: backdropStrength ?? this.backdropStrength,
    sections: sections ?? this.sections,
    dayParts: dayParts ?? this.dayParts,
  );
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

/// Which part of the edge is meant by letting go at [at].
BarAlign alignAt(BarEdge edge, Offset at, Size size) {
  final part = switch (edge) {
    .left || .right => at.dy / size.height,
    .top || .bottom => at.dx / size.width,
  };
  return part < .3
      ? .start
      : part > .7
      ? .end
      : .middle;
}

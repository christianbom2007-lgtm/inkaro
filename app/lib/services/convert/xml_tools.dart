import 'package:butterfly/services/convert/file_check.dart';
import 'package:butterfly/services/convert/model.dart';
import 'package:xml/xml.dart';

/// Names without their prefix. Every program writes its own ones.
extension XmlTools on XmlElement {
  String get tag => name.local;

  String? at(String name) {
    for (final e in attributes) {
      if (e.name.local == name) return e.value;
    }
    return null;
  }

  XmlElement? child(String tag) {
    for (final e in childElements) {
      if (e.name.local == tag) return e;
    }
    return null;
  }

  /// Follows several children, one inside the other.
  XmlElement? path(List<String> tags) {
    XmlElement? e = this;
    for (final tag in tags) {
      e = e?.child(tag);
    }
    return e;
  }

  Iterable<XmlElement> every(String tag) =>
      childElements.where((e) => e.name.local == tag);

  XmlElement? find(String tag) {
    for (final e in descendantElements) {
      if (e.name.local == tag) return e;
    }
    return null;
  }

  Iterable<XmlElement> findAll(String tag) =>
      descendantElements.where((e) => e.name.local == tag);
}

extension ZipXml on SafeZip {
  XmlElement? xml(String name) {
    final text = readXml(name);
    if (text == null) return null;
    try {
      return XmlDocument.parse(text).rootElement;
    } on XmlException {
      throw const ImportRefused('Die Datei ist beschädigt oder unvollständig.');
    }
  }

  /// What a part of an Office file refers to. Addresses outside of the file are
  /// left out, nothing is ever loaded from there.
  Map<String, String> links(String part) {
    final cut = part.lastIndexOf('/') + 1;
    final folder = part.substring(0, cut);
    final root = xml('${folder}_rels/${part.substring(cut)}.rels');
    return {
      for (final e in root?.childElements ?? const <XmlElement>[])
        if (e.at('TargetMode') != 'External')
          if ((e.at('Id'), e.at('Target')) case (final id?, final target?))
            id: resolve(folder, target),
    };
  }

  static String resolve(String folder, String target) {
    if (target.startsWith('/')) return target.substring(1);
    final parts = folder.split('/')..removeWhere((e) => e.isEmpty);
    for (final part in target.split('/')) {
      if (part == '..') {
        if (parts.isNotEmpty) parts.removeLast();
      } else if (part != '.' && part.isNotEmpty) {
        parts.add(part);
      }
    }
    return parts.join('/');
  }
}

int? hexColor(String? value) {
  if (value == null) return null;
  final hex = value.startsWith('#') ? value.substring(1) : value;
  return hex.length == 6
      ? int.tryParse(hex, radix: 16)
      : hex.length == 8
      ? int.tryParse(hex.substring(2), radix: 16)
      : null;
}

/// Looks of a piece of text that are passed on from style to style.
class Look {
  final bool? bold, italic, underline, strike, mono, caps;
  final double? size;
  final int? color, mark, shift;
  const Look({
    this.bold,
    this.italic,
    this.underline,
    this.strike,
    this.mono,
    this.caps,
    this.size,
    this.color,
    this.mark,
    this.shift,
  });

  Look over(Look below) => Look(
    bold: bold ?? below.bold,
    italic: italic ?? below.italic,
    underline: underline ?? below.underline,
    strike: strike ?? below.strike,
    mono: mono ?? below.mono,
    caps: caps ?? below.caps,
    size: size ?? below.size,
    color: color ?? below.color,
    mark: mark ?? below.mark,
    shift: shift ?? below.shift,
  );

  Span span(String text, {int? shift, double scale = 1}) => Span(
    caps == true ? text.toUpperCase() : text,
    bold: bold ?? false,
    italic: italic ?? false,
    underline: underline ?? false,
    strike: strike ?? false,
    mono: mono ?? false,
    size: ((size ?? 11) * scale).clamp(3, 200),
    color: color,
    mark: mark == null || mark! < 0 ? null : mark,
    shift: shift ?? this.shift ?? 0,
  );

  static bool isMono(String? font) =>
      font != null &&
      RegExp(
        'courier|consol|mono|menlo|source code|fira code|cascadia',
        caseSensitive: false,
      ).hasMatch(font);
}

/// Formulas in one line, with raised and lowered parts.
List<Span> readFormula(XmlElement e, Look look, [int shift = 0, int deep = 0]) {
  if (deep > 60) return const [];
  List<Span> of(XmlElement? part, [int? to]) =>
      part == null ? const [] : readFormula(part, look, to ?? shift, deep + 1);
  Span text(String text) => look.span(text, shift: shift);
  List<Span> wrap(List<Span> spans) =>
      spans.length > 1 || (spans.firstOrNull?.text.length ?? 0) > 1
      ? [text('('), ...spans, text(')')]
      : spans;
  return switch (e.tag) {
    't' => [text(e.innerText)],
    'f' => [
      ...wrap(of(e.child('num'))),
      text('/'),
      ...wrap(of(e.child('den'))),
    ],
    'rad' => [...of(e.child('deg'), 1), text('√'), ...wrap(of(e.child('e')))],
    'sSup' || 'sSub' || 'sSubSup' => [
      ...of(e.child('e')),
      ...of(e.child('sub'), -1),
      ...of(e.child('sup'), 1),
    ],
    'nary' => [
      text(e.path(['naryPr', 'chr'])?.at('val') ?? '∫'),
      ...of(e.child('sub'), -1),
      ...of(e.child('sup'), 1),
      ...of(e.child('e')),
    ],
    'd' => [
      text(e.path(['dPr', 'begChr'])?.at('val') ?? '('),
      for (final (i, part) in e.every('e').indexed) ...[
        if (i > 0) text(', '),
        ...of(part),
      ],
      text(e.path(['dPr', 'endChr'])?.at('val') ?? ')'),
    ],
    'm' => [
      text('['),
      for (final (i, row) in e.every('mr').indexed) ...[
        if (i > 0) text('; '),
        for (final (j, cell) in row.every('e').indexed) ...[
          if (j > 0) text('  '),
          ...of(cell),
        ],
      ],
      text(']'),
    ],
    'rPr' || 'ctrlPr' || 'fPr' || 'radPr' || 'naryPr' => const [],
    _ => [for (final child in e.childElements) ...of(child)],
  };
}

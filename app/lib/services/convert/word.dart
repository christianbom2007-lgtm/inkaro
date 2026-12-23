import 'dart:math';

import 'package:butterfly/services/convert/file_check.dart';
import 'package:butterfly/services/convert/model.dart';
import 'package:butterfly/services/convert/xml_tools.dart';
import 'package:xml/xml.dart';

/// Word documents. Only what is written in them is read; macros and links to
/// other files are not even looked at.
Pages readWord(SafeZip zip) => _Word(zip).read();

double? _points(String? twips) => switch (double.tryParse(twips ?? '')) {
  final value? => value / 20,
  null => null,
};

bool? _on(XmlElement? e) => e == null
    ? null
    : !const {'0', 'false', 'none', 'off'}.contains(e.at('val'));

class _ParaLook {
  final TextSide? side;
  final double? before, after, left, right, first, line;
  final double? exact;
  final (int, int)? list;
  final int? fill;
  final bool? keep, breakBefore;
  const _ParaLook({
    this.side,
    this.before,
    this.after,
    this.left,
    this.right,
    this.first,
    this.line,
    this.exact,
    this.list,
    this.fill,
    this.keep,
    this.breakBefore,
  });

  _ParaLook over(_ParaLook below) => _ParaLook(
    side: side ?? below.side,
    before: before ?? below.before,
    after: after ?? below.after,
    left: left ?? below.left,
    right: right ?? below.right,
    first: first ?? below.first,
    line: line ?? (exact == null ? below.line : null),
    exact: exact ?? (line == null ? below.exact : null),
    list: list ?? below.list,
    fill: fill ?? below.fill,
    keep: keep ?? below.keep,
    breakBefore: breakBefore ?? below.breakBefore,
  );
}

class _Word {
  final SafeZip zip;
  final missing = <String>{};
  late final links = zip.links('word/document.xml');
  final _styles = <String, XmlElement>{};
  final _known = <String, (_ParaLook, Look)>{};
  final _levels = <int, Map<int, XmlElement>>{};
  final _abstract = <int, int>{};
  final _counts = <int, List<int>>{};
  final _theme = <String, int>{};
  final _pictures = <String, Picture?>{};
  final _notes = <String, XmlElement>{};
  final _used = <(int, XmlElement)>[];
  String? _normal;
  Look _text = const Look(size: 10);
  _ParaLook _para = const _ParaLook();

  _Word(this.zip);

  Pages read() {
    final body = zip.xml('word/document.xml')?.child('body');
    if (body == null) throw const ImportRefused('Das Dokument ist leer.');
    _readTheme();
    _readStyles();
    _readNumbers();
    for (final note
        in zip.xml('word/footnotes.xml')?.every('footnote') ??
            const <XmlElement>[]) {
      if (note.at('type') == null) _notes[note.at('id') ?? ''] = note;
    }
    final blocks = _blocks(body, 0);
    if (_used.isNotEmpty) {
      blocks.add(
        const Para([Span('Fußnoten', bold: true, size: 9)], before: 18),
      );
      for (final (number, note) in _used.toList()) {
        final content = _blocks(note, 1);
        for (final (i, block) in content.indexed) {
          blocks.add(
            block is Para && i == 0
                ? Para([
                    Span('$number ', size: 9, shift: 1),
                    ...block.spans,
                  ], after: 2)
                : block,
          );
        }
      }
    }
    final section = body.child('sectPr') ?? body.findAll('sectPr').lastOrNull;
    if (section?.childElements.any(
          (e) => e.tag == 'headerReference' || e.tag == 'footerReference',
        ) ??
        false) {
      missing.add('Kopf- und Fußzeilen');
    }
    final size = section?.child('pgSz'), margin = section?.child('pgMar');
    final width = (_points(size?.at('w')) ?? 595.3).clamp(150.0, 3000.0);
    final height = (_points(size?.at('h')) ?? 841.9).clamp(150.0, 3000.0);
    double side(String name, double full) =>
        (_points(margin?.at(name)) ?? 70.9).abs().clamp(18.0, full * .3);
    return Pages(
      blocks,
      width: width,
      height: height,
      left: side('left', width),
      right: side('right', width),
      top: side('top', height),
      bottom: side('bottom', height),
      missing: missing,
    );
  }

  void _readTheme() {
    final colors = zip.xml('word/theme/theme1.xml')?.path([
      'themeElements',
      'clrScheme',
    ]);
    for (final e in colors?.childElements ?? const <XmlElement>[]) {
      final value = e.childElements.firstOrNull;
      final color = hexColor(value?.at('lastClr') ?? value?.at('val'));
      if (color != null) _theme[e.tag] = color;
    }
  }

  void _readStyles() {
    final root = zip.xml('word/styles.xml');
    if (root == null) return;
    final defaults = root.child('docDefaults');
    _text = _look(defaults?.path(['rPrDefault', 'rPr'])).over(_text);
    _para = _paraLook(defaults?.path(['pPrDefault', 'pPr']));
    for (final e in root.every('style')) {
      final id = e.at('styleId');
      if (id == null) continue;
      _styles[id] = e;
      if (e.at('type') == 'paragraph' && e.at('default') == '1') _normal = id;
    }
  }

  (_ParaLook, Look) _style(String? id, [int deep = 0]) {
    final e = _styles[id];
    if (e == null || deep > 20) return (const _ParaLook(), const Look());
    return _known[id!] ??= () {
      final (para, look) = _style(e.child('basedOn')?.at('val'), deep + 1);
      return (
        _paraLook(e.child('pPr')).over(para),
        _look(e.child('rPr')).over(look),
      );
    }();
  }

  void _readNumbers() {
    final root = zip.xml('word/numbering.xml');
    if (root == null) return;
    for (final e in root.every('abstractNum')) {
      _levels[int.tryParse(e.at('abstractNumId') ?? '') ?? -1] = {
        for (final level in e.every('lvl'))
          int.tryParse(level.at('ilvl') ?? '') ?? 0: level,
      };
    }
    for (final e in root.every('num')) {
      final id = int.tryParse(e.at('numId') ?? '');
      final to = int.tryParse(e.child('abstractNumId')?.at('val') ?? '');
      if (id != null && to != null) _abstract[id] = to;
    }
  }

  int? _color(XmlElement? e) {
    if (e == null) return null;
    if (hexColor(e.at('val')) case final color?) return color;
    const names = {
      'text1': 'dk1', 'dark1': 'dk1', 'text2': 'dk2', 'dark2': 'dk2', //
      'background1': 'lt1', 'light1': 'lt1', 'background2': 'lt2',
      'light2': 'lt2', 'hyperlink': 'hlink',
    };
    final theme = e.at('themeColor');
    return _theme[names[theme] ?? theme];
  }

  Look _look(XmlElement? e) {
    if (e == null) return const Look();
    final fonts = e.child('rFonts');
    final mark = e.child('highlight')?.at('val');
    final size = double.tryParse(e.child('sz')?.at('val') ?? '');
    return Look(
      bold: _on(e.child('b')),
      italic: _on(e.child('i')),
      underline: _on(e.child('u')),
      strike: _on(e.child('strike')) ?? _on(e.child('dstrike')),
      caps: _on(e.child('caps')),
      mono: fonts?.at('ascii') == null ? null : Look.isMono(fonts?.at('ascii')),
      size: size == null ? null : size / 2,
      color: _color(e.child('color')),
      mark: mark == null
          ? hexColor(e.child('shd')?.at('fill'))
          : const {
              'yellow': 0xFFF176, 'green': 0x8CF08C, 'cyan': 0x8CEFFF, //
              'magenta': 0xFFA6F5, 'blue': 0x9DB8FF, 'red': 0xFF9D9D,
              'lightGray': 0xD9D9D9, 'darkGray': 0xB0B0B0,
              'darkYellow': 0xE0CF6A, 'darkGreen': 0x9CD0A0,
              'darkCyan': 0x9CD0D6, 'none': -1,
            }[mark],
      shift: switch (e.child('vertAlign')?.at('val')) {
        'superscript' => 1,
        'subscript' => -1,
        'baseline' => 0,
        _ => null,
      },
    );
  }

  _ParaLook _paraLook(XmlElement? e) {
    if (e == null) return const _ParaLook();
    final space = e.child('spacing'), indent = e.child('ind');
    final number = e.child('numPr');
    final line = double.tryParse(space?.at('line') ?? '');
    final auto = (space?.at('lineRule') ?? 'auto') == 'auto';
    final hanging = _points(indent?.at('hanging'));
    final id = int.tryParse(number?.child('numId')?.at('val') ?? '');
    return _ParaLook(
      side: switch (e.child('jc')?.at('val')) {
        'center' => TextSide.center,
        'right' || 'end' => TextSide.right,
        'both' || 'distribute' => TextSide.justify,
        'left' || 'start' => TextSide.left,
        _ => null,
      },
      before: _points(space?.at('before')),
      after: _points(space?.at('after')),
      left: _points(indent?.at('left') ?? indent?.at('start')),
      right: _points(indent?.at('right') ?? indent?.at('end')),
      first: hanging == null ? _points(indent?.at('firstLine')) : -hanging,
      line: line != null && auto ? line / 240 : null,
      exact: line != null && !auto ? line / 20 : null,
      list: id == null
          ? null
          : (id, int.tryParse(number?.child('ilvl')?.at('val') ?? '') ?? 0),
      fill: hexColor(e.child('shd')?.at('fill')),
      keep: _on(e.child('keepNext')),
      breakBefore: _on(e.child('pageBreakBefore')),
    );
  }

  List<Block> _blocks(XmlElement parent, int deep) {
    final result = <Block>[];
    if (deep > 12) return result;
    for (final e in parent.childElements) {
      switch (e.tag) {
        case 'p':
          _paragraph(e, result, deep);
        case 'tbl':
          result.add(_table(e, deep));
          result.add(const Para([Span('', size: 4)]));
        case 'sdt':
          if (e.child('sdtContent') case final content?) {
            result.addAll(_blocks(content, deep + 1));
          }
        case 'ins' || 'customXml' || 'smartTag':
          result.addAll(_blocks(e, deep + 1));
      }
    }
    return result;
  }

  void _paragraph(XmlElement e, List<Block> out, int deep) {
    final own = e.child('pPr');
    final (stylePara, styleLook) = _style(
      own?.child('pStyle')?.at('val') ?? _normal,
    );
    final direct = _paraLook(own);
    var para = direct.over(stylePara);
    final look = styleLook.over(_text);
    String? bullet;
    if (para.list case (final id, final level)? when id != 0) {
      final definition = _levels[_abstract[id]]?[level];
      if (definition != null) {
        bullet = _bullet(id, level, definition);
        final place = _paraLook(definition.child('pPr'));
        para = _ParaLook(
          left: direct.left ?? place.left ?? stylePara.left,
          first: direct.first ?? place.first ?? stylePara.first,
        ).over(para);
      }
    }
    para = para.over(_para);
    if (para.breakBefore ?? false) out.add(const PageBreak());

    final parts = <List<Span>?>[[]];
    final boxes = <Block>[];
    _runs(e, look, parts, boxes, deep);
    if (bullet != null && parts.first!.isEmpty) parts.first!.add(look.span(''));
    final size = look.size ?? 11;
    for (final (i, spans) in parts.indexed) {
      if (spans == null) {
        out.add(const PageBreak());
        continue;
      }
      // The rest of a paragraph that was only there for its page break.
      if (spans.isEmpty && parts.length > 1) continue;
      final hanging = bullet != null && i == 0 ? bullet : null;
      out.add(
        Para(
          spans.isEmpty ? [look.span('')] : spans,
          side: para.side ?? TextSide.left,
          before: i == 0 ? para.before ?? 0 : 0,
          after: para.after ?? 0,
          left:
              max(0, para.left ?? 0) +
              (hanging != null && (para.left ?? 0) < 8 ? 18 : 0),
          right: max(0, para.right ?? 0),
          first: hanging != null
              ? min(-8, para.first ?? -18)
              : i == 0
              ? para.first ?? 0
              : 0,
          line: para.exact != null
              ? max(.8, para.exact! / (size * 1.2))
              : (para.line ?? 1).clamp(.7, 4),
          bullet: hanging,
          fill: para.fill,
          keep: para.keep ?? false,
        ),
      );
    }
    out.addAll(boxes);
    if (own?.path(['sectPr', 'type'])?.at('val') != 'continuous' &&
        own?.child('sectPr') != null) {
      out.add(const PageBreak());
    }
  }

  String _bullet(int id, int level, XmlElement definition) {
    final counts = _counts[_abstract[id]!] ??= List.filled(10, -1);
    int start(int level) =>
        int.tryParse(
          _levels[_abstract[id]]?[level]?.child('start')?.at('val') ?? '',
        ) ??
        1;
    final safe = level.clamp(0, 9);
    counts[safe] = counts[safe] < 0 ? start(level) : counts[safe] + 1;
    counts.fillRange(safe + 1, 10, -1);
    final text = definition.child('lvlText')?.at('val') ?? '';
    if (definition.child('numFmt')?.at('val') == 'bullet') {
      return level.isEven ? '•' : '–';
    }
    return text.replaceAllMapped(RegExp('%([1-9])'), (match) {
      final at = int.parse(match[1]!) - 1;
      final value = counts[at] < 0 ? start(at) : counts[at];
      return listNumber(
        value,
        _levels[_abstract[id]]?[at]?.child('numFmt')?.at('val') ?? 'decimal',
      );
    });
  }

  /// [parts] holds a null for every page break.
  void _runs(
    XmlElement parent,
    Look base,
    List<List<Span>?> parts,
    List<Block> boxes,
    int deep, [
    int inside = 0,
  ]) {
    if (inside > 20) return;
    void add(Span span) {
      if (parts.last == null) parts.add([]);
      parts.last!.add(span);
    }

    for (final e in parent.childElements) {
      switch (e.tag) {
        case 'r':
          final style = _style(e.path(['rPr', 'rStyle'])?.at('val')).$2;
          final look = _look(e.child('rPr')).over(style).over(base);
          if (_on(e.path(['rPr', 'vanish'])) ?? false) continue;
          _run(e, look, parts, boxes, deep, add);
        case 'hyperlink' ||
            'ins' ||
            'smartTag' ||
            'fldSimple' ||
            'customXml' ||
            'moveTo':
          _runs(e, base, parts, boxes, deep, inside + 1);
        case 'sdt':
          if (e.child('sdtContent') case final content?) {
            _runs(content, base, parts, boxes, deep, inside + 1);
          }
        case 'oMath' || 'oMathPara':
          readFormula(e, base).forEach(add);
      }
    }
  }

  void _run(
    XmlElement run,
    Look look,
    List<List<Span>?> parts,
    List<Block> boxes,
    int deep,
    void Function(Span) add,
  ) {
    for (final e in run.childElements) {
      switch (e.tag) {
        case 't':
          add(look.span(e.innerText));
        case 'tab':
          add(look.span('\t'));
        case 'br' when e.at('type') == 'page':
          parts.add(null);
        case 'br' || 'cr':
          add(look.span('\n'));
        case 'noBreakHyphen':
          add(look.span('\u2011'));
        case 'sym':
          add(look.span('•'));
        case 'footnoteReference':
          if (_notes[e.at('id')] case final note?) {
            _used.add((_used.length + 1, note));
            add(look.span('${_used.length}', shift: 1));
          }
        case 'drawing' || 'pict' || 'object':
          _drawing(e, boxes, deep, add);
        case 'AlternateContent':
          final choice = e.child('Choice');
          final use =
              choice != null &&
                  (choice.find('blip') != null ||
                      choice.find('txbxContent') != null)
              ? choice
              : e.child('Fallback') ?? choice;
          if (use != null) _run(use, look, parts, boxes, deep, add);
      }
    }
  }

  void _drawing(
    XmlElement e,
    List<Block> boxes,
    int deep,
    void Function(Span) add,
  ) {
    final content = e.find('txbxContent');
    if (content != null) {
      boxes.add(
        Grid(
          const [420],
          [
            [Cell(_blocks(content, deep + 1))],
          ],
        ),
      );
      return;
    }
    final extent = e.find('extent');
    double size(String name) =>
        (double.tryParse(extent?.at(name) ?? '') ?? 0) / 12700;
    var any = false;
    for (final blip in e.descendantElements.where(
      (e) => e.tag == 'blip' || e.tag == 'imagedata',
    )) {
      final id = blip.at('embed') ?? blip.at('id');
      final part = links[id];
      if (part == null) continue;
      final picture = _pictures[part] ??= switch (zip.read(part)) {
        final bytes? => Picture(bytes, width: size('cx'), height: size('cy')),
        null => null,
      };
      if (picture == null) continue;
      any = true;
      if (RegExp(r'\.(emf|wmf)$', caseSensitive: false).hasMatch(part)) {
        missing.add('Zeichnungen im Windows-Format (EMF, WMF)');
      }
      add(Span.picture(picture));
    }
    if (!any) missing.add('Diagramme und gezeichnete Formen');
  }

  Grid _table(XmlElement e, int deep) {
    final name = e.path(['tblPr', 'tblStyle'])?.at('val');
    final before = _para;
    _para = _style(name).$1.over(_para);
    try {
      return _grid(e, _styles[name], deep);
    } finally {
      _para = before;
    }
  }

  Grid _grid(XmlElement e, XmlElement? style, int deep) {
    final properties = e.child('tblPr');
    bool lined(XmlElement? borders) =>
        borders?.childElements.any(
          (e) => !const {null, 'nil', 'none'}.contains(e.at('val')),
        ) ??
        false;
    var lines =
        lined(properties?.child('tblBorders')) ||
        lined(style?.path(['tblPr', 'tblBorders'])) ||
        lined(
          _styles[style?.child('basedOn')?.at('val')]?.path([
            'tblPr',
            'tblBorders',
          ]),
        );
    final columns = [
      for (final column
          in e.child('tblGrid')?.every('gridCol') ?? const <XmlElement>[])
        max(1.0, _points(column.at('w')) ?? 60),
    ];
    final rows = <List<Cell>>[];
    var head = 0;
    for (final row in e.every('tr')) {
      if (row.path(['trPr', 'tblHeader']) != null && head == rows.length) {
        head++;
      }
      rows.add([
        for (final cell in row.every('tc'))
          () {
            final properties = cell.child('tcPr');
            lines |= lined(properties?.child('tcBorders'));
            final merge = properties?.child('vMerge');
            final merged = merge != null && merge.at('val') != 'restart';
            return Cell(
              merged ? const [] : _blocks(cell, deep + 1),
              span:
                  (int.tryParse(
                            properties?.child('gridSpan')?.at('val') ?? '',
                          ) ??
                          1)
                      .clamp(1, 100),
              fill: hexColor(properties?.child('shd')?.at('fill')),
              merged: merged,
            );
          }(),
      ]);
    }
    final needed = rows.fold(
      1,
      (most, row) => max(most, row.fold(0, (sum, e) => sum + e.span)),
    );
    while (columns.length < min(needed, 200)) {
      columns.add(columns.isEmpty ? 450 / needed : columns.last);
    }
    return Grid(columns, rows, lines: lines, head: head);
  }
}

String listNumber(int value, String format) {
  String letters() {
    var rest = value, text = '';
    while (rest > 0 && text.length < 6) {
      text = String.fromCharCode(97 + (rest - 1) % 26) + text;
      rest = (rest - 1) ~/ 26;
    }
    return text;
  }

  String roman() {
    if (value <= 0 || value > 3999) return '$value';
    var rest = value;
    final text = StringBuffer();
    for (final (size, sign) in const [
      (1000, 'm'), (900, 'cm'), (500, 'd'), (400, 'cd'), (100, 'c'), //
      (90, 'xc'), (50, 'l'), (40, 'xl'), (10, 'x'), (9, 'ix'), (5, 'v'),
      (4, 'iv'), (1, 'i'),
    ]) {
      while (rest >= size) {
        text.write(sign);
        rest -= size;
      }
    }
    return text.toString();
  }

  return switch (format) {
    'lowerLetter' || 'alphaLcPeriod' || 'alphaLcParenR' || 'a' => letters(),
    'upperLetter' || 'alphaUcPeriod' || 'A' => letters().toUpperCase(),
    'lowerRoman' || 'romanLcPeriod' || 'i' => roman(),
    'upperRoman' || 'romanUcPeriod' || 'I' => roman().toUpperCase(),
    'decimalZero' => '$value'.padLeft(2, '0'),
    'none' => '',
    _ => '$value',
  };
}

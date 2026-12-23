import 'dart:math';

import 'package:butterfly/services/convert/file_check.dart';
import 'package:butterfly/services/convert/model.dart';
import 'package:butterfly/services/convert/sheets.dart';
import 'package:butterfly/services/convert/word.dart';
import 'package:butterfly/services/convert/xml_tools.dart';
import 'package:xml/xml.dart';

/// Documents of LibreOffice: text, slides and tables.
Pages readOpenDocument(SafeZip zip) => _OpenDocument(zip).read();

double? _length(String? value) {
  final match = RegExp(r'^(-?[\d.]+)(cm|mm|in|pt|pc|px)$')
      .firstMatch(value ?? '');
  final number = double.tryParse(match?[1] ?? '');
  if (number == null) return null;
  return number *
      const {
        'cm': 28.3465, 'mm': 2.83465, 'in': 72.0, 'pt': 1.0, //
        'pc': 12.0, 'px': .75,
      }[match![2]]!;
}

typedef _Shape = ({
  Look look,
  TextSide? side,
  double? left,
  double? first,
  double? before,
  double? after,
  double? line,
  bool? breakBefore,
  int? fill,
  bool? filled,
});

class _OpenDocument {
  final SafeZip zip;
  final missing = <String>{};
  final _styles = <(String, String), XmlElement>{};
  final _known = <(String, String), _Shape>{};
  final _fonts = <String, String>{};
  final _pictures = <String, Picture?>{};
  XmlElement? _master;

  _OpenDocument(this.zip);

  Pages read() {
    final root = zip.xml('content.xml'), styles = zip.xml('styles.xml');
    final body = root?.child('body')?.childElements.firstOrNull;
    if (body == null) throw const ImportRefused('Das Dokument ist leer.');
    for (final part in [styles, root].nonNulls) {
      for (final e
          in part.child('font-face-decls')?.childElements ??
              const <XmlElement>[]) {
        _fonts[e.at('name') ?? ''] = e.at('font-family') ?? '';
      }
      for (final group in ['styles', 'automatic-styles']) {
        for (final e
            in part.child(group)?.childElements ?? const <XmlElement>[]) {
          if (e.tag == 'default-style') {
            _styles[(e.at('family') ?? '', '')] = e;
          } else if (e.at('name') case final name?) {
            // Styles of the master must not hide those of the content.
            _styles[(e.at('family') ?? e.tag, name)] = e;
          }
        }
      }
    }
    _master = styles?.child('master-styles');
    return switch (body.tag) {
      'spreadsheet' => _tables(body),
      'presentation' || 'drawing' => _slides(body),
      _ => _text(body),
    };
  }

  _Shape _style(String family, String? name, [int deep = 0]) {
    final key = (family, name ?? '');
    if (_known[key] case final known?) return known;
    final e = _styles[key];
    final below = deep > 20 || name == null
        ? null
        : _style(family, e?.at('parent-style-name'), deep + 1);
    final text = e?.child('text-properties');
    final para = e?.child('paragraph-properties');
    final graphic = e?.child('graphic-properties');
    final cell = e?.child('table-cell-properties');
    final size = text?.at('font-size') ?? '';
    final position = text?.at('text-position') ?? '';
    final line = para?.at('line-height') ?? '';
    final mark = text?.at('background-color');
    final back =
        cell?.at('background-color') ??
        para?.at('background-color') ??
        (graphic?.at('fill') == 'solid' ? graphic?.at('fill-color') : null);
    final font = text?.at('font-name');
    final own = Look(
      bold: switch (text?.at('font-weight')) {
        null => null,
        'normal' => false,
        final weight => weight == 'bold' || (int.tryParse(weight) ?? 400) > 500,
      },
      italic: text?.at('font-style') == null
          ? null
          : text!.at('font-style') != 'normal',
      underline: text?.at('text-underline-style') == null
          ? null
          : text!.at('text-underline-style') != 'none',
      strike: text?.at('text-line-through-style') == null
          ? null
          : text!.at('text-line-through-style') != 'none',
      size: size.endsWith('%')
          ? (below?.look.size ?? 12) *
                (double.tryParse(size.substring(0, size.length - 1)) ?? 100) /
                100
          : _length(size),
      color: hexColor(text?.at('color')),
      mark: mark == null ? null : hexColor(mark) ?? -1,
      mono: font == null ? null : Look.isMono(_fonts[font] ?? font),
      shift: position.isEmpty
          ? null
          : position.startsWith('super')
          ? 1
          : position.startsWith('sub') || position.startsWith('-')
          ? -1
          : position.startsWith('0%')
          ? 0
          : 1,
    );
    return _known[key] = (
      look: below == null ? own : own.over(below.look),
      side: switch (para?.at('text-align')) {
        'center' => TextSide.center,
        'end' || 'right' => TextSide.right,
        'justify' => TextSide.justify,
        'start' || 'left' => TextSide.left,
        _ => below?.side,
      },
      left: _length(para?.at('margin-left')) ?? below?.left,
      first: _length(para?.at('text-indent')) ?? below?.first,
      before: _length(para?.at('margin-top')) ?? below?.before,
      after: _length(para?.at('margin-bottom')) ?? below?.after,
      line: line.endsWith('%')
          ? (double.tryParse(line.substring(0, line.length - 1)) ?? 100) / 100
          : below?.line,
      breakBefore: para?.at('break-before') == null
          ? below?.breakBefore
          : para!.at('break-before') == 'page',
      fill: back == null ? below?.fill : hexColor(back),
      filled: graphic?.at('fill') == null
          ? below?.filled
          : graphic!.at('fill') != 'none',
    );
  }

  Pages _text(XmlElement body) {
    final layout = _master?.every('master-page').firstOrNull;
    final page = _styles[('page-layout', layout?.at('page-layout-name') ?? '')]
        ?.child('page-layout-properties');
    final width = (_length(page?.at('page-width')) ?? 595.3).clamp(
      150.0,
      3000.0,
    );
    final height = (_length(page?.at('page-height')) ?? 841.9).clamp(
      150.0,
      3000.0,
    );
    double side(String name) =>
        (_length(page?.at('margin-$name') ?? page?.at('margin')) ?? 56).clamp(
          18.0,
          180.0,
        );
    if (layout?.child('header') != null || layout?.child('footer') != null) {
      missing.add('Kopf- und Fußzeilen');
    }
    return Pages(
      _blocks(body, const Look(size: 12), 0),
      width: width,
      height: height,
      left: side('left'),
      right: side('right'),
      top: side('top'),
      bottom: side('bottom'),
      missing: missing,
    );
  }

  List<Block> _blocks(
    XmlElement parent,
    Look base,
    int deep, {
    int level = 0,
    String? list,
    String? bullet,
  }) {
    final result = <Block>[];
    if (deep > 24) return result;
    var mark = bullet;
    for (final e in parent.childElements) {
      switch (e.tag) {
        case 'p' || 'h':
          final style = _style('paragraph', e.at('style-name'));
          final look = style.look.over(base);
          if (style.breakBefore ?? false) result.add(const PageBreak());
          final spans = <Span>[];
          final boxes = <Block>[];
          _runs(e, look, spans, boxes, deep);
          final place = level == 0
              ? null
              : _length(
                  _styles[('list-style', list ?? '')]?.childElements
                      .where((e) => e.at('level') == '$level')
                      .firstOrNull
                      ?.find('list-level-label-alignment')
                      ?.at('margin-left'),
                );
          final indent = place ?? level * 18.0;
          result
            ..add(
              Para(
                spans.isEmpty ? [look.span('')] : spans,
                side: style.side ?? TextSide.left,
                left: max(indent, max(0, style.left ?? 0)),
                first: mark != null
                    ? -16
                    : level > 0
                    ? 0
                    : max(0, style.first ?? 0),
                before: style.before ?? 0,
                after: style.after ?? 0,
                line: (style.line ?? 1).clamp(.7, 4),
                bullet: mark,
                fill: style.fill,
                keep: e.tag == 'h',
              ),
            )
            ..addAll(boxes);
          mark = null;
        case 'list':
          final name = e.at('style-name') ?? list;
          final format = _styles[('list-style', name ?? '')]?.childElements
              .where((e) => e.at('level') == '${level + 1}')
              .firstOrNull;
          var number = int.tryParse(format?.at('start-value') ?? '') ?? 1;
          for (final item in e.childElements) {
            if (item.tag != 'list-item' && item.tag != 'list-header') continue;
            final sign = item.tag == 'list-header'
                ? null
                : format?.tag == 'list-level-style-number'
                ? '${format?.at('num-prefix') ?? ''}'
                      '${listNumber(number++, format?.at('num-format') ?? '1')}'
                      '${format?.at('num-suffix') ?? '.'}'
                : level.isEven
                ? '•'
                : '–';
            result.addAll(
              _blocks(
                item,
                base,
                deep + 1,
                level: level + 1,
                list: name,
                bullet: sign,
              ),
            );
          }
        case 'table':
          result
            ..add(_grid(e, base, deep))
            ..add(const Para([Span('', size: 4)]));
        case 'section' ||
            'text-box' ||
            'index-body' ||
            'index-title' ||
            'table-of-content' ||
            'bibliography' ||
            'illustration-index':
          result.addAll(_blocks(e, base, deep + 1, level: level, list: list));
        case 'frame':
          final spans = <Span>[];
          _frame(e, base, spans, result, deep);
          if (spans.isNotEmpty) result.add(Para(spans));
      }
    }
    return result;
  }

  void _runs(
    XmlElement parent,
    Look look,
    List<Span> out,
    List<Block> boxes,
    int deep,
  ) {
    if (deep > 40) return;
    for (final node in parent.children) {
      if (node is XmlText || node is XmlCDATA) {
        final text = (node.value ?? '').replaceAll(RegExp(r'\s+'), ' ');
        if (text.isNotEmpty) out.add(look.span(text));
        continue;
      }
      if (node is! XmlElement) continue;
      switch (node.tag) {
        case 'span':
          final style = _style('text', node.at('style-name')).look;
          _runs(node, style.over(look), out, boxes, deep + 1);
        case 's':
          final count = int.tryParse(node.at('c') ?? '') ?? 1;
          out.add(look.span(' ' * count.clamp(1, 200)));
        case 'tab':
          out.add(look.span('\t'));
        case 'line-break':
          out.add(look.span('\n'));
        case 'frame':
          _frame(node, look, out, boxes, deep);
        case 'note':
          // In brackets where it belongs, this way none is lost.
          final note = node.child('note-body');
          if (note != null) {
            final spans = <Span>[];
            for (final p in note.childElements) {
              _runs(p, look, spans, boxes, deep + 1);
            }
            out
              ..add(look.span(' ['))
              ..addAll(spans)
              ..add(look.span(']'));
          }
        case 'annotation' || 'tracked-changes' || 'change' || 'bookmark':
          break;
        default:
          _runs(node, look, out, boxes, deep + 1);
      }
    }
  }

  void _frame(
    XmlElement e,
    Look look,
    List<Span> out,
    List<Block> boxes,
    int deep,
  ) {
    final box = e.child('text-box');
    if (box != null) {
      boxes.add(
        Grid(
          [_length(e.at('width')) ?? 400],
          [
            [Cell(_blocks(box, look, deep + 1))],
          ],
        ),
      );
      return;
    }
    final picture = _picture(
      e,
      _length(e.at('width')) ?? 0,
      _length(e.at('height')) ?? 0,
    );
    if (picture != null) {
      out.add(Span.picture(picture));
    } else {
      missing.add('Diagramme und eingebettete Objekte');
    }
  }

  Picture? _picture(XmlElement e, [double width = 0, double height = 0]) {
    for (final image in e.every('image')) {
      final path = image.at('href');
      if (path == null || !path.startsWith('Pictures/')) continue;
      final picture = _pictures.putIfAbsent(path, () {
        final bytes = zip.read(path);
        return bytes == null ? null : Picture(bytes);
      });
      if (picture != null) {
        return Picture(picture.bytes, width: width, height: height);
      }
    }
    return null;
  }

  Grid _grid(XmlElement e, Look base, int deep) {
    final columns = <double>[];
    void column(XmlElement e) {
      final width = _length(
        _styles[('table-column', e.at('style-name') ?? '')]
            ?.child('table-column-properties')
            ?.at('column-width'),
      );
      final count = int.tryParse(e.at('number-columns-repeated') ?? '') ?? 1;
      for (var i = 0; i < count && columns.length < 100; i++) {
        columns.add(width ?? 80);
      }
    }

    final rows = <List<Cell>>[];
    var head = 0;
    void walk(XmlElement parent, bool isHead) {
      for (final e in parent.childElements) {
        switch (e.tag) {
          case 'table-column':
            column(e);
          case 'table-columns' ||
              'table-header-columns' ||
              'table-column-group' ||
              'table-rows' ||
              'table-row-group':
            walk(e, false);
          case 'table-header-rows':
            walk(e, true);
          case 'table-row' when rows.length < 5000:
            if (isHead) head++;
            rows.add([
              for (final cell in e.childElements)
                if (cell.tag == 'table-cell')
                  () {
                    final style = _style('table-cell', cell.at('style-name'));
                    final blocks = _blocks(
                      cell,
                      style.look.over(base),
                      deep + 1,
                    );
                    // White heads get their colour from a template that is not
                    // in the file.
                    final white = blocks.whereType<Para>().any(
                      (e) => e.spans.any(
                        (e) => e.color == 0xFFFFFF && e.text.trim().isNotEmpty,
                      ),
                    );
                    return Cell(
                      blocks,
                      span:
                          (int.tryParse(
                                    cell.at('number-columns-spanned') ?? '',
                                  ) ??
                                  1)
                              .clamp(1, 100),
                      fill: style.fill ?? (white ? 0x4472C4 : null),
                    );
                  }()
                // Only those below a cell need a place, those beside it not.
                else if (cell.tag == 'covered-table-cell' &&
                    cell.previousElementSibling == null)
                  const Cell([], merged: true),
            ]);
        }
      }
    }

    walk(e, false);
    final needed = rows.fold(
      1,
      (most, row) => max(most, row.fold(0, (sum, e) => sum + e.span)),
    );
    while (columns.length < min(needed, 100)) {
      columns.add(80);
    }
    return Grid(columns, rows, head: head);
  }

  Pages _slides(XmlElement body) {
    var width = 0.0, height = 0.0;
    final sheets = <List<Box>>[];
    for (final page in body.every('page').take(2000)) {
      final master = _master
          ?.every('master-page')
          .where((e) => e.at('name') == page.at('master-page-name'))
          .firstOrNull;
      final size =
          _styles[('page-layout', master?.at('page-layout-name') ?? '')]?.child(
            'page-layout-properties',
          );
      width = max(width, _length(size?.at('page-width')) ?? 0);
      height = max(height, _length(size?.at('page-height')) ?? 0);
      final boxes = <Box>[];
      for (final (name, part) in [
        (master?.at('style-name'), null),
        (page.at('style-name'), null),
        (null, master),
        (null, page),
      ]) {
        if (part != null) {
          _shapes(part, boxes, part == page, 0);
          continue;
        }
        final look = _styles[('drawing-page', name ?? '')]?.child(
          'drawing-page-properties',
        );
        final color = look?.at('fill') == 'solid'
            ? hexColor(look?.at('fill-color'))
            : null;
        if (color != null) boxes.add(Box(0, 0, 4000, 4000, fill: color));
      }
      sheets.add(boxes);
    }
    if (sheets.isEmpty) throw const ImportRefused('Die Präsentation ist leer.');
    return Pages(
      const [],
      width: width <= 0 ? 793.7 : width.clamp(100, 4000),
      height: height <= 0 ? 446.5 : height.clamp(100, 4000),
      sheets: sheets,
      missing: missing,
    );
  }

  void _shapes(XmlElement parent, List<Box> out, bool own, int deep) {
    if (deep > 12) return;
    for (final e in parent.childElements) {
      if (out.length > 4000) return;
      if (!own && e.at('class') != null) continue;
      double value(String name) => _length(e.at(name)) ?? 0;
      switch (e.tag) {
        case 'g':
          _shapes(e, out, own, deep + 1);
        case 'line' || 'connector':
          final x1 = value('x1'), x2 = value('x2');
          final y1 = value('y1'), y2 = value('y2');
          final style = _styles[('graphic', e.at('style-name') ?? '')];
          out.add(
            Box(
              min(x1, x2),
              min(y1, y2),
              (x2 - x1).abs(),
              (y2 - y1).abs(),
              border:
                  hexColor(
                    style?.child('graphic-properties')?.at('stroke-color'),
                  ) ??
                  0x444444,
              line: (x2 >= x1) == (y2 >= y1) ? 1 : 2,
            ),
          );
        case 'frame' ||
            'custom-shape' ||
            'rect' ||
            'ellipse' ||
            'circle' ||
            'polygon' ||
            'path':
          final family =
              _styles.containsKey(('presentation', e.at('style-name') ?? ''))
              ? 'presentation'
              : 'graphic';
          final style = _style(family, e.at('style-name'));
          final graphic = _styles[(family, e.at('style-name') ?? '')]?.child(
            'graphic-properties',
          );
          final table = e.child('table');
          final content = e.child('text-box') ?? e;
          final picture = e.tag == 'frame' && table == null
              ? _picture(e)
              : null;
          final base = style.look.over(const Look(size: 18));
          final x = value('x'), y = value('y');
          final w = value('width'), h = value('height');
          if (w <= 0 && h <= 0) continue;
          out.add(
            Box(
              x,
              y,
              w,
              h,
              picture: picture,
              blocks: table != null
                  ? [_grid(table, base, deep + 1)]
                  : picture != null
                  ? const []
                  : _blocks(content, base, deep + 1)
                        .map(
                          (e) => e is Para && e.side == TextSide.left
                              ? Para(
                                  e.spans,
                                  side: style.side ?? TextSide.left,
                                  before: e.before,
                                  after: e.after,
                                  left: e.left,
                                  first: e.first,
                                  line: e.line,
                                  bullet: e.bullet,
                                )
                              : e,
                        )
                        .toList(),
              fill: e.tag == 'frame' || style.filled == false
                  ? null
                  : style.fill,
              border: graphic?.at('stroke') == 'solid'
                  ? hexColor(graphic?.at('stroke-color')) ?? 0
                  : null,
              round:
                  e.tag == 'ellipse' ||
                  e.tag == 'circle' ||
                  (e.child('enhanced-geometry')?.at('type') ?? '').endsWith(
                    'ellipse',
                  ),
              anchor: switch (graphic?.at('textarea-vertical-align')) {
                'middle' => 1,
                'bottom' => 2,
                _ => 0,
              },
              inset: table == null ? 6 : 0,
            ),
          );
          if (e.child('object') != null && picture == null) {
            missing.add('Diagramme und eingebettete Objekte');
          }
      }
    }
  }

  Pages _tables(XmlElement body) {
    final result = SheetPages();
    for (final table in body.every('table')) {
      final widths = <int, double>{};
      var column = 0;
      for (final e in table.findAll('table-column')) {
        final width = _length(
          _styles[('table-column', e.at('style-name') ?? '')]
              ?.child('table-column-properties')
              ?.at('column-width'),
        );
        final count = int.tryParse(e.at('number-columns-repeated') ?? '') ?? 1;
        for (var i = 0; i < min(count, 300) && column < 300; i++) {
          if (width != null) widths[column] = width;
          column++;
        }
      }
      final rows = <Map<int, Field>>[];
      for (final row in table.findAll('table-row')) {
        final cells = <int, Field>{};
        var at = 0;
        for (final cell in row.childElements) {
          final repeat =
              (int.tryParse(cell.at('number-columns-repeated') ?? '') ?? 1)
                  .clamp(1, 100000);
          final style = _style('table-cell', cell.at('style-name'));
          final text = cell.tag == 'covered-table-cell'
              ? ''
              : cell.every('p').map((e) => e.innerText).join('\n');
          if (text.isNotEmpty) {
            for (var i = 0; i < repeat && at + i < 260; i++) {
              cells[at + i] = (
                text: text.length > 4000 ? text.substring(0, 4000) : text,
                look: style.look.over(const Look(size: 10)),
                fill: style.fill,
                side:
                    style.side ??
                    (const {
                          'float',
                          'percentage',
                          'currency',
                          'date',
                        }.contains(cell.at('value-type'))
                        ? TextSide.right
                        : TextSide.left),
                span:
                    (int.tryParse(cell.at('number-columns-spanned') ?? '') ?? 1)
                        .clamp(1, 200),
              );
            }
          }
          at += repeat;
          if (at > 260) break;
        }
        final repeat = int.tryParse(row.at('number-rows-repeated') ?? '') ?? 1;
        for (var i = 0; i < repeat && rows.length <= 5001; i++) {
          rows.add(cells);
          // Empty rows are repeated a million times up to the end.
          if (cells.isEmpty && i > 60) break;
        }
        if (rows.length > 5001) break;
      }
      result.add(table.at('name') ?? '', rows, widths);
    }
    result.missing.addAll(missing);
    return result.pages;
  }
}

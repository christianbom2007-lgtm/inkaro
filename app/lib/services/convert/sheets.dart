import 'dart:math';

import 'package:butterfly/services/convert/file_check.dart';
import 'package:butterfly/services/convert/model.dart';
import 'package:butterfly/services/convert/xml_tools.dart';
import 'package:xml/xml.dart';

/// The most that is taken over of one table, so that a file with millions of
/// empty rows cannot stop the app.
const _maxRows = 5000, _maxColumns = 200, _maxCells = 120000;

/// One field of a table with its looks.
typedef Field = ({String text, Look look, int? fill, TextSide side, int span});

/// Tables of all kinds as pages, wide ones divided over several.
class SheetPages {
  final blocks = <Block>[];
  final missing = <String>{};
  int _cells = 0;

  void add(
    String name,
    List<Map<int, Field>> rows,
    Map<int, double> widths, {
    double usual = 64,
    bool numbered = true,
  }) {
    if (rows.length > _maxRows) {
      rows = rows.sublist(0, _maxRows);
      missing.add('Tabellenzeilen nach der $_maxRows.');
    }
    while (rows.isNotEmpty &&
        rows.last.values.every((e) => e.text.isEmpty && e.fill == null)) {
      rows = rows.sublist(0, rows.length - 1);
    }
    if (rows.isEmpty) return;
    final last = rows
        .expand((e) => e.entries)
        .where((e) => e.value.text.isNotEmpty || e.value.fill != null)
        .fold(-1, (most, e) => max(most, e.key + e.value.span - 1));
    final count = min(last + 1, _maxColumns);
    if (last + 1 > _maxColumns) missing.add('Spalten nach der $_maxColumns.');
    if (count <= 0) return;
    if (blocks.isNotEmpty) blocks.add(const PageBreak());
    if (name.isNotEmpty) {
      blocks.add(
        Para([Span(name, bold: true, size: 14)], after: 8, keep: true),
      );
    }
    // Numbers and dates are never broken into two lines.
    final least = <int, double>{};
    for (final row in rows) {
      for (final MapEntry(:key, :value) in row.entries) {
        if (value.span > 1 || value.text.length > 24) continue;
        if (value.side != TextSide.right && value.text.contains(' ')) continue;
        final size =
            (value.look.size ?? 10) * (value.look.bold ?? false ? 1.08 : 1);
        least[key] = max(
          least[key] ?? 0,
          min(150, value.text.length * size * .57 + 8),
        );
      }
    }
    double width(int column) => widths[column] == 0
        ? 12
        : max(
            least[column] ?? 0,
            (widths[column] ?? usual).clamp(12, 380).toDouble(),
          );
    // Landscape. What is only a little too wide is made smaller, the rest goes
    // on another page.
    const room = 750.0;
    var from = 0;
    while (from < count) {
      var to = from, sum = 0.0;
      while (to < count && (to == from || sum + width(to) <= room * 1.35)) {
        sum += width(to++);
      }
      final scale = min(1.0, room / sum);
      if (from > 0) blocks.add(const PageBreak());
      final grid = <List<Cell>>[];
      for (final row in rows) {
        _cells += to - from;
        if (_cells > _maxCells) {
          missing.add('ein Teil der sehr großen Tabelle');
          break;
        }
        final cells = <Cell>[];
        for (var column = from; column < to;) {
          final field = row[column];
          final span = field == null ? 1 : min(field.span, to - column);
          cells.add(
            Cell(
              [
                if (field != null && field.text.isNotEmpty)
                  Para([
                    field.look.span(field.text, scale: scale),
                  ], side: field.side)
                else
                  Para([Span('', size: 9 * scale)]),
              ],
              span: span,
              fill: field?.fill,
            ),
          );
          column += max(1, span);
        }
        grid.add(cells);
      }
      blocks.add(
        Grid(
          [for (var i = from; i < to; i++) width(i) * scale],
          grid,
          padding: 3 * scale,
          head: rows.length > 30 ? 1 : 0,
        ),
      );
      from = to;
    }
  }

  Pages get pages {
    if (blocks.isEmpty) throw const ImportRefused('Die Tabelle ist leer.');
    return Pages(
      blocks,
      width: 841.9,
      height: 595.3,
      left: 45,
      right: 45,
      top: 42,
      bottom: 42,
      missing: missing,
    );
  }
}

/// Excel. Shows the values that were last calculated and runs no formulas.
Pages readExcel(SafeZip zip) {
  final book = zip.xml('xl/workbook.xml');
  if (book == null) throw const ImportRefused('Die Tabelle ist leer.');
  final links = zip.links('xl/workbook.xml');
  final from1904 = book.child('workbookPr')?.at('date1904') == '1';
  final texts = [
    for (final e
        in zip.xml('xl/sharedStrings.xml')?.every('si') ?? const <XmlElement>[])
      _richText(e),
  ];
  final styles = zip.xml('xl/styles.xml');
  final formats = {
    for (final e
        in styles?.child('numFmts')?.childElements ?? const <XmlElement>[])
      int.tryParse(e.at('numFmtId') ?? '') ?? -1: e.at('formatCode') ?? '',
  };
  final fonts = [
    for (final e
        in styles?.child('fonts')?.every('font') ?? const <XmlElement>[])
      Look(
        bold: e.child('b') != null && e.child('b')!.at('val') != '0',
        italic: e.child('i') != null && e.child('i')!.at('val') != '0',
        underline: e.child('u') != null,
        strike: e.child('strike') != null,
        size: double.tryParse(e.child('sz')?.at('val') ?? ''),
        color: hexColor(e.child('color')?.at('rgb')),
      ),
  ];
  final fills = [
    for (final e
        in styles?.child('fills')?.every('fill') ?? const <XmlElement>[])
      e.child('patternFill')?.at('patternType') == 'solid'
          ? hexColor(e.path(['patternFill', 'fgColor'])?.at('rgb'))
          : null,
  ];
  final looks = [
    for (final e
        in styles?.child('cellXfs')?.every('xf') ?? const <XmlElement>[])
      (
        format: int.tryParse(e.at('numFmtId') ?? '') ?? 0,
        look: fonts.elementAtOrNull(int.tryParse(e.at('fontId') ?? '') ?? 0),
        fill: fills.elementAtOrNull(int.tryParse(e.at('fillId') ?? '') ?? 0),
        side: e.child('alignment')?.at('horizontal'),
      ),
  ];
  final result = SheetPages();
  for (final sheet
      in book.child('sheets')?.every('sheet') ?? const <XmlElement>[]) {
    if ((sheet.at('state') ?? 'visible') != 'visible') continue;
    final id = sheet.attributes
        .where((a) => a.name.local == 'id' && a.name.prefix != null)
        .firstOrNull
        ?.value;
    final path = links[id];
    final root = path == null ? null : zip.xml(path);
    if (root == null) continue;
    if (root.child('drawing') != null) {
      result.missing.add('Diagramme und Bilder in Tabellen');
    }
    final widths = <int, double>{};
    for (final e in root.child('cols')?.every('col') ?? const <XmlElement>[]) {
      final from = int.tryParse(e.at('min') ?? '') ?? 1;
      final to = int.tryParse(e.at('max') ?? '') ?? from;
      final width = double.tryParse(e.at('width') ?? '');
      if (width == null) continue;
      for (var i = from; i <= min(to, _maxColumns); i++) {
        widths[i - 1] = e.at('hidden') == '1' ? 0 : width * 5.4 + 4;
      }
    }
    final spans = <(int, int), int>{}, covered = <(int, int)>{};
    for (final e
        in root.child('mergeCells')?.every('mergeCell').take(5000) ??
            const <XmlElement>[]) {
      final ends = (e.at('ref') ?? '').split(':');
      if (ends.length != 2) continue;
      final a = _place(ends[0]), b = _place(ends[1]);
      if (a == null || b == null) continue;
      final right = min(b.$2, _maxColumns), below = min(b.$1, a.$1 + 1000);
      spans[a] = max(1, right - a.$2 + 1);
      for (var row = a.$1; row <= below; row++) {
        for (var column = a.$2; column <= right; column++) {
          if ((row, column) != a) covered.add((row, column));
        }
      }
    }
    final rows = <Map<int, Field>>[];
    for (final row
        in root.child('sheetData')?.every('row') ?? const <XmlElement>[]) {
      final number = int.tryParse(row.at('r') ?? '') ?? rows.length + 1;
      if (number > _maxRows + 1 || number < 1) {
        result.missing.add('Tabellenzeilen nach der $_maxRows.');
        break;
      }
      while (rows.length < number) {
        rows.add({});
      }
      if (row.at('hidden') == '1') continue;
      final cells = rows[number - 1];
      var next = 0;
      for (final cell in row.every('c')) {
        final column = _place(cell.at('r') ?? '')?.$2 ?? next;
        next = column + 1;
        if (column > _maxColumns) break;
        if (covered.contains((number - 1, column))) continue;
        final style = looks.elementAtOrNull(
          int.tryParse(cell.at('s') ?? '') ?? 0,
        );
        final value = cell.child('v')?.innerText ?? '';
        final kind = cell.at('t') ?? 'n';
        final format = style?.format ?? 0;
        final text = switch (kind) {
          's' => texts.elementAtOrNull(int.tryParse(value) ?? -1) ?? '',
          'inlineStr' => switch (cell.child('is')) {
            final e? => _richText(e),
            null => '',
          },
          'b' => value == '1' ? 'WAHR' : 'FALSCH',
          'n' => formatNumber(
            value,
            formats[format] ?? _builtIn[format] ?? '',
            from1904: from1904,
          ),
          _ => value,
        };
        final span = spans[(number - 1, column)] ?? 1;
        if (text.isEmpty && style?.fill == null && span == 1) continue;
        cells[column] = (
          text: text.length > 4000 ? '${text.substring(0, 4000)}…' : text,
          look: (style?.look ?? const Look()).over(const Look(size: 10)),
          fill: style?.fill,
          side: switch (style?.side) {
            'center' || 'centerContinuous' => TextSide.center,
            'right' => TextSide.right,
            'left' => TextSide.left,
            _ => kind == 'n' ? TextSide.right : TextSide.left,
          },
          span: span,
        );
      }
    }
    result.add(sheet.at('name') ?? '', rows, widths);
  }
  return result.pages;
}

String _richText(XmlElement e) => [
  for (final child in e.childElements)
    if (child.tag == 't')
      child.innerText
    else if (child.tag == 'r')
      child.child('t')?.innerText ?? '',
].join();

/// Row and column from a name like B7, both from 0.
(int, int)? _place(String name) {
  final match = RegExp(r'^\$?([A-Z]{1,3})\$?(\d{1,7})$').firstMatch(name);
  if (match == null) return null;
  var column = 0;
  for (final unit in match[1]!.codeUnits) {
    column = column * 26 + unit - 64;
  }
  return (int.parse(match[2]!) - 1, column - 1);
}

const _builtIn = {
  1: '0', 2: '0.00', 3: '#,##0', 4: '#,##0.00', 9: '0%', 10: '0.00%', //
  14: 'dd.mm.yyyy', 15: 'dd.mm.yyyy', 16: 'dd.mm.', 17: 'mm.yyyy',
  18: 'h:mm', 19: 'h:mm:ss', 20: 'h:mm', 21: 'h:mm:ss',
  22: 'dd.mm.yyyy h:mm', 37: '#,##0', 38: '#,##0', 39: '#,##0.00',
  40: '#,##0.00', 45: 'h:mm:ss', 46: 'h:mm:ss', 47: 'h:mm:ss',
};

/// Numbers, dates and percentages as one writes them in German.
String formatNumber(String value, String format, {bool from1904 = false}) {
  final number = double.tryParse(value);
  if (number == null || !number.isFinite) return value;
  final sections = format.split(';');
  final negative = number < 0 && sections.length > 1;
  final raw = negative ? sections[1] : sections[0];
  final plain = raw
      .replaceAll(RegExp(r'"[^"]*"|\\.|\[[^\]]*\]|_.|\*.'), '')
      .toLowerCase();
  if (RegExp('[ymdhs]').hasMatch(plain) && !plain.contains('general')) {
    if (number < 0 || number > 2958466) return value;
    final base = from1904 ? DateTime.utc(1904) : DateTime.utc(1899, 12, 30);
    final time = base.add(Duration(seconds: (number * 86400).round()));
    String two(int value) => '$value'.padLeft(2, '0');
    final date = [
      if (plain.contains('d')) '${two(time.day)}.',
      if (plain.contains('y') || plain.contains('d')) '${two(time.month)}.',
      if (plain.contains('y')) '${time.year}',
    ].join();
    final clock = plain.contains('h')
        ? '${two(time.hour)}:${two(time.minute)}'
              '${plain.contains('s') ? ':${two(time.second)}' : ''}'
        : '';
    return [date, clock].where((e) => e.isNotEmpty).join(' ');
  }
  final unit = RegExp(r'€|\$|£|CHF').firstMatch(raw)?[0];
  final percent = plain.contains('%');
  final shown = percent ? number * 100 : number;
  String text;
  if (plain.isEmpty || plain.contains('general') || plain.contains('@')) {
    if (shown == shown.roundToDouble() && shown.abs() < 1e15) {
      text = shown.toStringAsFixed(0);
    } else {
      text = double.parse(shown.toStringAsPrecision(10)).toString();
    }
  } else if (plain.contains('e+')) {
    text = shown.toStringAsExponential(2);
  } else {
    final digits =
        RegExp(r'\.([0#?]+)').firstMatch(plain)?[1]?.length.clamp(0, 10) ?? 0;
    text = shown.abs() < 1e18 ? shown.toStringAsFixed(digits) : '$shown';
  }
  final parts = text.split('.');
  if (plain.contains(',')) {
    parts[0] = parts[0].replaceAllMapped(
      RegExp(r'(\d)(?=(\d{3})+$)'),
      (match) => '${match[1]}.',
    );
  }
  text = parts.join(',');
  return '$text${percent ? ' %' : ''}${unit == null ? '' : ' $unit'}';
}

/// Tables as text, divided by whatever divides them best.
Pages readCsv(String text) {
  text = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final start = text.split('\n').take(10).join('\n');
  var divider = ';', most = 0;
  for (final sign in ['\t', ';', ',', '|']) {
    final count = sign.allMatches(start).length;
    if (count > most) (divider, most) = (sign, count);
  }
  final rows = <List<String>>[[]];
  final field = StringBuffer();
  var quoted = false;
  for (var i = 0; i < text.length; i++) {
    final sign = text[i];
    if (quoted) {
      if (sign != '"') {
        field.write(sign);
      } else if (i + 1 < text.length && text[i + 1] == '"') {
        field.write(sign);
        i++;
      } else {
        quoted = false;
      }
    } else if (sign == '"' && field.isEmpty) {
      quoted = true;
    } else if (sign == divider || sign == '\n') {
      rows.last.add(field.toString());
      field.clear();
      if (sign == '\n') {
        if (rows.length > _maxRows + 1) break;
        rows.add([]);
      }
    } else {
      field.write(sign);
    }
  }
  if (field.isNotEmpty) rows.last.add(field.toString());
  final number = RegExp(r'^\s*[-+]?[\d.,]+\s*[%€$]?\s*$');
  final widths = <int, double>{};
  final cells = [
    for (final (i, row) in rows.indexed)
      {
        for (final (j, value) in row.take(_maxColumns + 1).indexed)
          j: () {
            final longest = value
                .split('\n')
                .fold(0, (most, e) => max(most, e.length));
            widths[j] = max(widths[j] ?? 24, min(220, longest * 5.2 + 12));
            return (
              text: value.length > 4000 ? value.substring(0, 4000) : value,
              look: Look(size: 9, bold: i == 0),
              fill: i == 0 ? 0xE8EEF9 : null,
              side: number.hasMatch(value) ? TextSide.right : TextSide.left,
              span: 1,
            );
          }(),
      },
  ];
  return (SheetPages()..add('', cells, widths)).pages;
}

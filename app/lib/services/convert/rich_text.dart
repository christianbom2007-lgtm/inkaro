import 'dart:math';
import 'dart:typed_data';

import 'package:butterfly/services/convert/file_check.dart';
import 'package:butterfly/services/convert/model.dart';

/// Rich Text, the format of WordPad.
Pages readRichText(Uint8List bytes) {
  final text = String.fromCharCodes(bytes);
  if (!text.trimLeft().startsWith(r'{\rtf')) {
    throw const ImportRefused('Das ist keine gültige RTF-Datei.');
  }
  final blocks = <Block>[];
  final missing = <String>{};
  var state = _State();
  final stack = <_State>[];
  var spans = <Span>[];
  final colors = <int?>[];
  final fonts = <int, String>{};
  var red = 0, green = 0, blue = 0, colored = false;
  // The row of a table that is being read.
  final rows = <List<Cell>>[];
  var cells = <Cell>[], inCell = <Block>[], edges = <int>[];
  var inTable = false;
  var picture = StringBuffer(), pictureWide = 0.0, pictureHigh = 0.0;
  var pictureKnown = false;

  void add(String part) {
    if (state.skip || part.isEmpty) return;
    spans.add(
      Span(
        part,
        bold: state.bold,
        italic: state.italic,
        underline: state.underline,
        strike: state.strike,
        size: state.size.clamp(3, 200),
        color: colors.elementAtOrNull(state.color),
        shift: state.shift,
        mono: RegExp(
          'courier|consol|mono',
          caseSensitive: false,
        ).hasMatch(fonts[state.font] ?? ''),
      ),
    );
  }

  Para paragraph() {
    final result = Para(
      spans.isEmpty ? [Span('', size: state.size.clamp(3, 200))] : spans,
      side: state.side,
      left: max(0, state.left),
      first: max(0, state.first),
      before: state.before,
      after: state.after,
    );
    spans = [];
    return result;
  }

  void endTable() {
    if (rows.isEmpty) return;
    final widths = <double>[];
    var last = 0;
    for (final edge in edges) {
      widths.add(max(10, (edge - last) / 20));
      last = edge;
    }
    final most = rows.fold(1, (sum, e) => max(sum, e.length));
    while (widths.length < most) {
      widths.add(80);
    }
    blocks.add(Grid(widths, rows.toList()));
    rows.clear();
  }

  final word = RegExp(r'\\([a-zA-Z]+)(-?\d{1,9})? ?');
  for (var i = 0; i < text.length;) {
    final sign = text[i];
    if (sign == '{') {
      if (stack.length > 400) {
        throw const ImportRefused('Die Datei ist beschädigt.');
      }
      stack.add(state);
      state = state.copy();
      i++;
    } else if (sign == '}') {
      if (state.picture && pictureKnown && picture.length > 16) {
        final hex = picture.toString();
        final data = Uint8List(hex.length ~/ 2);
        for (var j = 0; j < data.length; j++) {
          data[j] =
              int.tryParse(hex.substring(2 * j, 2 * j + 2), radix: 16) ?? 0;
        }
        spans.add(
          Span.picture(Picture(data, width: pictureWide, height: pictureHigh)),
        );
        picture = StringBuffer();
        pictureKnown = false;
      }
      if (stack.isNotEmpty) state = stack.removeLast();
      i++;
    } else if (sign == '\\') {
      final match = word.matchAsPrefix(text, i);
      if (match == null) {
        final next = i + 1 < text.length ? text[i + 1] : '';
        i += 2;
        if (next == "'") {
          final byte = i + 2 <= text.length
              ? int.tryParse(text.substring(i, i + 2), radix: 16)
              : null;
          i += 2;
          if (state.fallback > 0) {
            state.fallback--;
          } else if (byte != null) {
            add(decodeWindows([byte]));
          }
        } else if (next == '*') {
          state
            ..skip = true
            ..picture = false;
        } else if (next == '~') {
          add('\u00a0');
        } else if (next == '\\' || next == '{' || next == '}') {
          add(next);
        } else if (next == '_') {
          add('\u2011');
        }
        continue;
      }
      i = match.end;
      final name = match[1]!;
      final value = int.tryParse(match[2] ?? '');
      final on = value != 0;
      switch (name) {
        case 'fonttbl':
          state
            ..skip = true
            ..fonts = true;
        case 'colortbl':
          state
            ..skip = true
            ..colors = true;
        case 'stylesheet' ||
            'info' ||
            'header' ||
            'footer' ||
            'headerl' ||
            'headerr' ||
            'footerl' ||
            'footerr' ||
            'footnote' ||
            'object' ||
            'listtable' ||
            'nonshppict' ||
            'fldinst' ||
            'themedata' ||
            'colorschememapping' ||
            'latentstyles' ||
            'datastore' ||
            'generator' ||
            'xmlnstbl' ||
            'listoverridetable' ||
            'rsidtbl':
          state.skip = true;
        case 'shppict':
          state.skip = false;
        case 'pict':
          state
            ..picture = true
            ..skip = true;
          pictureWide = pictureHigh = 0;
        case 'pngblip' || 'jpegblip':
          pictureKnown = true;
        case 'emfblip' || 'wmetafile' || 'dibitmap':
          missing.add('Zeichnungen im Windows-Format (EMF, WMF)');
        case 'picwgoal':
          pictureWide = (value ?? 0) / 20;
        case 'pichgoal':
          pictureHigh = (value ?? 0) / 20;
        case 'bin':
          i += max(0, value ?? 0);
        case 'red':
          (red, colored) = ((value ?? 0).clamp(0, 255), true);
        case 'green':
          green = (value ?? 0).clamp(0, 255);
        case 'blue':
          blue = (value ?? 0).clamp(0, 255);
        case 'f':
          state.font = value ?? 0;
        case 'u':
          add(String.fromCharCode((value ?? 63) & 0xFFFF));
          state.fallback = state.bytes;
        case 'uc':
          state.bytes = (value ?? 1).clamp(0, 8);
        case 'b':
          state.bold = on;
        case 'i':
          state.italic = on;
        case 'ul':
          state.underline = on;
        case 'ulnone':
          state.underline = false;
        case 'strike':
          state.strike = on;
        case 'super':
          state.shift = on ? 1 : 0;
        case 'sub':
          state.shift = on ? -1 : 0;
        case 'nosupersub':
          state.shift = 0;
        case 'fs':
          state.size = (value ?? 24) / 2;
        case 'cf':
          state.color = value ?? 0;
        case 'plain':
          state
            ..bold = false
            ..italic = false
            ..underline = false
            ..strike = false
            ..size = 12
            ..color = 0
            ..shift = 0;
        case 'pard':
          state
            ..side = TextSide.left
            ..left = 0
            ..first = 0
            ..before = 0
            ..after = 0;
          inTable = false;
        case 'intbl':
          inTable = true;
        case 'qc':
          state.side = TextSide.center;
        case 'qr':
          state.side = TextSide.right;
        case 'qj':
          state.side = TextSide.justify;
        case 'ql':
          state.side = TextSide.left;
        case 'li':
          state.left = (value ?? 0) / 20;
        case 'fi':
          state.first = (value ?? 0) / 20;
        case 'sb':
          state.before = ((value ?? 0) / 20).clamp(0, 100);
        case 'sa':
          state.after = ((value ?? 0) / 20).clamp(0, 100);
        case 'trowd':
          edges = [];
        case 'cellx' when edges.length < 100:
          edges.add(value ?? 0);
        case 'cell':
          inCell.add(paragraph());
          cells.add(Cell(inCell));
          inCell = [];
        case 'row':
          if (cells.isNotEmpty) rows.add(cells);
          cells = [];
        case 'par' || 'sect' when !state.skip:
          if (inTable) {
            inCell.add(paragraph());
          } else {
            endTable();
            blocks.add(paragraph());
          }
        case 'page' when !state.skip:
          if (spans.isNotEmpty) blocks.add(paragraph());
          blocks.add(const PageBreak());
        case 'line':
          add('\n');
        case 'tab':
          add('\t');
        case 'bullet':
          add('•');
        case 'endash':
          add('–');
        case 'emdash':
          add('—');
        case 'lquote':
          add('‘');
        case 'rquote':
          add('’');
        case 'ldblquote':
          add('“');
        case 'rdblquote':
          add('”');
      }
    } else if (sign == '\n' || sign == '\r') {
      i++;
    } else {
      var end = i + 1;
      while (end < text.length && !r'\{}'.contains(text[end])) {
        if (text[end] == '\n' || text[end] == '\r') break;
        end++;
      }
      var part = text.substring(i, end);
      i = end;
      if (state.colors) {
        for (var j = ';'.allMatches(part).length; j > 0; j--) {
          colors.add(colored ? red << 16 | green << 8 | blue : null);
          red = green = blue = 0;
          colored = false;
        }
      } else if (state.fonts) {
        fonts[state.font] = '${fonts[state.font] ?? ''}$part';
      } else if (state.picture) {
        picture.write(part.trim());
      } else {
        if (state.fallback > 0) {
          final cut = min(state.fallback, part.length);
          state.fallback -= cut;
          part = part.substring(cut);
        }
        add(decodeWindows(part.codeUnits));
      }
    }
  }
  endTable();
  if (spans.isNotEmpty) blocks.add(paragraph());
  return Pages(blocks, missing: missing);
}

class _State {
  bool skip = false, fonts = false, colors = false, picture = false;
  bool bold = false, italic = false, underline = false, strike = false;
  double size = 12, left = 0, first = 0, before = 0, after = 0;
  int color = 0, font = 0, shift = 0, bytes = 1, fallback = 0;
  TextSide side = TextSide.left;

  _State copy() => _State()
    ..skip = skip
    ..fonts = fonts
    ..colors = colors
    ..picture = picture
    ..bold = bold
    ..italic = italic
    ..underline = underline
    ..strike = strike
    ..size = size
    ..left = left
    ..first = first
    ..before = before
    ..after = after
    ..color = color
    ..font = font
    ..shift = shift
    ..bytes = bytes
    ..side = side;
}

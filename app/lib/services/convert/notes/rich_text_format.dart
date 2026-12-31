import 'dart:typed_data';

import 'package:butterfly/services/convert/file_check.dart';
import 'package:butterfly/services/convert/notes/model.dart';

/// The small part of RTF that text boxes on Apple devices are made of. Font
/// sizes are multiplied by [scale]. Empty if there is no text.
List<ForeignLine> readRtf(Uint8List data, {double scale = 1}) {
  final source = decodeWindows(data);
  final colors = <int>[];
  final table = RegExp(r'\{\\colortbl([^}]*)\}').firstMatch(source)?.group(1);
  if (table != null) {
    for (final color in RegExp(
      r'\\red(\d+)\\green(\d+)\\blue(\d+)',
    ).allMatches(table)) {
      int part(int i) => int.parse(color.group(i)!) & 0xFF;
      colors.add(0xFF000000 | part(1) << 16 | part(2) << 8 | part(3));
    }
  }

  final lines = <(TextSide, List<ForeignRun>)>[(TextSide.left, [])];
  final text = StringBuffer();
  var side = TextSide.left;
  var bold = false, italic = false, underline = false, strike = false;
  var color = 2, size = 12.0, fallback = 1, skip = 0;
  void finish() {
    if (text.isEmpty) return;
    lines.last.$2.add(
      ForeignRun(
        text.toString(),
        size: size * scale,
        color: color >= 1 && color <= colors.length
            ? colors[color - 1]
            : 0xFF000000,
        bold: bold,
        italic: italic,
        underline: underline,
        strike: strike,
      ),
    );
    text.clear();
  }

  void newLine() {
    finish();
    lines.last = (side, lines.last.$2);
    lines.add((side, []));
  }

  final tokens = RegExp(
    r"\\([a-zA-Z]+)(-?\d*) ?|\\'([0-9a-fA-F]{2})|(\\\r?\n)|\\([^a-zA-Z0-9'])"
    r'|([^{}\\\r\n])|(\{(?:\\\*|\\(?:fonttbl|colortbl|stylesheet|listtable'
    r'|listoverridetable|listtext|info|pict)\b))|[{}]',
  );
  var at = 0;
  while (at < source.length) {
    final token = tokens.matchAsPrefix(source, at);
    if (token == null) {
      at++;
      continue;
    }
    if (token.group(7) != null) {
      // A list of fonts, colours and the like. No text of the box.
      var depth = 0;
      do {
        if (source[at] == r'\') {
          at++;
        } else if (source[at] == '{') {
          depth++;
        } else if (source[at] == '}') {
          depth--;
        }
        at++;
      } while (depth > 0 && at < source.length);
      continue;
    }
    at = token.end;
    final word = token.group(1);
    if (word != null) {
      final value = int.tryParse(token.group(2)!);
      final on = value != 0;
      switch (word) {
        case 'b':
          finish();
          bold = on;
        case 'i':
          finish();
          italic = on;
        case 'ul':
          finish();
          underline = on;
        case 'ulnone':
          finish();
          underline = false;
        case 'strike':
          finish();
          strike = on;
        case 'cf':
          finish();
          color = value ?? color;
        case 'fs' when value != null && value > 0:
          finish();
          size = value / 2;
        case 'par' || 'line':
          newLine();
        case 'pard' || 'ql':
          side = TextSide.left;
        case 'qc':
          side = TextSide.center;
        case 'qr':
          side = TextSide.right;
        case 'qj':
          side = TextSide.justify;
        case 'tab':
          text.write('\t');
        case 'uc':
          fallback = value ?? 1;
        case 'u' when value != null:
          text.writeCharCode(value & 0xFFFF);
          skip = fallback;
      }
      continue;
    }
    if (token.group(4) != null) {
      newLine();
      continue;
    }
    final hex = token.group(3), sign = token.group(5), plain = token.group(6);
    if (skip > 0 && (hex != null || plain != null)) {
      // The same letter once more for programs that do not know Unicode.
      skip--;
    } else if (hex != null) {
      text.write(
        decodeWindows(Uint8List.fromList([int.parse(hex, radix: 16)])),
      );
    } else if (plain != null) {
      text.write(plain);
    } else if (sign != null) {
      text.write(switch (sign) {
        '{' || '}' || r'\' => sign,
        '~' => '\u00a0',
        _ => '',
      });
    }
  }
  finish();
  lines.last = (side, lines.last.$2);

  bool blank((TextSide, List<ForeignRun>) line) =>
      line.$2.every((e) => e.text.trim().isEmpty);
  while (lines.isNotEmpty && blank(lines.first)) {
    lines.removeAt(0);
  }
  while (lines.isNotEmpty && blank(lines.last)) {
    lines.removeLast();
  }
  return [for (final (side, runs) in lines) ForeignLine(runs, side: side)];
}

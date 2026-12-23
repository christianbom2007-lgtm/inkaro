import 'dart:convert';

import 'package:butterfly/services/convert/code.dart';
import 'package:butterfly/services/convert/file_check.dart';
import 'package:butterfly/services/convert/model.dart';

/// A Jupyter notebook with its texts, code and saved results.
Pages readNotebook(String text) {
  final Object? json;
  try {
    json = jsonDecode(text);
  } on FormatException {
    throw const ImportRefused('Das ist kein gültiges Jupyter-Notizbuch.');
  }
  if (json is! Map || json['cells'] is! List) {
    throw const ImportRefused('Das ist kein gültiges Jupyter-Notizbuch.');
  }
  String join(Object? value) =>
      value is List ? value.whereType<String>().join() : '${value ?? ''}';
  final blocks = <Block>[];
  for (final cell in (json['cells'] as List).whereType<Map>()) {
    final source = join(cell['source']);
    if (cell['cell_type'] != 'code') {
      blocks.addAll(_markdown(source));
      continue;
    }
    final lines = colourCode(source, 'py');
    for (final (i, line) in lines.indexed) {
      blocks.add(
        Para(
          [if (line.isEmpty) const Span(' ', mono: true, size: 9), ...line],
          left: 6,
          line: 1.12,
          fill: 0xF1F4FA,
          before: i == 0 ? 8 : 0,
        ),
      );
    }
    blocks.add(const Para([Span('', size: 4)]));
    for (final result
        in (cell['outputs'] is List ? cell['outputs'] as List : const [])
            .whereType<Map>()) {
      final data = result['data'];
      final image = data is Map
          ? join(data['image/png'] ?? data['image/jpeg'])
          : '';
      if (image.isNotEmpty) {
        try {
          final bytes = base64Decode(image.replaceAll(RegExp(r'\s'), ''));
          blocks.add(Para([Span.picture(Picture(bytes))], after: 6));
          continue;
        } on FormatException {
          // Then the text beside it.
        }
      }
      final said =
          (result['text'] != null
                  ? join(result['text'])
                  : data is Map
                  ? join(data['text/plain'])
                  : join(result['traceback']))
              .replaceAll(RegExp('\u001b\\[[0-9;]*m'), '');
      for (final line in said.trimRight().split('\n').take(2000)) {
        blocks.add(
          Para([
            Span(
              line.isEmpty ? ' ' : line,
              mono: true,
              size: 8.5,
              color: 0x4A5263,
            ),
          ], left: 6),
        );
      }
    }
  }
  return Pages(blocks, left: 48, right: 48, top: 48, bottom: 48);
}

List<Block> _markdown(String text) {
  final result = <Block>[];
  var code = false;
  for (final line in text.split('\n')) {
    if (line.trimLeft().startsWith('```')) {
      code = !code;
      continue;
    }
    final head = RegExp(r'^(#{1,6})\s+(.*)').firstMatch(line);
    final item = RegExp(r'^(\s*)([-*+]|\d+[.)])\s+(.*)').firstMatch(line);
    if (code) {
      result.add(
        Para([Span(line.isEmpty ? ' ' : line, mono: true, size: 9)], left: 6),
      );
    } else if (head != null) {
      result.add(
        Para(
          [
            Span(
              head[2]!,
              bold: true,
              size: const [
                20.0,
                16.0,
                14.0,
                12.0,
                11.0,
                11.0,
              ][head[1]!.length - 1],
            ),
          ],
          before: 10,
          after: 4,
          keep: true,
        ),
      );
    } else if (item != null) {
      result.add(
        Para(
          _marks(item[3]!),
          left: 18 + item[1]!.length * 6.0,
          first: -14,
          bullet: item[2]!.length == 1 ? '•' : item[2],
        ),
      );
    } else {
      result.add(Para(_marks(line), after: line.isEmpty ? 0 : 2));
    }
  }
  return result;
}

List<Span> _marks(String text) {
  final result = <Span>[];
  var at = 0;
  for (final match in RegExp(
    r'\*\*([^*]+)\*\*|\*([^*\s][^*]*)\*|`([^`]+)`',
  ).allMatches(text)) {
    if (match.start > at) result.add(Span(text.substring(at, match.start)));
    at = match.end;
    if (match[1] != null) result.add(Span(match[1]!, bold: true));
    if (match[2] != null) result.add(Span(match[2]!, italic: true));
    if (match[3] != null) result.add(Span(match[3]!, mono: true, size: 10));
  }
  if (at < text.length) result.add(Span(text.substring(at)));
  return result;
}

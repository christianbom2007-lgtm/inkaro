import 'dart:math';

import 'package:butterfly/services/convert/code.dart';
import 'package:butterfly/services/run/runner.dart';

/// A program on a page, with what it said when it last ran.
class CodeNote {
  static const maxLength = 20000, _mostColumns = 92, _mostOutput = 60;
  static const _size = 13.0, _line = 19.0, _column = _size * .60009765625;
  static const _edge = 16.0;

  final CodeLanguage language;
  final String source;

  /// Null leaves the output away.
  final String? output;
  final String? problem;
  const CodeNote({
    this.language = CodeLanguage.python,
    this.source = '',
    this.output,
    this.problem,
  });

  /// Null if there is no program in it.
  static CodeNote? fromJson(Object? json) {
    if (json is! Map) return null;
    String? text(String key) => switch (json[key]) {
      final String text when text.length <= 60000 => text,
      _ => null,
    };
    final source = text('q');
    if (source == null || source.length > maxLength) return null;
    return CodeNote(
      language: json['l'] == 'js'
          ? CodeLanguage.javascript
          : CodeLanguage.python,
      source: source,
      output: text('a'),
      problem: text('p'),
    );
  }

  Map<String, dynamic> toJson() => {
    'l': language.extension,
    'q': source,
    'a': ?output,
    'p': ?problem,
  };

  static const _dark = {
    0x7A3EC4: '#c9a0ff',
    0x2B7A3D: '#9fdc9a',
    0x7C8494: '#8d96a6',
    0xB3541E: '#ffb27a',
    0x1F62B5: '#8fbcff',
  };

  static String colourOf(int? colour, bool dark) => colour == null
      ? (dark ? '#dfe3ec' : '#20242c')
      : dark
      ? _dark[colour] ?? '#dfe3ec'
      : '#${colour.toRadixString(16).padLeft(6, '0')}';

  /// Text in columns. Letters outside the plain ones may be two wide.
  static int _width(String text) => text.runes.fold(
    0,
    (sum, e) => sum + (e >= 0x1100 && (e < 0x2000 || e > 0x2e7f) ? 2 : 1),
  );

  static List<String> _cut(String text, [int columns = _mostColumns]) {
    if (_width(text) <= columns) return [text];
    final result = <String>[], part = StringBuffer();
    var width = 0;
    for (final rune in text.runes) {
      final char = String.fromCharCode(rune), more = _width(char);
      if (width + more > columns) {
        result.add('$part');
        part.clear();
        width = 0;
      }
      part.write(char);
      width += more;
    }
    return result..add('$part');
  }

  static String _escape(String text) => text
      .replaceAll(RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f\ufffe\uffff]'), '\ufffd')
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      // Several blanks would otherwise become one.
      .replaceAll(' ', '\u00a0');

  static String _n(double value) => value == value.roundToDouble()
      ? '${value.round()}'
      : value.toStringAsFixed(2);

  /// The picture and its size. Everything typed gets into it as escaped text
  /// only.
  ({String svg, double width, double height}) toSvg({required bool dark}) {
    final texts = StringBuffer();
    var y = _edge + 14, widest = 0;
    void write(String text, int column, double y, String colour, bool bold) {
      // Blanks at the start would be dropped when it is drawn.
      final shown = text.trimLeft();
      if (shown.isEmpty) return;
      column += text.length - shown.length;
      texts.write(
        '<text x="${_n(_edge + column * _column)}" y="${_n(y)}" '
        'font-size="${_n(_size)}" font-family="RobotoMono"'
        '${bold ? ' font-weight="700"' : ''} fill="$colour">'
        '${_escape(shown.trimRight())}</text>',
      );
    }

    final lines = colourCode(
      source.trimRight().replaceAll('\t', '    '),
      language.extension,
    );
    final gutter = '${lines.length}'.length + 2;
    final quiet = dark ? '#6f7888' : '#8b93a1';
    for (final (i, line) in lines.indexed) {
      write('${i + 1}'.padLeft(gutter - 2), 0, y, quiet, false);
      var column = 0;
      for (final span in line) {
        final colour = colourOf(span.color, dark);
        for (final rune in _pieces(span.text, column)) {
          if (rune.newLine) y += _line;
          write(rune.text, gutter + rune.column, y, colour, span.bold);
          column = rune.column + _width(rune.text);
          widest = max(widest, gutter + column);
        }
      }
      y += _line;
    }
    final said = <(String, String)>[
      for (final line in _cutAll(output)) (line, colourOf(null, dark)),
      for (final line in _cutAll(problem)) (line, dark ? '#ff9d8a' : '#b3261e'),
    ];
    double? split;
    if (said.isNotEmpty) {
      split = y - 6;
      y += 32;
      write('AUSGABE', 0, split + 19, quiet, false);
      for (final (text, colour) in said) {
        write(text, 0, y, colour, false);
        widest = max(widest, _width(text));
        y += _line;
      }
    }
    final width = max(260.0, widest * _column + 2 * _edge);
    final height = y - _line + _edge;
    final edge = dark ? '#3a3f4a' : '#cfd5df';
    return (
      svg:
          '<svg xmlns="http://www.w3.org/2000/svg" width="${_n(width)}" '
          'height="${_n(height)}" viewBox="0 0 ${_n(width)} ${_n(height)}">'
          '<rect x="0.5" y="0.5" width="${_n(width - 1)}" '
          'height="${_n(height - 1)}" rx="12" '
          'fill="${dark ? '#17191e' : '#f7f8fb'}" stroke="$edge"/>'
          '${split == null ? '' : '<path d="M0.5 ${_n(split)}H${_n(width - 0.5)}" stroke="$edge" fill="none"/>'}'
          '$texts</svg>',
      width: width,
      height: height,
    );
  }

  static List<String> _cutAll(String? text) {
    if (text == null || text.trim().isEmpty) return const [];
    final all = text.trimRight().replaceAll('\t', '    ').split('\n');
    final result = <String>[
      for (final line in all.take(_mostOutput)) ..._cut(line),
    ];
    final more = max(all.length, result.length) - _mostOutput;
    return more <= 0
        ? result
        : [
            ...result.take(_mostOutput),
            '… und $more weitere ${more == 1 ? 'Zeile' : 'Zeilen'}',
          ];
  }

  /// [text] from [column] on, continued on new lines where it gets too long.
  static Iterable<({String text, int column, bool newLine})> _pieces(
    String text,
    int column,
  ) sync* {
    final part = StringBuffer();
    var from = column, at = column, fresh = false;
    for (final rune in text.runes) {
      final char = String.fromCharCode(rune), more = _width(char);
      if (at + more > _mostColumns) {
        if (part.isNotEmpty) {
          yield (text: '$part', column: from, newLine: fresh);
        }
        part.clear();
        from = at = 4;
        fresh = true;
      }
      part.write(char);
      at += more;
    }
    if (part.isNotEmpty) yield (text: '$part', column: from, newLine: fresh);
  }
}

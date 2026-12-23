import 'package:butterfly/services/convert/model.dart';

/// Source code with numbered lines and colours. It is only read, never run.
Pages readCode(String text, String name) {
  final extension = name.contains('.')
      ? name.split('.').last.toLowerCase()
      : '';
  final lines = colourCode(
    text.replaceAll('\r\n', '\n').replaceAll('\r', '\n'),
    extension,
  );
  while (lines.isNotEmpty && lines.last.isEmpty) {
    lines.removeLast();
  }
  final digits = '${lines.length}'.length;
  return Pages(
    [
      Para([Span(name, bold: true, size: 13)], after: 10, keep: true),
      for (final (i, line) in lines.indexed)
        Para(
          [
            // Keeps the size of the number on an empty line as well.
            if (line.isEmpty) const Span(' ', mono: true, size: 9),
            ...line,
          ],
          left: 12 + digits * 5.6,
          first: -(12 + digits * 5.6),
          bullet: '${i + 1}'.padLeft(digits),
          line: 1.12,
        ),
    ],
    left: 40,
    right: 36,
    top: 42,
    bottom: 42,
  );
}

const _words = {
  'c':
      'auto break case char const continue default do double else enum extern '
      'float for goto if inline int long register return short signed sizeof '
      'static struct switch typedef union unsigned void volatile while include '
      'define ifdef ifndef endif pragma bool true false NULL nullptr class '
      'public private protected virtual template typename namespace using new '
      'delete this throw try catch operator override final string vector var '
      'let fn func function mut impl trait pub use mod match loop where self '
      'Self crate async await move package import interface map chan defer go '
      'range select type extends implements instanceof super throws transient '
      'synchronized native strictfp boolean byte null undefined abstract '
      'readonly declare export from of in as is yield constructor get set '
      'late required part library mixin extension sealed record foreach '
      'internal partial params ref out lock event delegate when fun val object '
      'companion data suspend init guard some any print println',
  'py':
      'and as assert async await break class continue def del elif else except '
      'finally for from global if import in is lambda nonlocal not or pass '
      'raise return try while with yield True False None self match case print '
      'end then do local function fi esac done echo export elif require module '
      'unless until begin rescue ensure library',
  'sql':
      'select from where and or not in is null as on join left right inner '
      'outer full cross group by order having limit offset insert into values '
      'update set delete create table view index drop alter add column primary '
      'key foreign references unique check default constraint distinct union '
      'all exists between like case when then else end begin commit rollback '
      'grant revoke with recursive over partition int integer varchar char '
      'text date timestamp decimal numeric boolean if trigger procedure '
      'function returns return asc desc count sum avg min max',
};

const _keyword = 0x7A3EC4,
    _string = 0x2B7A3D,
    _comment = 0x7C8494,
    _number = 0xB3541E,
    _name = 0x1F62B5;

List<List<Span>> colourCode(String text, String extension) {
  final hash = {
    'py',
    'rb',
    'sh',
    'bash',
    'r',
    'yaml',
    'yml',
    'toml',
    'ini',
    'pl',
    'ps1',
    'jl',
    'conf',
    'env',
    'ipynb',
    'cmake',
    'dockerfile',
    'make',
    'mk',
  }.contains(extension);
  final markup = {
    'html',
    'htm',
    'xml',
    'svg',
    'vue',
    'xhtml',
    'xsd',
    'xsl',
  }.contains(extension);
  final sql = extension == 'sql', tex = extension == 'tex' || extension == 'm';
  final plain = {'json', 'css', 'scss', 'log'}.contains(extension);
  final words = plain || markup
      ? const <String>{'true', 'false', 'null'}
      : _words[sql
                ? 'sql'
                : hash
                ? 'py'
                : 'c']!
            .split(' ')
            .toSet();
  final pattern = RegExp(
    [
      if (markup) r'(?<comment><!--[\s\S]*?(?:-->|$))',
      if (hash) r'(?<comment>#[^\n]*)',
      if (sql) r'(?<comment>--[^\n]*|/\*[\s\S]*?(?:\*/|$))',
      if (tex) r'(?<comment>%[^\n]*)',
      if (!markup && !hash && !sql && !tex)
        r'(?<comment>//[^\n]*|/\*[\s\S]*?(?:\*/|$))',
      if (hash)
        r'(?<long>"""[\s\S]*?(?:"""|$)|'
            "'''"
            r"[\s\S]*?(?:'''|$))",
      r'(?<string>"(?:[^"\\\n]|\\.)*"?|'
          r"'(?:[^'\\\n]|\\.)*'?|`(?:[^`\\]|\\.)*`?)",
      if (markup) r'(?<tag></?[A-Za-z][\w:-]*|/?>)',
      if (tex) r'(?<tag>\\[A-Za-z]+)',
      r'(?<number>\b\d[\w.]*\b)',
      r'(?<word>[A-Za-z_]\w*)',
    ].join('|'),
  );
  final lines = <List<Span>>[[]];
  void add(String part, [int? color, bool bold = false]) {
    for (final (i, piece) in part.split('\n').indexed) {
      if (i > 0) lines.add([]);
      if (piece.isEmpty) continue;
      lines.last.add(
        Span(piece, mono: true, size: 9, color: color, bold: bold),
      );
    }
  }

  var at = 0;
  for (final match in pattern.allMatches(text)) {
    if (match.start > at) add(text.substring(at, match.start));
    at = match.end;
    final part = match[0]!;
    bool has(String name) =>
        match.groupNames.contains(name) && match.namedGroup(name) != null;
    if (has('comment')) {
      add(part, _comment);
    } else if (has('string') || has('long')) {
      add(part, _string);
    } else if (has('tag')) {
      add(part, _name);
    } else if (has('number')) {
      add(part, _number);
    } else if (words.contains(sql ? part.toLowerCase() : part)) {
      add(part, _keyword, true);
    } else if (!markup &&
        at < text.length &&
        text.codeUnitAt(at) == 0x28 /* ( */ ) {
      add(part, _name);
    } else {
      add(part);
    }
  }
  if (at < text.length) add(text.substring(at));
  return lines;
}

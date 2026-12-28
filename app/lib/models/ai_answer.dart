import 'dart:convert';

/// What somebody wants to get back from an AI.
enum AiTask {
  marks('Markierungen', 'Wichtige Stellen im Skript anstreichen'),
  sheet('Lernzettel', 'Das Wichtigste auf eigenen Seiten'),
  cards('Karteikarten', 'Fragen und Antworten zum Lernen');

  final String label, hint;
  const AiTask(this.label, this.hint);

  String get heading => label.toUpperCase();
}

/// The first line of every prompt, to recognise one that was pasted instead of
/// the answer.
const _promptStart = 'Hilf mir beim Lernen mit meinen Notizen.';

bool isAiPrompt(String text) => text.trimLeft().startsWith(_promptStart);

/// What to ask an AI. The app sends nothing itself, the person takes this text
/// to an AI of their choice. Without [text] the AI gets the PDF from them.
String aiPrompt({
  required Set<AiTask> tasks,
  required String title,
  String? text,
}) {
  final wanted = [
    for (final task in AiTask.values)
      if (tasks.contains(task)) task,
  ];
  // Longer than any row of these signs in the notes.
  final ticks = RegExp('`{3,}')
      .allMatches(text ?? '')
      .fold('```', (all, e) => e[0]!.length >= all.length ? '${e[0]}`' : all);
  return [
    _promptStart,
    '',
    'Ein Programm liest deine Antwort ein. Halte dich deshalb genau an diese '
        'Form:',
    '- Schreibe die ganze Antwort in einen einzigen Codeblock, ohne Text '
        'davor oder danach.',
    '- Benutze nur Inhalte aus den Notizen. Ist etwas unklar oder offenbar '
        'falsch, schreibe es dazu.',
    '- Schreibe in der Sprache der Notizen.',
    '- Schreibe Formeln mit einfachen Zeichen wie x², √(a+b), a/b, ≤, Σ. '
        'Kein LaTeX, keine Tabellen.',
    '- Der Codeblock enthält ${wanted.length == 1 ? 'diesen Abschnitt' : 'diese Abschnitte in dieser Reihenfolge'}:',
    for (final task in wanted) ...[
      '',
      '# ${task.heading}',
      ...switch (task) {
        AiTask.marks => const [
          'Eine Zeile für jede wichtige Stelle, höchstens drei auf einer '
              'Seite. Das Zitat steht Wort für Wort so in den Notizen, ohne '
              'Auslassungen, und ist höchstens einen Satz lang:',
          '- Seite 3: "wörtliches Zitat"',
        ],
        AiTask.sheet => const [
          'Eine Zusammenfassung zum Lernen, mit ## für Überschriften, - für '
              'Stichpunkte und **fett** für Fachbegriffe.',
        ],
        AiTask.cards => const [
          'Für jede Karte eine kurze Frage und eine knappe Antwort, dazwischen '
              'eine leere Zeile:',
          'F: Frage',
          'A: Antwort',
        ],
      },
    ],
    '',
    if (text == null)
      'Die Notizen „${title.trim()}“ hängen als PDF an. Die Seitenzahl ist die '
          'Nummer der Seite in dieser Datei.'
    else ...[
      'Hier sind die Notizen „${title.trim()}“. Steht dort ein Verweis auf '
          'Handschrift oder Bilder und habe ich ein PDF angehängt, lies diese '
          'Seiten darin.',
      '',
      ticks,
      text.trim(),
      ticks,
    ],
  ].join('\n');
}

/// A place worth marking.
class AiMark {
  /// Counted from 1, as in the PDF of the notebook.
  final int? page;
  final String quote;
  const AiMark(this.page, this.quote);
}

class AiCard {
  final String question, answer;
  const AiCard(this.question, this.answer);
}

/// A piece of text with one look.
class AiSpan {
  final String text;
  final bool bold, italic;
  const AiSpan(this.text, {this.bold = false, this.italic = false});
}

/// A paragraph, a heading or a point of a list.
class AiBlock {
  /// 1 to 3 for a heading, otherwise 0.
  final int heading;

  /// How deep in a list, 0 for the first level. Null outside of lists.
  final int? depth;

  /// What stands in front of a point of a list.
  final String bullet;
  final List<AiSpan> spans;
  const AiBlock(this.spans, {this.heading = 0, this.depth, this.bullet = ''});

  String get text => spans.map((e) => e.text).join();
}

/// The answer of an AI, taken apart. It only ever becomes text and marker
/// strokes, nothing in it is carried out.
class AiAnswer {
  static const maxLength = 400000;
  static const _most = 1000;

  final List<AiMark> marks;
  final List<AiBlock> sheet;
  final List<AiCard> cards;
  const AiAnswer({
    this.marks = const [],
    this.sheet = const [],
    this.cards = const [],
  });

  bool get isEmpty => marks.isEmpty && sheet.isEmpty && cards.isEmpty;

  /// Reads generously: copied from a chat the signs for headings and lists are
  /// often missing, and not every AI keeps to the form.
  static AiAnswer parse(String source) {
    if (source.length > maxLength) source = source.substring(0, maxLength);
    final lines = const LineSplitter().convert(
      source.replaceAll(RegExp('[\u200b\u2060\ufeff]'), ''),
    );
    final parts = <AiTask, List<String>>{};
    final before = <String>[];
    AiTask? now;
    for (final line in lines) {
      if (line.trimLeft().startsWith('```')) continue;
      if (_taskOf(line) case final task?) {
        now = task;
        parts[task] ??= [];
      } else {
        (now == null ? before : parts[now]!).add(line);
      }
    }
    if (parts.isEmpty) {
      // Without any heading the lines themselves tell what they are.
      final cards = _cards(before);
      if (cards.isNotEmpty) return AiAnswer(cards: cards);
      final marks = _marks(before, strict: true);
      return marks.isNotEmpty
          ? AiAnswer(marks: marks)
          : AiAnswer(sheet: _blocks(before));
    }
    return AiAnswer(
      marks: _marks(parts[AiTask.marks] ?? const []),
      sheet: _blocks(parts[AiTask.sheet] ?? const []),
      cards: _cards(parts[AiTask.cards] ?? const []),
    );
  }

  static AiTask? _taskOf(String line) {
    final word = line
        .replaceAll(RegExp(r'[^\p{L}]+', unicode: true), ' ')
        .trim()
        .toUpperCase();
    for (final task in AiTask.values) {
      if (word == task.heading) return task;
    }
    return null;
  }

  static final _page = RegExp(
    r'^(?:\(|\[)?(?:Seite|S\.|S|Page|P\.)\s*(\d{1,5})(?:\)|\])?\s*[:,.–—-]?\s*',
    caseSensitive: false,
  );
  static final _bullet = RegExp(r'^\s*(?:[-*+•–]|\d{1,3}[.)])\s+');
  static const _open = '"„“”«»‚‘’\'', _close = '"“”«»‘’\'';

  static List<AiMark> _marks(List<String> lines, {bool strict = false}) {
    final marks = <AiMark>[], seen = <String>{};
    for (final raw in lines) {
      var line = raw.replaceFirst(_bullet, '').replaceAll('**', '').trim();
      final match = _page.firstMatch(line);
      if (match != null) line = line.substring(match.end).trim();
      if (strict && match == null) continue;
      if (line.isEmpty) continue;
      // A remark behind the quote does not belong to it.
      if (_open.contains(line[0])) {
        final end = line.lastIndexOf(RegExp('[$_close]'));
        line = line.substring(1, end > 0 ? end : line.length);
      } else if (match == null && !_bullet.hasMatch(raw)) {
        continue;
      }
      line = line.trim();
      final page = int.tryParse(match?[1] ?? '');
      if (line.isEmpty || !seen.add('$page $line')) continue;
      marks.add(AiMark(page, line));
      if (marks.length == _most) break;
    }
    return marks;
  }

  static final _question = RegExp(
    r'^(?:F|Frage|Q|Question|Vorderseite)\s*\d{0,4}\s*[:.]\s+(.*)$',
    caseSensitive: false,
  );
  static final _answer = RegExp(
    r'^(?:A|Antwort|Answer|Rückseite)\s*\d{0,4}\s*[:.]\s*(.*)$',
    caseSensitive: false,
  );

  static List<AiCard> _cards(List<String> lines) {
    final cards = <AiCard>[], seen = <String>{};
    final question = <String>[], answer = <String>[];
    var answering = false;
    void finish() {
      final q = plainText(question.join(' '));
      final a = answer.join('\n').trim();
      if (q.isNotEmpty &&
          a.isNotEmpty &&
          cards.length < _most &&
          seen.add(sameQuestion(q))) {
        cards.add(AiCard(q, a));
      }
      question.clear();
      answer.clear();
      answering = false;
    }

    for (final raw in lines) {
      // Labels often come in bold or as a point of a list.
      final line = raw
          .replaceFirst(
            RegExp(r'^\s*(?:#{1,6}\s+|[-*+•]\s+|\d{1,3}[.)]\s+)'),
            '',
          )
          .replaceFirstMapped(
            RegExp(r'^\s*(?:\*\*|__)([^*_]{1,20}?)(:?)(?:\*\*|__)\s*(:?)'),
            (e) => '${e[1]}${e[2]}${e[3]} ',
          )
          .trim();
      if (_question.firstMatch(line) case final match?) {
        finish();
        question.add(match[1]!);
      } else if (_answer.firstMatch(line) case final match?
          when question.isNotEmpty && !answering) {
        answering = true;
        answer.add(match[1]!);
      } else if (answering) {
        if (RegExp(r'^\s*(?:-{3,}|\*{3,}|_{3,})\s*$').hasMatch(raw)) continue;
        answer.add(raw.trimRight());
      } else if (question.isNotEmpty) {
        question.add(raw.trim());
      }
    }
    finish();
    return cards;
  }

  /// The blocks of a text in Markdown, as far as it fits on paper.
  static List<AiBlock> blocksOf(String text) =>
      _blocks(const LineSplitter().convert(text));

  static List<AiBlock> _blocks(List<String> lines) {
    final blocks = <AiBlock>[], open = <String>[];
    void finish() {
      if (open.isEmpty) return;
      blocks.add(AiBlock(spansOf(open.join(' '))));
      open.clear();
    }

    for (final raw in lines) {
      final line = raw.replaceAll('\t', '    ').trimRight();
      final text = line.trim();
      if (text.isEmpty ||
          RegExp(r'^(?:-{3,}|\*{3,}|_{3,}|={3,})$').hasMatch(text)) {
        finish();
        continue;
      }
      if (RegExp(r'^(#{1,6})\s+(.*)$').firstMatch(text) case final match?) {
        finish();
        final title = plainText(match[2]!);
        if (title.isEmpty) continue;
        blocks.add(
          AiBlock([
            AiSpan(title, bold: true),
          ], heading: match[1]!.length.clamp(1, 3)),
        );
        continue;
      }
      if (RegExp(r'^(\s*)([-*+•–]|\d{1,3}[.)])\s+(.*)$').firstMatch(line)
          case final match?) {
        finish();
        final sign = match[2]!;
        blocks.add(
          AiBlock(
            spansOf(match[3]!),
            depth: (match[1]!.length / 2).floor().clamp(0, 4),
            bullet: RegExp(r'\d').hasMatch(sign) ? sign : '•',
          ),
        );
        continue;
      }
      if (text.startsWith('|')) {
        finish();
        final cells = [
          for (final cell in text.split('|'))
            if (cell.trim().isNotEmpty) cell.trim(),
        ];
        // The line below the head of a table.
        if (cells.every((e) => RegExp(r'^:?-+:?$').hasMatch(e))) continue;
        blocks.add(AiBlock(spansOf(cells.join('  |  ')), depth: 0));
        continue;
      }
      open.add(text.replaceFirst(RegExp(r'^>\s?'), ''));
    }
    finish();
    return blocks;
  }

  static final _inline = RegExp(
    r'\*\*(?=\S)(.+?)(?<=\S)\*\*|__(?=\S)(.+?)(?<=\S)__|'
    r'(?<![*\w])\*(?=[^\s*])([^*]+?)(?<=\S)\*(?![*\w])|`([^`]+)`',
  );

  static List<AiSpan> spansOf(String text) {
    text = plainMath(text);
    final spans = <AiSpan>[];
    var end = 0;
    for (final match in _inline.allMatches(text)) {
      if (match.start > end) {
        spans.add(AiSpan(text.substring(end, match.start)));
      }
      if (match[1] ?? match[2] case final bold?) {
        spans.add(AiSpan(bold.replaceAll('`', ''), bold: true));
      } else if (match[3] case final italic?) {
        spans.add(AiSpan(italic, italic: true));
      } else {
        spans.add(AiSpan(match[4]!));
      }
      end = match.end;
    }
    if (end < text.length) spans.add(AiSpan(text.substring(end)));
    return spans;
  }

  /// [text] without the signs of Markdown.
  static String plainText(String text) =>
      spansOf(text)
          .map((e) => e.text)
          .join()
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
}

/// Tells cards apart, whatever small differences there are in writing.
String sameQuestion(String question) => question
    .toLowerCase()
    .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
    .trim();

const _signs = {
  'cdot': '·', 'times': '×', 'div': '÷', 'pm': '±', 'mp': '∓', 'ast': '∗', //
  'leq': '≤', 'le': '≤', 'geq': '≥', 'ge': '≥', 'neq': '≠', 'ne': '≠',
  'approx': '≈', 'equiv': '≡', 'sim': '∼', 'propto': '∝', 'infty': '∞',
  'to': '→', 'rightarrow': '→', 'leftarrow': '←', 'Rightarrow': '⇒',
  'implies': '⇒', 'Leftrightarrow': '⇔', 'iff': '⇔', 'mapsto': '↦',
  'in': '∈', 'notin': '∉', 'subset': '⊂', 'subseteq': '⊆', 'cup': '∪',
  'cap': '∩', 'emptyset': '∅', 'forall': '∀', 'exists': '∃', 'neg': '¬',
  'land': '∧', 'lor': '∨', 'sum': 'Σ', 'prod': 'Π', 'int': '∫',
  'partial': '∂', 'nabla': '∇', 'ldots': '…', 'dots': '…', 'cdots': '⋯',
  'alpha': 'α', 'beta': 'β', 'gamma': 'γ', 'delta': 'δ', 'epsilon': 'ε',
  'varepsilon': 'ε', 'zeta': 'ζ', 'eta': 'η', 'theta': 'θ', 'iota': 'ι',
  'kappa': 'κ', 'lambda': 'λ', 'mu': 'μ', 'nu': 'ν', 'xi': 'ξ', 'pi': 'π',
  'rho': 'ρ', 'sigma': 'σ', 'tau': 'τ', 'phi': 'φ', 'varphi': 'φ',
  'chi': 'χ', 'psi': 'ψ', 'omega': 'ω', 'Gamma': 'Γ', 'Delta': 'Δ',
  'Theta': 'Θ', 'Lambda': 'Λ', 'Pi': 'Π', 'Sigma': 'Σ', 'Phi': 'Φ',
  'Psi': 'Ψ', 'Omega': 'Ω', 'circ': '°', 'quad': ' ', 'qquad': ' ',
  'left': '', 'right': '', 'displaystyle': '', 'limits': '',
};
const _above = {
  '0': '⁰', '1': '¹', '2': '²', '3': '³', '4': '⁴', '5': '⁵', '6': '⁶', //
  '7': '⁷', '8': '⁸', '9': '⁹', '+': '⁺', '-': '⁻', '(': '⁽', ')': '⁾',
  'n': 'ⁿ', 'i': 'ⁱ',
};
const _below = {
  '0': '₀', '1': '₁', '2': '₂', '3': '₃', '4': '₄', '5': '₅', '6': '₆', //
  '7': '₇', '8': '₈', '9': '₉', '+': '₊', '-': '₋', '(': '₍', ')': '₎',
};

/// Formulas in the way of LaTeX, which many AIs use in spite of everything,
/// become text that can be read. A picture of a page shows no set formulas.
String plainMath(String text) => text.replaceAllMapped(
  RegExp(
    r'\$\$(.+?)\$\$|\\\((.+?)\\\)|\\\[(.+?)\\\]|'
    // A price is no formula.
    r'(?<![\\\w$])\$(?=[^\s$])([^$\n]+?)(?<=[^\s\\])\$(?![\d$])',
  ),
  (match) => _formula(match[1] ?? match[2] ?? match[3] ?? match[4]!),
);

String _formula(String tex) {
  String group(String value) =>
      RegExp(r'^[\p{L}\p{N}]+$', unicode: true).hasMatch(value)
      ? value
      : '($value)';
  var before = '';
  // From the inside to the outside.
  for (var i = 0; i < 20 && before != tex; i++) {
    before = tex;
    tex = tex
        .replaceAllMapped(
          RegExp(
            r'\\(?:text|mathrm|mathbf|mathit|mathbb|operatorname|vec|bar|overline)\s*\{([^{}]*)\}',
          ),
          (e) => e[1]!,
        )
        .replaceAllMapped(
          RegExp(r'\\[dt]?frac\s*\{([^{}]*)\}\s*\{([^{}]*)\}'),
          (e) => '${group(e[1]!)}/${group(e[2]!)}',
        )
        .replaceAllMapped(
          RegExp(r'\\sqrt\s*\{([^{}]*)\}'),
          (e) => '√${group(e[1]!)}',
        )
        .replaceAllMapped(RegExp(r'([\^_])\{([^{}\\]*)\}'), (e) {
          final set = e[1] == '^' ? _above : _below;
          final signs = e[2]!.split('');
          return signs.isNotEmpty && signs.every(set.containsKey)
              ? signs.map((e) => set[e]).join()
              : '${e[1]}${group(e[2]!)}';
        });
  }
  return tex
      .replaceAllMapped(RegExp(r'\\([A-Za-z]+)'), (e) => _signs[e[1]] ?? e[1]!)
      .replaceAllMapped(
        RegExp(r'([\^_])([0-9n+\-])'),
        (e) => (e[1] == '^' ? _above : _below)[e[2]] ?? e[0]!,
      )
      .replaceAll(RegExp(r'\^°|\^\(°\)'), '°')
      .replaceAll(RegExp(r'\\[,;:! ]'), ' ')
      .replaceAllMapped(RegExp(r'\\([%&#_{}$])'), (e) => e[1]!)
      .replaceAll(RegExp(' {2,}'), ' ')
      .trim();
}

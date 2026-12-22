import 'dart:math';

import 'package:butterfly/services/calculator.dart';
import 'package:butterfly/services/calculator_tools.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// What the opened calculator can do besides reckoning.
enum CalculatorMode {
  basic('Rechnen', PhosphorIconsLight.calculator),
  equation('Gleichungen', PhosphorIconsLight.equals),
  function('Funktion', PhosphorIconsLight.function),
  statistics('Statistik', PhosphorIconsLight.chartBar),
  distribution('Verteilung', PhosphorIconsLight.waveSine),
  matrix('Matrix', PhosphorIconsLight.gridNine),
  vector('Vektor', PhosphorIconsLight.arrowUpRight),
  complex('Komplex', PhosphorIconsLight.infinity),
  base('Zahlensysteme', PhosphorIconsLight.binary),
  units('Einheiten', PhosphorIconsLight.ruler),
  constants('Konstanten', PhosphorIconsLight.atom),
  memory('Speicher', PhosphorIconsLight.floppyDisk);

  final String title;
  final IconData icon;
  const CalculatorMode(this.title, this.icon);
}

/// Everything that was typed. It outlives closing the calculator.
class CalculatorInputs {
  final _fields = <String, TextEditingController>{};
  final choices = <String, Object>{};
  final variables = <String, CalculatorValue>{};

  TextEditingController field(String name, [String text = '']) =>
      _fields.putIfAbsent(name, () => TextEditingController(text: text));

  T choice<T extends Object>(String name, T normal) =>
      choices[name] as T? ?? normal;
}

class CalculatorPanel extends StatefulWidget {
  final CalculatorMode mode;
  final CalculatorInputs inputs;
  final AngleUnit unit;
  final CalculatorValue? answer;

  /// Puts text into the line of the calculator.
  final ValueChanged<String> onInsert;

  const CalculatorPanel({
    super.key,
    required this.mode,
    required this.inputs,
    required this.unit,
    required this.answer,
    required this.onInsert,
  });

  @override
  State<CalculatorPanel> createState() => _CalculatorPanelState();
}

class _CalculatorPanelState extends State<CalculatorPanel> {
  CalculatorInputs get _in => widget.inputs;

  double _number(String name, {double? empty = 0}) {
    final text = _in.field(name).text.trim();
    if (text.isEmpty) {
      return empty ?? (throw const CalculatorException('Da fehlen noch Werte'));
    }
    return calculate(
      text,
      answer: widget.answer,
      unit: widget.unit,
      variables: _in.variables,
    ).value;
  }

  double Function(double) _function(String text) => calculatorFunction(
    text,
    answer: widget.answer,
    unit: widget.unit,
    variables: _in.variables,
  );

  static String _show(double value) => CalculatorValue(value).decimal;

  Widget _field(
    String name,
    String label, {
    String text = '',
    double width = 84,
    bool letters = false,
  }) => SizedBox(
    width: width,
    child: TextField(
      controller: _in.field(name, text),
      onChanged: (_) => setState(() {}),
      keyboardType: letters
          ? TextInputType.text
          : const TextInputType.numberWithOptions(decimal: true, signed: true),
      autocorrect: false,
      enableSuggestions: false,
      decoration: InputDecoration(labelText: label, isDense: true),
    ),
  );

  Widget _choice<T extends Object>(
    String name,
    T normal,
    Map<T, String> values,
  ) => Wrap(
    spacing: 6,
    runSpacing: 6,
    children: [
      for (final MapEntry(:key, :value) in values.entries)
        ChoiceChip(
          label: Text(value),
          showCheckmark: false,
          selected: _in.choice(name, normal) == key,
          onSelected: (_) => setState(() => _in.choices[name] = key),
        ),
    ],
  );

  Widget _wrap(List<Widget> children) => Wrap(
    spacing: 8,
    runSpacing: 8,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: children,
  );

  /// Results, or in plain words why there are none.
  Widget _results(List<(String, String)> Function() work) {
    final colors = ColorScheme.of(context);
    final List<(String, String)> lines;
    try {
      lines = work();
    } on CalculatorException catch (error) {
      return Text(
        error.message,
        style: TextStyle(color: colors.onSurfaceVariant),
      );
    }
    return Column(
      children: [
        for (final (name, value) in lines)
          InkWell(
            onTap: () => _copy(value),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 4),
              child: Row(
                children: [
                  Text(name, style: TextStyle(color: colors.onSurfaceVariant)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      value,
                      textAlign: TextAlign.end,
                      style: const TextStyle(fontSize: 16),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Future<void> _copy(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('$text kopiert'),
          duration: const Duration(seconds: 2),
          persist: false,
        ),
      );
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 12,
    children: switch (widget.mode) {
      .basic => const [],
      .equation => _equation(),
      .function => _table(),
      .statistics => _statistics(),
      .distribution => _distribution(),
      .matrix => _matrix(),
      .vector => _vector(),
      .complex => _complex(),
      .base => _base(),
      .units => _units(),
      .constants => _constants(),
      .memory => _memory(),
    },
  );

  static const _unknowns = ['x', 'y', 'z', 't'];

  List<Widget> _equation() {
    final kind = _in.choice('equation', 'system');
    final size = _in.choice('equation-size', 2);
    return [
      _choice('equation', 'system', const {
        'system': 'Gleichungssystem',
        'polynomial': 'Polynom = 0',
        'inequality': 'Ungleichung',
        'free': 'Freie Gleichung',
        'ratio': 'Verhältnis',
      }),
      if (kind != 'free' && kind != 'ratio')
        _choice('equation-size', 2, {
          for (final i in const [2, 3, 4])
            i: kind == 'system' ? '$i Unbekannte' : 'Grad $i',
        }),
      if (kind == 'system') ...[
        for (var i = 0; i < size; i++)
          _wrap([
            for (var j = 0; j < size; j++)
              _field('system-$i-$j', _unknowns[j], width: 64),
            const Text('='),
            _field('system-$i-r', '', width: 64),
          ]),
        _results(() {
          if ([
            for (var i = 0; i < size; i++)
              for (var j = 0; j < size; j++) _in.field('system-$i-$j').text,
          ].every((e) => e.trim().isEmpty)) {
            throw const CalculatorException(
              'Trage die Zahlen vor den Unbekannten ein',
            );
          }
          final result = solveLinear([
            for (var i = 0; i < size; i++)
              [
                for (var j = 0; j < size; j++) _number('system-$i-$j'),
                _number('system-$i-r'),
              ],
          ]);
          return [
            for (final (i, value) in result.indexed)
              (_unknowns[i], _show(value)),
          ];
        }),
      ],
      if (kind == 'polynomial' || kind == 'inequality') ...[
        if (kind == 'inequality')
          _choice('inequality', '>', const {
            '>': '> 0',
            '>=': '≥ 0',
            '<': '< 0',
            '<=': '≤ 0',
          }),
        _wrap([
          for (var i = size; i >= 0; i--)
            _field(
              'polynomial-$i',
              i == 0
                  ? 'Zahl'
                  : i == 1
                  ? 'x'
                  : 'x${'²³⁴'[i - 2]}',
              width: 64,
            ),
        ]),
        _results(() {
          final factors = [
            for (var i = size; i >= 0; i--) _number('polynomial-$i'),
          ];
          if (kind == 'inequality') {
            final sign = _in.choice('inequality', '>');
            return [
              (
                'Lösung',
                solveInequality(
                  factors,
                  above: sign.startsWith('>'),
                  orEqual: sign.endsWith('='),
                ),
              ),
            ];
          }
          final roots = polynomialRoots(factors);
          return [
            for (final (i, root) in roots.indexed) ('x${'₁₂₃₄'[i]}', '$root'),
            if (size == 2 && factors.first != 0)
              (
                factors.first > 0 ? 'Tiefpunkt' : 'Hochpunkt',
                '(${_show(-factors[1] / (2 * factors[0]))} | '
                    '${_show(factors[2] - factors[1] * factors[1] / (4 * factors[0]))})',
              ),
          ];
        }),
      ],
      if (kind == 'free') ...[
        _field(
          'free',
          'Gleichung mit x, etwa x³ = 2x + 5',
          width: 420,
          letters: true,
        ),
        _field('free-start', 'Suche ab x =', text: '1', width: 140),
        _results(() {
          final text = _in.field('free').text.trim();
          if (text.isEmpty) {
            throw const CalculatorException('Findet die nächste Lösung');
          }
          final sides = text.split('=');
          if (sides.length > 2) {
            throw const CalculatorException('Ein Gleichheitszeichen reicht');
          }
          final left = _function(sides.first);
          final right = sides.length == 2 ? _function(sides.last) : null;
          final x = solve(
            (x) => left(x) - (right?.call(x) ?? 0),
            _number('free-start'),
          );
          return [('x', _show(x))];
        }),
      ],
      if (kind == 'ratio') ...[
        _wrap([
          _field('ratio-a', 'a', width: 72),
          const Text(':'),
          _field('ratio-b', 'b', width: 72),
          const Text('='),
          _field('ratio-c', 'c', width: 72),
          const Text(': x'),
        ]),
        _results(() {
          final a = _number('ratio-a', empty: null);
          final b = _number('ratio-b', empty: null);
          final c = _number('ratio-c', empty: null);
          if (a == 0) {
            throw const CalculatorException('Durch 0 lässt sich nicht teilen');
          }
          return [('x', _show(b * c / a))];
        }),
      ],
    ];
  }

  List<Widget> _table() {
    List<(double, double?, double?)>? rows;
    var curve = const <(double, double?, double?)>[];
    String? problem;
    try {
      final f = _function(_in.field('f', 'x²').text);
      final second = _in.field('g').text.trim();
      final g = second.isEmpty ? null : _function(second);
      _in.field('from', '-5');
      _in.field('to', '5');
      _in.field('step', '1');
      final from = _number('from'), to = _number('to'), step = _number('step');
      if (step <= 0 || to < from) {
        throw const CalculatorException('Die Grenzen passen nicht');
      }
      if ((to - from) / step > 200) {
        throw const CalculatorException('Das sind zu viele Zeilen');
      }
      double? at(double Function(double)? function, double x) {
        try {
          return function?.call(x);
        } on CalculatorException catch (error) {
          // A letter without a value fails everywhere, a gap only here.
          if (error.message.contains('Wert') ||
              error.message.contains('fehlt') ||
              error.message.contains('passt')) {
            rethrow;
          }
          return null;
        }
      }

      List<(double, double?, double?)> sample(int count, double step) => [
        for (var i = 0; i <= count; i++)
          (from + i * step, at(f, from + i * step), at(g, from + i * step)),
      ];
      rows = sample(((to - from) / step + 1e-9).floor(), step);
      // The curve needs more points than the table to look round.
      curve = sample(240, (to - from) / 240);
    } on CalculatorException catch (error) {
      problem = error.message;
    }
    final colors = ColorScheme.of(context);
    Widget cell(String text, [Color? color]) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 8),
      child: Text(
        text,
        textAlign: TextAlign.end,
        style: TextStyle(color: color),
      ),
    );
    return [
      _wrap([
        _field('f', 'f(x)', text: 'x²', width: 180, letters: true),
        _field('g', 'g(x)', width: 180, letters: true),
      ]),
      _wrap([
        _field('from', 'von', text: '-5', width: 72),
        _field('to', 'bis', text: '5', width: 72),
        _field('step', 'Schritt', text: '1', width: 72),
      ]),
      if (problem != null && problem.isNotEmpty)
        Text(problem, style: TextStyle(color: colors.onSurfaceVariant)),
      if (rows != null) ...[
        Container(
          height: 170,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            color: colors.surfaceContainerLow.withValues(alpha: .6),
          ),
          clipBehavior: Clip.antiAlias,
          child: CustomPaint(
            painter: _CurvePainter(
              curve,
              colors.primary,
              colors.tertiary,
              colors.outline,
            ),
          ),
        ),
        Table(
          defaultVerticalAlignment: TableCellVerticalAlignment.middle,
          children: [
            TableRow(
              children: [
                cell('x', colors.onSurfaceVariant),
                cell('f(x)', colors.primary),
                if (_in.field('g').text.trim().isNotEmpty)
                  cell('g(x)', colors.tertiary),
              ],
            ),
            for (final (x, f, g) in rows)
              TableRow(
                children: [
                  cell(_show(double.parse(x.toStringAsPrecision(12)))),
                  cell(f == null ? '–' : _show(f)),
                  if (_in.field('g').text.trim().isNotEmpty)
                    cell(g == null ? '–' : _show(g)),
                ],
              ),
          ],
        ),
      ],
    ];
  }

  /// Numbers of a text field, set apart by anything but a comma.
  List<double> _list(String name) => [
    for (final match in RegExp(
      r'[-−]?\d+(?:[.,]\d+)?',
    ).allMatches(_in.field(name).text))
      double.parse(match[0]!.replaceFirst(',', '.').replaceFirst('−', '-')),
  ];

  Widget _listField(String name, String label) => TextField(
    controller: _in.field(name),
    onChanged: (_) => setState(() {}),
    minLines: 1,
    maxLines: 3,
    keyboardType: TextInputType.multiline,
    autocorrect: false,
    decoration: InputDecoration(labelText: label, isDense: true),
  );

  List<Widget> _statistics() {
    final pairs = _in.choice('statistics', 'one') == 'two';
    final kind = _in.choice('regression', Regression.linear);
    return [
      _choice('statistics', 'one', const {
        'one': 'Eine Messreihe',
        'two': 'Wertepaare',
      }),
      _listField('x-values', pairs ? 'x-Werte' : 'Werte, etwa 2; 4,5; 7'),
      if (pairs) ...[
        _listField('y-values', 'y-Werte'),
        _choice('regression', Regression.linear, {
          for (final value in Regression.values) value: value.title,
        }),
        _field('estimate', 'y schätzen für x =', width: 180),
      ],
      _results(() {
        final x = _list('x-values');
        if (!pairs) {
          return [
            for (final (name, value) in describe(x)) (name, _show(value)),
          ];
        }
        final y = _list('y-values');
        if (x.length != y.length) {
          throw CalculatorException(
            '${x.length} x-Werte, aber ${y.length} y-Werte',
          );
        }
        final result = regression(kind, [
          for (final (i, value) in x.indexed) (value, y[i]),
        ]);
        return [
          ('Formel', kind.formula),
          for (final (i, factor) in result.factors.indexed)
            ('abc'[i], _show(factor)),
          if (kind == .linear)
            ('r', _show(sqrt(max(0, result.r2)) * result.factors[1].sign)),
          ('R²', _show(result.r2)),
          if (_in.field('estimate').text.trim().isNotEmpty)
            ('Geschätzt', _show(result.curve(_number('estimate')))),
        ];
      }),
    ];
  }

  List<Widget> _distribution() {
    final kind = _in.choice('distribution', 'normal');
    int whole(String name) => _number(name, empty: null).round();
    return [
      _choice('distribution', 'normal', const {
        'normal': 'Normal',
        'inverse': 'Normal rückwärts',
        'binomial': 'Binomial',
        'poisson': 'Poisson',
      }),
      if (kind == 'normal' || kind == 'inverse')
        _wrap([
          _field('mean', 'µ', text: '0'),
          _field('spread', 'σ', text: '1'),
          if (kind == 'inverse')
            _field('area', 'Fläche links', text: '0,95', width: 120)
          else ...[
            _field('normal-from', 'von a'),
            _field('normal-to', 'bis b'),
          ],
        ])
      else
        _wrap([
          if (kind == 'binomial') ...[
            _field('n', 'n', text: '10'),
            _field('p', 'p', text: '0,5'),
          ] else
            _field('lambda', 'λ', text: '3'),
          _field('hits-from', 'von k', text: '0'),
          _field('hits-to', 'bis k', text: '5'),
        ]),
      _results(() {
        String percent(double value) =>
            '${_show(value)}  (${_show(double.parse((value * 100).toStringAsFixed(4)))} %)';
        switch (kind) {
          case 'normal':
            final mean = _number('mean'), spread = _number('spread');
            final from = _number('normal-from', empty: double.negativeInfinity);
            final to = _number('normal-to', empty: double.infinity);
            return [
              ('P(a ≤ X ≤ b)', percent(normalBetween(from, to, mean, spread))),
              if (from.isFinite)
                ('Dichte bei a', _show(normalDensity(from, mean, spread))),
              if (to.isFinite)
                ('Dichte bei b', _show(normalDensity(to, mean, spread))),
            ];
          case 'inverse':
            return [
              (
                'x',
                _show(
                  normalInverse(
                    _number('area', empty: null),
                    _number('mean'),
                    _number('spread'),
                  ),
                ),
              ),
            ];
          case 'binomial':
            final n = whole('n'), p = _number('p', empty: null);
            final from = whole('hits-from'), to = whole('hits-to');
            return [
              ('P($from ≤ X ≤ $to)', percent(binomialBetween(from, to, n, p))),
              ('P(X = $from)', percent(binomial(from, n, p))),
              ('P(X = $to)', percent(binomial(to, n, p))),
              ('Erwartungswert', _show(n * p)),
              ('Streuung', _show(sqrt(n * p * (1 - p)))),
            ];
          default:
            final mean = _number('lambda', empty: null);
            final from = whole('hits-from'), to = whole('hits-to');
            return [
              ('P($from ≤ X ≤ $to)', percent(poissonBetween(from, to, mean))),
              ('P(X = $from)', percent(poisson(from, mean))),
              ('P(X = $to)', percent(poisson(to, mean))),
            ];
        }
      }),
    ];
  }

  List<Widget> _matrix() {
    final work = _in.choice('matrix', 'multiply');
    final two = const {'multiply', 'add', 'subtract'}.contains(work);
    Widget size(String name) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final part in const ['rows', 'columns']) ...[
          if (part == 'columns') const Text(' × '),
          DropdownButton<int>(
            value: _in.choice('$name-$part', 2),
            items: [
              for (var i = 1; i <= 4; i++)
                DropdownMenuItem(value: i, child: Text('$i')),
            ],
            onChanged: (value) =>
                setState(() => _in.choices['$name-$part'] = value!),
          ),
        ],
      ],
    );
    List<Widget> input(String name) => [
      Row(children: [Text('$name   '), size(name)]),
      for (var i = 0; i < _in.choice('$name-rows', 2); i++)
        _wrap([
          for (var j = 0; j < _in.choice('$name-columns', 2); j++)
            _field('$name-$i-$j', '', width: 64),
        ]),
    ];
    Matrix read(String name) => [
      for (var i = 0; i < _in.choice('$name-rows', 2); i++)
        [
          for (var j = 0; j < _in.choice('$name-columns', 2); j++)
            _number('$name-$i-$j'),
        ],
    ];
    return [
      _choice('matrix', 'multiply', const {
        'multiply': 'A × B',
        'add': 'A + B',
        'subtract': 'A − B',
        'determinant': 'det A',
        'inverse': 'A⁻¹',
        'transpose': 'Aᵀ',
        'square': 'A²',
      }),
      ...input('A'),
      if (two) ...input('B'),
      _results(() {
        final a = read('A');
        if (work == 'determinant') {
          return [('det A', _show(matrixDeterminant(a)))];
        }
        final result = switch (work) {
          'multiply' => matrixMultiply(a, read('B')),
          'add' => matrixAdd(a, read('B')),
          'subtract' => matrixAdd(a, read('B'), -1),
          'inverse' => matrixInverse(a),
          'transpose' => matrixTranspose(a),
          _ => matrixMultiply(a, a),
        };
        return [
          for (final (i, row) in result.indexed)
            ('Zeile ${i + 1}', row.map(_show).join('     ')),
        ];
      }),
    ];
  }

  List<Widget> _vector() {
    List<double> read(String name) => [
      for (final axis in const ['x', 'y', 'z']) _number('$name-$axis'),
    ];
    double dot(List<double> a, List<double> b) =>
        a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
    return [
      for (final name in const ['a', 'b'])
        _wrap([
          Text('$name ='),
          for (final axis in const ['x', 'y', 'z'])
            _field('$name-$axis', axis, width: 72),
        ]),
      _results(() {
        final a = read('a'), b = read('b');
        final sizeA = sqrt(dot(a, a)), sizeB = sqrt(dot(b, b));
        String all(Iterable<double> list) => '(${list.map(_show).join(' | ')})';
        final angle = sizeA == 0 || sizeB == 0
            ? null
            : acos((dot(a, b) / (sizeA * sizeB)).clamp(-1, 1));
        return [
          ('Länge von a', _show(sizeA)),
          ('Länge von b', _show(sizeB)),
          ('a + b', all([for (var i = 0; i < 3; i++) a[i] + b[i]])),
          ('a − b', all([for (var i = 0; i < 3; i++) a[i] - b[i]])),
          ('Skalarprodukt a·b', _show(dot(a, b))),
          (
            'Kreuzprodukt a×b',
            all([
              a[1] * b[2] - a[2] * b[1],
              a[2] * b[0] - a[0] * b[2],
              a[0] * b[1] - a[1] * b[0],
            ]),
          ),
          if (angle != null)
            (
              'Winkel in ${widget.unit.title}',
              _show(
                double.parse(
                  (angle / pi * widget.unit.half).toStringAsPrecision(13),
                ),
              ),
            ),
          if (sizeA > 0) ('a mit Länge 1', all(a.map((e) => e / sizeA))),
        ];
      }),
    ];
  }

  List<Widget> _complex() => [
    _field('complex', 'Etwa (2+3i)×(1−i) oder 5∠30', width: 420, letters: true),
    _wrap([
      for (final text in const ['i', '∠', '√(', 'abs(', 'arg(', 'conj(', '^'])
        ActionChip(
          label: Text(text.replaceFirst('(', '')),
          onPressed: () => _type('complex', text),
        ),
    ]),
    _results(() {
      final text = _in.field('complex').text.trim();
      if (text.isEmpty) throw const CalculatorException('');
      final result = calculateComplex(text, unit: widget.unit);
      return [
        ('Ergebnis', '$result'),
        ('Betrag und Winkel', result.toPolar(widget.unit)),
        ('Konjugiert', '${result.conjugate}'),
      ];
    }),
  ];

  void _type(String name, String text) {
    final field = _in.field(name);
    final at = field.selection.isValid
        ? field.selection
        : TextSelection.collapsed(offset: field.text.length);
    setState(
      () => field.value = TextEditingValue(
        text: field.text.replaceRange(at.start, at.end, text),
        selection: TextSelection.collapsed(offset: at.start + text.length),
      ),
    );
  }

  List<Widget> _base() {
    const bases = {10: 'Dezimal', 16: 'Hexadezimal', 2: 'Binär', 8: 'Oktal'};
    final base = _in.choice('base', 10);
    return [
      _choice('base', 10, bases),
      _field(
        'base-text',
        'Eingabe ${bases[base]!.toLowerCase()}, etwa 12 and 10',
        width: 420,
        letters: true,
      ),
      _wrap([
        for (final word in const ['and', 'or', 'xor', 'not', '<<', '>>'])
          ActionChip(
            label: Text(word),
            onPressed: () => _type('base-text', ' $word '),
          ),
      ]),
      _results(() {
        final text = _in.field('base-text').text;
        final result = calculateBase(
          base == 16
              ? text.replaceAllMapped(
                  RegExp(r'\b[0-9a-fA-F]+\b'),
                  (match) => match[0]!.toUpperCase(),
                )
              : text,
          base,
        );
        return [
          for (final MapEntry(:key, :value) in bases.entries)
            (value, result.toRadixString(key).toUpperCase()),
        ];
      }),
    ];
  }

  List<Widget> _units() {
    final kind = _in.choice('unit-kind', 'Länge');
    final names = [for (final (name, _) in calculatorUnits[kind]!) name];
    final from = _in.choice('unit-$kind', names.first);
    return [
      _choice('unit-kind', 'Länge', {
        for (final name in calculatorUnits.keys) name: name,
      }),
      _wrap([
        _field('unit-value', 'Wert', text: '1', width: 140),
        DropdownButton<String>(
          value: from,
          items: [
            for (final name in names)
              DropdownMenuItem(value: name, child: Text(name)),
          ],
          onChanged: (value) =>
              setState(() => _in.choices['unit-$kind'] = value!),
        ),
      ]),
      _results(() {
        final value = _number('unit-value', empty: null);
        return [
          for (final name in names)
            if (name != from)
              (name, _show(convertUnit(kind, from, name, value))),
        ];
      }),
    ];
  }

  List<Widget> _constants() => [
    Text(
      'Ein Tipp setzt den Wert in die Rechnung ein.',
      style: TextTheme.of(context).bodySmall,
    ),
    Column(
      children: [
        for (final (name, sign, value, unit) in calculatorConstants)
          ListTile(
            dense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 4),
            leading: SizedBox(
              width: 36,
              child: Text(sign, style: const TextStyle(fontSize: 18)),
            ),
            title: Text(name),
            subtitle: Text('${value.replaceFirst('ᴇ', '·10^')} $unit'),
            onTap: () => widget.onInsert(value),
          ),
      ],
    ),
  ];

  List<Widget> _memory() => [
    Text(
      'Das letzte Ergebnis unter einem Buchstaben ablegen und in Rechnungen benutzen, '
      'zum Beispiel 2A + 3B.',
      style: TextTheme.of(context).bodySmall,
    ),
    Column(
      children: [
        for (final name in calculatorVariables)
          Row(
            children: [
              SizedBox(
                width: 28,
                child: Text(name, style: const TextStyle(fontSize: 18)),
              ),
              Expanded(child: Text(_in.variables[name]?.decimal ?? '–')),
              TextButton(
                onPressed: widget.answer == null
                    ? null
                    : () =>
                          setState(() => _in.variables[name] = widget.answer!),
                child: const Text('Ablegen'),
              ),
              IconButton(
                tooltip: '$name einsetzen',
                onPressed: _in.variables.containsKey(name)
                    ? () => widget.onInsert(name)
                    : null,
                icon: const PhosphorIcon(PhosphorIconsLight.arrowBendUpLeft),
              ),
              IconButton(
                tooltip: '$name leeren',
                onPressed: _in.variables.containsKey(name)
                    ? () => setState(() => _in.variables.remove(name))
                    : null,
                icon: const PhosphorIcon(PhosphorIconsLight.x),
              ),
            ],
          ),
      ],
    ),
  ];
}

class _CurvePainter extends CustomPainter {
  final List<(double, double?, double?)> rows;
  final Color first, second, axis;

  const _CurvePainter(this.rows, this.first, this.second, this.axis);

  @override
  void paint(Canvas canvas, Size size) {
    final values = [
      for (final (_, f, g) in rows) ...[?f, ?g],
    ]..sort();
    if (values.isEmpty || rows.length < 2) return;
    // Zero belongs in the picture, a single huge value near a pole does not.
    final trim = values.length > 20 ? values.length ~/ 20 : 0;
    var low = min(0.0, values[trim]);
    var high = max(0.0, values[values.length - 1 - trim]);
    if (high == low) {
      high += 1;
      low -= 1;
    }
    final left = rows.first.$1, right = rows.last.$1;
    Offset place(double x, double y) => Offset(
      8 + (x - left) / (right - left) * (size.width - 16),
      size.height - 8 - (y - low) / (high - low) * (size.height - 16),
    );
    final thin = Paint()
      ..color = axis
      ..strokeWidth = 1;
    canvas.drawLine(place(left, 0), place(right, 0), thin);
    if (left <= 0 && right >= 0) {
      canvas.drawLine(place(0, low), place(0, high), thin);
    }
    void curve(Color color, double? Function((double, double?, double?)) at) {
      final path = Path();
      var open = false;
      for (final row in rows) {
        final y = at(row);
        if (y == null) {
          open = false;
          continue;
        }
        final point = place(row.$1, y);
        open
            ? path.lineTo(point.dx, point.dy)
            : path.moveTo(point.dx, point.dy);
        open = true;
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = 2,
      );
    }

    curve(first, (row) => row.$2);
    curve(second, (row) => row.$3);
  }

  @override
  bool shouldRepaint(_CurvePainter old) => old.rows != rows;
}

import 'dart:math';

import 'package:butterfly/services/calculator.dart';

/// The prime factors of [number] with their powers.
List<(int, int)> primeFactors(int number) {
  if (number < 2 || number > 9999999999999) {
    throw const CalculatorException('Geht mit ganzen Zahlen ab 2');
  }
  final result = <(int, int)>[];
  var rest = number;
  for (var i = 2; i * i <= rest; i += i == 2 ? 1 : 2) {
    var count = 0;
    while (rest % i == 0) {
      rest ~/= i;
      count++;
    }
    if (count > 0) result.add((i, count));
  }
  if (rest > 1) result.add((rest, 1));
  return result;
}

/// A number with an imaginary part.
class Complex {
  final double re, im;
  const Complex(this.re, [this.im = 0]);

  factory Complex.polar(double size, double angle) =>
      Complex(size * cos(angle), size * sin(angle));

  double get size => im == 0 ? re.abs() : sqrt(re * re + im * im);
  // A zero can carry a sign, which would turn the angle around.
  double get angle => atan2(im == 0 ? 0 : im, re);
  bool get isReal => im.abs() <= max(size, 1) * 1e-10;

  Complex operator +(Complex other) => Complex(re + other.re, im + other.im);
  Complex operator -(Complex other) => Complex(re - other.re, im - other.im);
  Complex operator -() => Complex(-re, -im);
  Complex operator *(Complex other) =>
      Complex(re * other.re - im * other.im, re * other.im + im * other.re);
  Complex operator /(Complex other) {
    final size = other.re * other.re + other.im * other.im;
    if (size == 0) {
      throw const CalculatorException('Durch 0 lässt sich nicht teilen');
    }
    return Complex(
      (re * other.re + im * other.im) / size,
      (im * other.re - re * other.im) / size,
    );
  }

  Complex get conjugate => Complex(re, -im);
  Complex get root => Complex.polar(sqrt(size), angle / 2);

  Complex power(Complex exponent) {
    if (exponent.im == 0 &&
        exponent.re == exponent.re.roundToDouble() &&
        exponent.re.abs() <= 100) {
      var result = const Complex(1);
      for (var i = 0; i < exponent.re.abs(); i++) {
        result = result * this;
      }
      return exponent.re < 0 ? const Complex(1) / result : result;
    }
    if (size == 0) return const Complex(0);
    final ln = Complex(log(size), angle) * exponent;
    return Complex.polar(exp(ln.re), ln.im);
  }

  @override
  String toString() {
    String show(double value) => CalculatorValue(value).decimal;
    final scale = max(size, 1e-300);
    final a = re.abs() < scale * 1e-12 ? 0.0 : re;
    final b = im.abs() < scale * 1e-12 ? 0.0 : im;
    if (b == 0) return show(a);
    final part = b.abs() == 1 ? 'i' : '${show(b.abs())}i';
    if (a == 0) return b < 0 ? '−$part' : part;
    return '${show(a)} ${b < 0 ? '−' : '+'} $part';
  }

  String toPolar(AngleUnit unit) =>
      '${CalculatorValue(size).decimal} ∠ '
      '${CalculatorValue(angle / pi * unit.half).decimal}'
      '${unit == .degrees ? '°' : ''}';
}

/// Works out [text] with complex numbers, such as (2+3i)×(1−i) or 5∠30.
Complex calculateComplex(String text, {AngleUnit unit = .degrees}) =>
    _ComplexParser(text, unit).run();

class _ComplexParser {
  final List<String> tokens;
  final AngleUnit unit;
  int _index = 0;

  _ComplexParser(String text, this.unit)
    : tokens = [
        for (final match in RegExp(
          r'\d+(?:[.,]\d*)?|[.,]\d+|arg|conj|abs|π|[^\s]',
        ).allMatches(text))
          switch (match[0]!) {
            '*' || '·' => '×',
            '/' || ':' => '÷',
            '−' || '–' => '-',
            final token => token,
          },
      ];

  String? get _next => _index < tokens.length ? tokens[_index] : null;
  bool _take(String token) {
    if (_next != token) return false;
    _index++;
    return true;
  }

  Complex run() {
    if (tokens.isEmpty) throw const CalculatorException('');
    final result = _sum();
    if (_next != null) {
      throw CalculatorException('„$_next“ passt hier nicht');
    }
    if (!result.re.isFinite || !result.im.isFinite) {
      throw const CalculatorException('Nicht definiert');
    }
    return result;
  }

  Complex _sum() {
    var result = _product();
    while (true) {
      if (_take('+')) {
        result = result + _product();
      } else if (_take('-')) {
        result = result - _product();
      } else {
        return result;
      }
    }
  }

  Complex _product() {
    var result = _group();
    while (true) {
      if (_take('×')) {
        result = result * _group();
      } else if (_take('÷')) {
        result = result / _group();
      } else {
        return result;
      }
    }
  }

  Complex _group() {
    if (_take('-')) return -_group();
    var result = _power();
    while (_next != null &&
        RegExp(r'^(?:[.,]?\d|[ieπ(√]|arg|conj|abs)').hasMatch(_next!)) {
      result = result * _power();
    }
    return result;
  }

  Complex _power() {
    var base = _value();
    while (_take('²')) {
      base = base * base;
    }
    if (_take('∠')) {
      final negative = _take('-');
      final angle = _value();
      base = Complex.polar(
        base.re,
        (negative ? -angle.re : angle.re) / unit.half * pi,
      );
    }
    if (!_take('^')) return base;
    return base.power(_take('-') ? -_power() : _power());
  }

  Complex _value() {
    final token = _next;
    if (token == null) throw const CalculatorException('Da fehlt noch etwas');
    _index++;
    if (RegExp(r'^[.,]?\d').hasMatch(token)) {
      return Complex(double.parse('0${token.replaceFirst(',', '.')}'));
    }
    switch (token) {
      case '(':
        final result = _sum();
        if (_next != null && !_take(')')) {
          throw CalculatorException('„$_next“ passt hier nicht');
        }
        return result;
      case 'i':
        return const Complex(0, 1);
      case 'e':
        return const Complex(e);
      case 'π':
        return const Complex(pi);
      case '√':
        return _value().root;
      case 'abs':
        return Complex(_value().size);
      case 'arg':
        return Complex(_value().angle / pi * unit.half);
      case 'conj':
        return _value().conjugate;
      default:
        throw CalculatorException('„$token“ kenne ich nicht');
    }
  }
}

typedef Matrix = List<List<double>>;

Matrix matrixAdd(Matrix a, Matrix b, [double factor = 1]) {
  if (a.length != b.length || a.first.length != b.first.length) {
    throw const CalculatorException('A und B müssen gleich groß sein');
  }
  return [
    for (final (i, row) in a.indexed)
      [for (final (j, value) in row.indexed) value + factor * b[i][j]],
  ];
}

Matrix matrixMultiply(Matrix a, Matrix b) {
  if (a.first.length != b.length) {
    throw const CalculatorException(
      'A braucht so viele Spalten, wie B Zeilen hat',
    );
  }
  return [
    for (final row in a)
      [
        for (var j = 0; j < b.first.length; j++)
          [for (final (k, value) in row.indexed) value * b[k][j]]
              .fold(.0, (sum, value) => sum + value),
      ],
  ];
}

Matrix matrixTranspose(Matrix a) => [
  for (var j = 0; j < a.first.length; j++) [for (final row in a) row[j]],
];

/// Brings [a] into steps from the left and does the same to [right].
/// Returns the determinant if [a] is square.
(double, int) _eliminate(Matrix a, Matrix right) {
  var determinant = 1.0, rank = 0;
  final scale = a.expand((e) => e).fold(.0, (m, v) => max(m, v.abs()));
  for (var column = 0; column < a.first.length && rank < a.length; column++) {
    var best = rank;
    for (var i = rank + 1; i < a.length; i++) {
      if (a[i][column].abs() > a[best][column].abs()) best = i;
    }
    if (a[best][column].abs() <= scale * 1e-12) {
      determinant = 0;
      continue;
    }
    if (best != rank) {
      determinant = -determinant;
      for (final rows in [a, right]) {
        final row = rows[best];
        rows[best] = rows[rank];
        rows[rank] = row;
      }
    }
    final pivot = a[rank][column];
    determinant *= pivot;
    a[rank] = [for (final value in a[rank]) value / pivot];
    right[rank] = [for (final value in right[rank]) value / pivot];
    for (var i = 0; i < a.length; i++) {
      final factor = a[i][column];
      if (i == rank || factor == 0) continue;
      a[i] = [
        for (final (j, value) in a[i].indexed) value - factor * a[rank][j],
      ];
      right[i] = [
        for (final (j, value) in right[i].indexed)
          value - factor * right[rank][j],
      ];
    }
    rank++;
  }
  return (rank < a.length ? 0 : determinant, rank);
}

Matrix _copy(Matrix a) => [
  for (final row in a) [...row],
];

void _square(Matrix a) {
  if (a.length != a.first.length) {
    throw const CalculatorException('Das geht nur, wenn A quadratisch ist');
  }
}

double matrixDeterminant(Matrix a) {
  _square(a);
  return _clean(_eliminate(_copy(a), [for (final _ in a) <double>[]]).$1);
}

Matrix matrixInverse(Matrix a) {
  _square(a);
  final right = [
    for (var i = 0; i < a.length; i++)
      [for (var j = 0; j < a.length; j++) i == j ? 1.0 : 0.0],
  ];
  if (_eliminate(_copy(a), right).$2 < a.length) {
    throw const CalculatorException('Die Determinante ist 0, A hat keine');
  }
  return [
    for (final row in right) [for (final value in row) _clean(value)],
  ];
}

/// Solves linear equations. Every row holds the factors and, last, what
/// stands on the other side.
List<double> solveLinear(Matrix rows) {
  final a = [for (final row in rows) row.sublist(0, row.length - 1)];
  final right = [
    for (final row in rows) [row.last],
  ];
  final scale = rows.expand((e) => e).fold(.0, (m, v) => max(m, v.abs()));
  final (_, rank) = _eliminate(a, right);
  if (rank < a.length) {
    throw CalculatorException(
      right.skip(rank).any((e) => e.single.abs() > scale * 1e-11)
          ? 'Keine Lösung'
          : 'Unendlich viele Lösungen',
    );
  }
  return [for (final row in right) _clean(row.single)];
}

/// Takes away what is only an error of the last digits.
double _clean(double value) {
  final near = value.roundToDouble();
  return (value - near).abs() < 1e-11 * max(1, value.abs())
      ? near
      : double.parse(value.toStringAsPrecision(14));
}

/// All zeros of a polynomial, the factor of the highest power first.
List<Complex> polynomialRoots(List<double> factors) {
  final list = factors.skipWhile((e) => e == 0).toList();
  if (list.length < 2) {
    throw const CalculatorException('Der erste Faktor darf nicht 0 sein');
  }
  if (list.length == 3) {
    final [a, b, c] = list;
    final under = b * b - 4 * a * c;
    final root = Complex(under).root;
    final first = (Complex(-b) + root) / Complex(2 * a);
    final second = (Complex(-b) - root) / Complex(2 * a);
    return _sorted([first, second]);
  }
  Complex value(Complex x, List<double> list) {
    var result = const Complex(0);
    for (final factor in list) {
      result = result * x + Complex(factor);
    }
    return result;
  }

  final degree = list.length - 1;
  final normal = [for (final factor in list) factor / list.first];
  final reach =
      1 + normal.skip(1).fold(.0, (size, value) => max(size, value.abs()));
  var roots = [
    for (var i = 0; i < degree; i++)
      Complex.polar(reach * .6, 2 * pi * i / degree + .4),
  ];
  for (var round = 0; round < 500; round++) {
    var moved = .0;
    final next = [...roots];
    for (var i = 0; i < degree; i++) {
      var bottom = const Complex(1);
      for (var j = 0; j < degree; j++) {
        if (i != j) bottom = bottom * (next[i] - next[j]);
      }
      if (bottom.size == 0) bottom = const Complex(1e-30);
      final step = value(next[i], normal) / bottom;
      next[i] = next[i] - step;
      moved = max(moved, step.size);
    }
    roots = next;
    if (moved < 1e-15 * reach) break;
  }
  // Zeros that fall together are only met roughly. The slope, or its slope,
  // has a single zero at the same place, which is met exactly.
  final done = <Complex>[];
  final open = [...roots];
  while (open.isNotEmpty) {
    final group = [open.removeLast()];
    open.removeWhere((other) {
      final near = (other - group.first).size < 1e-2 * max(1, other.size);
      if (near) group.add(other);
      return near;
    });
    var slope = normal;
    for (var i = 1; i < group.length; i++) {
      slope = _slope(slope);
    }
    var middle =
        group.reduce((a, b) => a + b) / Complex(group.length.toDouble());
    final next = _slope(slope);
    for (var i = 0; i < 20; i++) {
      final under = value(middle, next);
      if (under.size == 0) break;
      middle = middle - value(middle, slope) / under;
    }
    final fits =
        group.length > 1 &&
        value(middle, normal).size <= 1e-11 * pow(max(1, middle.size), degree);
    done.addAll([
      for (final root in group)
        if (fits) middle else root,
    ]);
  }
  return _sorted(done);
}

List<double> _slope(List<double> list) => [
  for (final (i, factor) in list.take(list.length - 1).indexed)
    factor * (list.length - 1 - i),
];

List<Complex> _sorted(List<Complex> roots) =>
    [
      for (final root in roots)
        Complex(
          _clean(root.re),
          root.im.abs() < 1e-7 * max(1, root.size) ? 0 : _clean(root.im),
        ),
    ]..sort((a, b) {
      final order = a.re.compareTo(b.re);
      return order != 0 ? order : a.im.compareTo(b.im);
    });

/// Where a polynomial is above zero, or below it with [above] off.
String solveInequality(
  List<double> factors, {
  required bool above,
  required bool orEqual,
}) {
  String show(double value) => CalculatorValue(value).decimal;
  double value(double x) =>
      factors.fold(.0, (result, factor) => result * x + factor);
  final roots = {
    for (final root in polynomialRoots(factors))
      if (root.isReal) root.re,
  }.toList();
  bool holds(double x) => above ? value(x) > 0 : value(x) < 0;
  final parts = <String>[];
  double? start;
  var open = false;
  final edges = [...roots, double.infinity];
  for (final (i, edge) in edges.indexed) {
    final left = i == 0 ? double.negativeInfinity : roots[i - 1];
    final test = left.isInfinite
        ? (edge.isInfinite ? .0 : edge - 1)
        : edge.isInfinite
        ? left + 1
        : (left + edge) / 2;
    final inside = holds(test);
    if (inside && !open) {
      start = left;
      open = true;
    }
    // At a zero the curve may only touch the axis.
    final goesOn =
        inside && orEqual && i < roots.length && _holdsAfter(holds, edges, i);
    if (open && (!inside || !goesOn)) {
      parts.add(_interval(start!, edge, orEqual ? '≤' : '<', show));
      open = false;
    }
    if (!inside &&
        orEqual &&
        i < roots.length &&
        !_holdsAfter(holds, edges, i)) {
      parts.add('x = ${show(edge)}');
    }
  }
  if (parts.isEmpty) return 'Keine Lösung';
  return parts.join('  oder  ');
}

bool _holdsAfter(bool Function(double) holds, List<double> edges, int i) =>
    holds(
      edges[i + 1].isInfinite ? edges[i] + 1 : (edges[i] + edges[i + 1]) / 2,
    );

String _interval(
  double from,
  double to,
  String sign,
  String Function(double) show,
) => from.isInfinite && to.isInfinite
    ? 'Alle Zahlen'
    : from.isInfinite
    ? 'x $sign ${show(to)}'
    : to.isInfinite
    ? 'x ${sign == '<' ? '>' : '≥'} ${show(from)}'
    : '${show(from)} $sign x $sign ${show(to)}';

/// The usual numbers that describe a list of values.
List<(String, double)> describe(List<double> values) {
  if (values.isEmpty) throw const CalculatorException('Da fehlen noch Werte');
  final sorted = [...values]..sort();
  final n = values.length;
  final sum = values.fold(.0, (a, b) => a + b);
  final mean = sum / n;
  final squares = values.fold(.0, (a, b) => a + (b - mean) * (b - mean));
  double median(List<double> list) => list.isEmpty
      ? sorted.first
      : list.length.isOdd
      ? list[list.length ~/ 2]
      : (list[list.length ~/ 2 - 1] + list[list.length ~/ 2]) / 2;
  return [
    ('Anzahl n', n.toDouble()),
    ('Mittelwert x̄', mean),
    ('Summe Σx', sum),
    ('Quadrate Σx²', values.fold(.0, (a, b) => a + b * b)),
    ('Streuung σ', sqrt(squares / n)),
    ('Varianz σ²', squares / n),
    if (n > 1) ('Stichprobe s', sqrt(squares / (n - 1))),
    if (n > 1) ('Varianz s²', squares / (n - 1)),
    ('Minimum', sorted.first),
    ('Unteres Quartil', median(sorted.sublist(0, n ~/ 2))),
    ('Median', median(sorted)),
    ('Oberes Quartil', median(sorted.sublist((n + 1) ~/ 2))),
    ('Maximum', sorted.last),
  ];
}

enum Regression {
  linear('Gerade', 'y = a + b·x'),
  quadratic('Parabel', 'y = a + b·x + c·x²'),
  logarithmic('Logarithmus', 'y = a + b·ln x'),
  exponential('Exponentiell', 'y = a·e^(b·x)'),
  power('Potenz', 'y = a·x^b'),
  inverse('Kehrwert', 'y = a + b÷x');

  final String title, formula;
  const Regression(this.title, this.formula);
}

/// The curve of the chosen kind that fits the points best: a, b, maybe c,
/// and how well it fits.
({List<double> factors, double r2, double Function(double) curve}) regression(
  Regression kind,
  List<(double, double)> points,
) {
  final need = kind == .quadratic ? 3 : 2;
  if (points.length < need) {
    throw CalculatorException('Es braucht mindestens $need Punkte');
  }
  if ((kind == .logarithmic || kind == .power) &&
          points.any((e) => e.$1 <= 0) ||
      (kind == .exponential || kind == .power) &&
          points.any((e) => e.$2 <= 0) ||
      kind == .inverse && points.any((e) => e.$1 == 0)) {
    throw const CalculatorException('Dafür müssen die Werte positiv sein');
  }
  double x(double value) => switch (kind) {
    .logarithmic || .power => log(value),
    .inverse => 1 / value,
    _ => value,
  };
  double y(double value) =>
      kind == .exponential || kind == .power ? log(value) : value;
  final size = kind == .quadratic ? 3 : 2;
  final List<double> factors;
  try {
    factors = solveLinear([
      for (var i = 0; i < size; i++)
        [
          for (var j = 0; j < size; j++)
            points.fold(.0, (sum, e) => sum + pow(x(e.$1), i + j)),
          points.fold(.0, (sum, e) => sum + pow(x(e.$1), i) * y(e.$2)),
        ],
    ]);
  } on CalculatorException {
    throw const CalculatorException('Die Punkte brauchen verschiedene x-Werte');
  }
  double line(double value) =>
      [for (final (i, factor) in factors.indexed) factor * pow(x(value), i)]
          .fold(.0, (a, b) => a + b);
  final mean = points.fold(.0, (sum, e) => sum + y(e.$2)) / points.length;
  final total = points.fold(.0, (sum, e) => sum + pow(y(e.$2) - mean, 2));
  final rest = points.fold(.0, (sum, e) => sum + pow(y(e.$2) - line(e.$1), 2));
  final grows = kind == .exponential || kind == .power;
  return (
    factors: [if (grows) exp(factors[0]) else factors[0], ...factors.skip(1)],
    r2: total == 0 ? 1 : 1 - rest / total,
    curve: (value) => grows ? exp(line(value)) : line(value),
  );
}

/// The area below the bell curve up to [z].
double normalBelow(double z) {
  if (z.abs() > 38) return z > 0 ? 1 : 0;
  // A series near the middle, a continued fraction far out.
  final density = exp(-z * z / 2) / sqrt(2 * pi);
  if (z.abs() < 3.5) {
    var part = z, sum = z;
    for (var i = 1; part.abs() > 1e-17 * sum.abs() && i < 300; i++) {
      part *= z * z / (2 * i + 1);
      sum += part;
    }
    return .5 + density * sum;
  }
  var rest = z.abs();
  for (var i = 120; i > 0; i--) {
    rest = z.abs() + i / rest;
  }
  return z > 0 ? 1 - density / rest : density / rest;
}

double normalDensity(double x, double mean, double spread) {
  if (spread <= 0) throw const CalculatorException('σ muss größer als 0 sein');
  final z = (x - mean) / spread;
  return exp(-z * z / 2) / (spread * sqrt(2 * pi));
}

double normalBetween(double from, double to, double mean, double spread) {
  if (spread <= 0) throw const CalculatorException('σ muss größer als 0 sein');
  final a = (from - mean) / spread, b = (to - mean) / spread;
  // On the right side both are close to 1, so it is worked out mirrored.
  return a > 0
      ? normalBelow(-a) - normalBelow(-b)
      : normalBelow(b) - normalBelow(a);
}

double normalInverse(double area, double mean, double spread) {
  if (area <= 0 || area >= 1) {
    throw const CalculatorException('Die Fläche liegt zwischen 0 und 1');
  }
  if (spread <= 0) throw const CalculatorException('σ muss größer als 0 sein');
  var low = -40.0, high = 40.0;
  for (var i = 0; i < 200; i++) {
    final middle = (low + high) / 2;
    normalBelow(middle) < area ? low = middle : high = middle;
  }
  return mean + spread * (low + high) / 2;
}

double binomial(int hits, int tries, double chance) {
  if (tries < 0 || tries > 100000 || chance < 0 || chance > 1) {
    throw const CalculatorException('p liegt zwischen 0 und 1');
  }
  if (hits < 0 || hits > tries) return 0;
  if (chance == 0) return hits == 0 ? 1 : 0;
  if (chance == 1) return hits == tries ? 1 : 0;
  var result = hits * log(chance) + (tries - hits) * log(1 - chance);
  final k = min(hits, tries - hits);
  for (var i = 1; i <= k; i++) {
    result += log((tries - k + i) / i);
  }
  return exp(result);
}

double binomialBetween(int from, int to, int tries, double chance) => [
  for (var i = max(from, 0); i <= min(to, tries); i++)
    binomial(i, tries, chance),
].fold(.0, (a, b) => a + b).clamp(0, 1).toDouble();

double poisson(int hits, double mean) {
  if (mean <= 0) throw const CalculatorException('λ muss größer als 0 sein');
  if (hits < 0) return 0;
  var result = hits * log(mean) - mean;
  for (var i = 2; i <= hits; i++) {
    result -= log(i);
  }
  return exp(result);
}

double poissonBetween(int from, int to, double mean) =>
    [for (var i = max(from, 0); i <= min(to, 100000); i++) poisson(i, mean)]
        .fold(.0, (a, b) => a + b)
        .clamp(0, 1)
        .toDouble();

/// Works out whole numbers in the number system [base], with and, or, xor
/// and not.
BigInt calculateBase(String text, int base) {
  final tokens = [
    for (final match
        in RegExp(
          r'and|or|xor|not|<<|>>|[0-9A-F]+|[^\s]',
          caseSensitive: true,
        ).allMatches(
          text
              .replaceAllMapped(
                RegExp(r'\b(and|or|xor|not)\b', caseSensitive: false),
                (match) => match[0]!.toLowerCase(),
              )
              .replaceAll('−', '-'),
        ))
      match[0]!,
  ];
  var index = 0;
  String? next() => index < tokens.length ? tokens[index] : null;
  late BigInt Function(int level) level;
  BigInt value() {
    final token = next();
    if (token == null) throw const CalculatorException('Da fehlt noch etwas');
    index++;
    if (token == '-') return -value();
    if (token == 'not') return ~value();
    if (token == '(') {
      final result = level(0);
      if (next() == ')') index++;
      return result;
    }
    return BigInt.tryParse(token, radix: base) ??
        (throw CalculatorException('„$token“ gibt es hier nicht'));
  }

  const levels = [
    ['or', 'xor'],
    ['and'],
    ['<<', '>>'],
    ['+', '-'],
    ['×', '*', '÷', '/'],
  ];
  level = (depth) {
    if (depth == levels.length) return value();
    var result = level(depth + 1);
    while (levels[depth].contains(next())) {
      final sign = tokens[index++];
      final other = level(depth + 1);
      if ((sign == '÷' || sign == '/') && other == BigInt.zero) {
        throw const CalculatorException('Durch 0 lässt sich nicht teilen');
      }
      if ((sign == '<<' || sign == '>>') &&
          (other.isNegative || other > BigInt.from(256))) {
        throw const CalculatorException('So weit geht es nicht');
      }
      result = switch (sign) {
        'or' => result | other,
        'xor' => result ^ other,
        'and' => result & other,
        '<<' => result << other.toInt(),
        '>>' => result >> other.toInt(),
        '+' => result + other,
        '-' => result - other,
        '×' || '*' => result * other,
        _ => result ~/ other,
      };
    }
    return result;
  };
  if (tokens.isEmpty) throw const CalculatorException('');
  final result = level(0);
  if (next() != null) {
    throw CalculatorException('„${next()}“ passt hier nicht');
  }
  return result;
}

/// Constants of nature in the values of CODATA 2022. All units are those of
/// the SI.
const calculatorConstants = [
  ('Lichtgeschwindigkeit', 'c', '299792458', 'm/s'),
  ('Planck-Konstante', 'h', '6,62607015ᴇ-34', 'J·s'),
  ('Reduzierte Planck-Konstante', 'ħ', '1,054571817ᴇ-34', 'J·s'),
  ('Elementarladung', 'e', '1,602176634ᴇ-19', 'C'),
  ('Boltzmann-Konstante', 'k', '1,380649ᴇ-23', 'J/K'),
  ('Avogadro-Konstante', 'Nₐ', '6,02214076ᴇ23', '1/mol'),
  ('Gaskonstante', 'R', '8,314462618', 'J/(mol·K)'),
  ('Faraday-Konstante', 'F', '96485,33212', 'C/mol'),
  ('Gravitationskonstante', 'G', '6,67430ᴇ-11', 'm³/(kg·s²)'),
  ('Normfallbeschleunigung', 'g', '9,80665', 'm/s²'),
  ('Elektrische Feldkonstante', 'ε₀', '8,8541878188ᴇ-12', 'F/m'),
  ('Magnetische Feldkonstante', 'µ₀', '1,25663706127ᴇ-6', 'N/A²'),
  ('Masse des Elektrons', 'mₑ', '9,1093837139ᴇ-31', 'kg'),
  ('Masse des Protons', 'mₚ', '1,67262192595ᴇ-27', 'kg'),
  ('Masse des Neutrons', 'mₙ', '1,67492750056ᴇ-27', 'kg'),
  ('Atomare Masseneinheit', 'u', '1,66053906892ᴇ-27', 'kg'),
  ('Bohrscher Radius', 'a₀', '5,29177210544ᴇ-11', 'm'),
  ('Rydberg-Konstante', 'R∞', '10973731,568157', '1/m'),
  ('Feinstrukturkonstante', 'α', '7,2973525643ᴇ-3', ''),
  ('Stefan-Boltzmann-Konstante', 'σ', '5,670374419ᴇ-8', 'W/(m²·K⁴)'),
  ('Molares Normvolumen', 'Vₘ', '0,02241396954', 'm³/mol'),
  ('Normdruck', 'p₀', '101325', 'Pa'),
];

/// Units with what one of them is worth in the first of its kind.
const calculatorUnits = <String, List<(String, double)>>{
  'Länge': [
    ('m', 1),
    ('km', 1000),
    ('dm', .1),
    ('cm', .01),
    ('mm', .001),
    ('µm', 1e-6),
    ('nm', 1e-9),
    ('Zoll', .0254),
    ('Fuß', .3048),
    ('Yard', .9144),
    ('Meile', 1609.344),
    ('Seemeile', 1852),
    ('Lichtjahr', 9.4607304725808e15),
  ],
  'Fläche': [
    ('m²', 1),
    ('km²', 1e6),
    ('ha', 1e4),
    ('a', 100),
    ('cm²', 1e-4),
    ('mm²', 1e-6),
    ('Acre', 4046.8564224),
  ],
  'Volumen': [
    ('l', 1),
    ('ml', .001),
    ('m³', 1000),
    ('cm³', .001),
    ('hl', 100),
    ('Gallone (US)', 3.785411784),
    ('Pint (US)', .473176473),
  ],
  'Masse': [
    ('kg', 1),
    ('g', .001),
    ('mg', 1e-6),
    ('t', 1000),
    ('Pfund (lb)', .45359237),
    ('Unze (oz)', .028349523125),
  ],
  'Zeit': [
    ('s', 1),
    ('ms', .001),
    ('min', 60),
    ('h', 3600),
    ('Tag', 86400),
    ('Woche', 604800),
    ('Jahr', 31557600),
  ],
  'Geschwindigkeit': [
    ('m/s', 1),
    ('km/h', 1 / 3.6),
    ('mph', .44704),
    ('Knoten', 1852 / 3600),
  ],
  'Energie': [
    ('J', 1),
    ('kJ', 1000),
    ('kWh', 3.6e6),
    ('kcal', 4186.8),
    ('eV', 1.602176634e-19),
  ],
  'Leistung': [('W', 1), ('kW', 1000), ('MW', 1e6), ('PS', 735.49875)],
  'Druck': [
    ('Pa', 1),
    ('hPa', 100),
    ('bar', 1e5),
    ('atm', 101325),
    ('mmHg', 133.322387415),
    ('psi', 6894.757293168),
  ],
  'Temperatur': [('°C', 1), ('K', 1), ('°F', 1)],
  'Daten': [
    ('Byte', 1),
    ('Bit', .125),
    ('kB', 1e3),
    ('MB', 1e6),
    ('GB', 1e9),
    ('TB', 1e12),
    ('KiB', 1024),
    ('MiB', 1048576),
    ('GiB', 1073741824),
  ],
};

double convertUnit(String kind, String from, String to, double value) {
  if (kind == 'Temperatur') {
    final kelvin = switch (from) {
      '°C' => value + 273.15,
      '°F' => (value + 459.67) * 5 / 9,
      _ => value,
    };
    return _clean(switch (to) {
      '°C' => kelvin - 273.15,
      '°F' => kelvin * 9 / 5 - 459.67,
      _ => kelvin,
    });
  }
  double worth(String name) =>
      calculatorUnits[kind]!.firstWhere((e) => e.$1 == name).$2;
  return value * worth(from) / worth(to);
}

import 'dart:math';

/// What went wrong, in words that can be shown.
class CalculatorException implements Exception {
  final String message;
  const CalculatorException(this.message);

  @override
  String toString() => message;
}

/// A number that also knows its exact fraction for as long as there is one.
class CalculatorValue {
  final double value;
  final BigInt? numerator, denominator;

  const CalculatorValue(this.value) : numerator = null, denominator = null;
  const CalculatorValue._(this.value, this.numerator, this.denominator);

  static final zero = CalculatorValue.fraction(BigInt.zero, BigInt.one);

  factory CalculatorValue.fraction(BigInt top, BigInt bottom) {
    if (bottom == BigInt.zero) {
      throw const CalculatorException('Durch 0 lässt sich nicht teilen');
    }
    if (bottom.isNegative) {
      top = -top;
      bottom = -bottom;
    }
    final divisor = top.gcd(bottom);
    if (divisor > BigInt.one) {
      top ~/= divisor;
      bottom ~/= divisor;
    }
    final value = top / bottom;
    return top.bitLength > 200 || bottom.bitLength > 200
        ? CalculatorValue(value)
        : CalculatorValue._(value, top, bottom);
  }

  bool get isExact => numerator != null;
  bool get isInteger => denominator == BigInt.one;

  CalculatorValue operator +(CalculatorValue other) => isExact && other.isExact
      ? CalculatorValue.fraction(
          numerator! * other.denominator! + other.numerator! * denominator!,
          denominator! * other.denominator!,
        )
      : CalculatorValue(value + other.value);

  CalculatorValue operator -() => isExact
      ? CalculatorValue._(-value, -numerator!, denominator)
      : CalculatorValue(-value);

  CalculatorValue operator -(CalculatorValue other) => this + -other;

  CalculatorValue operator *(CalculatorValue other) => isExact && other.isExact
      ? CalculatorValue.fraction(
          numerator! * other.numerator!,
          denominator! * other.denominator!,
        )
      : CalculatorValue(value * other.value);

  CalculatorValue operator /(CalculatorValue other) {
    if (other.value == 0) {
      throw const CalculatorException('Durch 0 lässt sich nicht teilen');
    }
    return isExact && other.isExact
        ? CalculatorValue.fraction(
            numerator! * other.denominator!,
            denominator! * other.numerator!,
          )
        : CalculatorValue(value / other.value);
  }

  CalculatorValue power(CalculatorValue exponent) {
    if (value == 0 && exponent.value < 0) {
      throw const CalculatorException('Durch 0 lässt sich nicht teilen');
    }
    if (isExact && exponent.isInteger && exponent.value.abs() <= 400) {
      final count = exponent.value.abs().toInt();
      // Huge powers are shown rounded anyway.
      if (max(numerator!.bitLength, denominator!.bitLength) * count < 2000) {
        final top = numerator!.pow(count), bottom = denominator!.pow(count);
        return exponent.value < 0
            ? CalculatorValue.fraction(bottom, top)
            : CalculatorValue.fraction(top, bottom);
      }
    }
    // An odd root of a negative number exists, although pow gives none.
    final bottom = exponent.denominator;
    if (value < 0 && bottom != null && bottom.isOdd && !exponent.isInteger) {
      final size = pow(-value, exponent.value).toDouble();
      return CalculatorValue(exponent.numerator!.isOdd ? -size : size);
    }
    return CalculatorValue(pow(value, exponent.value).toDouble());
  }

  CalculatorValue squareRoot() {
    if (value < 0) {
      throw const CalculatorException('Keine Wurzel aus negativen Zahlen');
    }
    if (isExact) {
      final top = _exactRoot(numerator!), bottom = _exactRoot(denominator!);
      if (top != null && bottom != null) {
        return CalculatorValue.fraction(top, bottom);
      }
    }
    return CalculatorValue(sqrt(value));
  }

  static BigInt? _exactRoot(BigInt number) {
    if (number.bitLength > 100) return null;
    final guess = BigInt.from(sqrt(number.toDouble()).round());
    return guess * guess == number ? guess : null;
  }

  /// The decimal number with a comma, rounded to ten digits.
  String get decimal {
    if (value == 0) return '0';
    final size = value.abs();
    if (size >= 1e12 || size < 1e-9) {
      final [digits, exponent] = value.toStringAsExponential(9).split('e');
      return '${_trim(digits)}·10^${int.parse(exponent)}';
    }
    if (isInteger) return _sign('$numerator');
    return _trim(
      value.toStringAsFixed((9 - (log(size) / ln10).floor()).clamp(0, 15)),
    );
  }

  static String _sign(String text) => text.replaceFirst('-', '−');

  static String _trim(String text) => _sign(
    text.contains('.')
        ? text
              .replaceFirst(RegExp(r'0+$'), '')
              .replaceFirst(RegExp(r'\.$'), '')
              .replaceFirst('.', ',')
        : text,
  );

  /// The same number written in other ways, each with its name.
  List<(String, String)> get forms {
    final result = [('Dezimal', decimal)];
    if (fraction case final text?) {
      result.add(('Bruch', text));
      final whole = numerator!.abs() ~/ denominator!;
      if (whole > BigInt.zero) {
        result.add((
          'Gemischt',
          '${value < 0 ? '−' : ''}$whole '
              '${numerator!.abs() - whole * denominator!}/$denominator',
        ));
      }
    }
    if (!isExact) {
      if (_multiple(value / pi, 'π') case final text?) {
        result.add(('Mit π', text));
      } else if (_surd case final text?) {
        result.add(('Mit Wurzel', text));
      }
    }
    if (value != 0 && value.abs() < 1e30 && value.abs() > 1e-30) {
      final power = (log(value.abs()) / ln10 / 3 + 1e-12).floor() * 3;
      result.add((
        'Technisch',
        '${CalculatorValue(value / pow(10, power)).decimal}·10^$power',
      ));
      if (value.abs() < 1e6) {
        final seconds = (value.abs() * 3600 * 100).round() / 100;
        final rest = CalculatorValue(
          double.parse((seconds % 60).toStringAsFixed(2)),
        );
        result.add((
          'Grad, Minuten, Sekunden',
          '${value < 0 ? '−' : ''}${seconds ~/ 3600}°'
              "${seconds % 3600 ~/ 60}'${rest.decimal}\"",
        ));
      }
    }
    return result;
  }

  /// [factor] times [sign] as a small fraction, if it is one.
  static String? _multiple(double factor, String sign) {
    for (var bottom = 1; bottom <= 60; bottom++) {
      final top = (factor * bottom).roundToDouble();
      if (top == 0 || top.abs() > 1000) continue;
      if ((factor * bottom - top).abs() > 1e-11 * top.abs()) continue;
      final size = top.abs().toInt();
      return '${top < 0 ? '−' : ''}${size == 1 ? '' : size}$sign'
          '${bottom == 1 ? '' : '/$bottom'}';
    }
    return null;
  }

  /// Such as 2√3 or √2/2.
  String? get _surd {
    if (value.abs() > 1e4) return null;
    for (var bottom = 1; bottom <= 24; bottom++) {
      final square = value * value * bottom * bottom;
      var inner = square.round();
      if (inner < 2 || (square - inner).abs() > 1e-11 * inner) continue;
      var outer = 1;
      for (var i = 2; i * i <= inner; i++) {
        while (inner % (i * i) == 0) {
          inner ~/= i * i;
          outer *= i;
        }
      }
      if (inner == 1 || inner > 9999) return null;
      return '${value < 0 ? '−' : ''}${outer == 1 ? '' : outer}√$inner'
          '${bottom == 1 ? '' : '/$bottom'}';
    }
    return null;
  }

  /// The result as precise as it can be written: `(1)⁄(2)`, `6√(2)` or
  /// `(5π)⁄(6)`, else the decimal number.
  String get exact {
    final text =
        fraction ??
        (isExact || value.abs() > 100
            ? null
            : _multiple(value / pi, 'π') ?? _surd);
    if (text == null) return decimal;
    final [top, ...bottom] = text
        .replaceFirst('−', '')
        .replaceFirstMapped(RegExp(r'√(\d+)'), (match) => '√(${match[1]})')
        .split('/');
    return '${value < 0 ? '−' : ''}'
        '${bottom.isEmpty ? top : '($top)⁄(${bottom.first})'}';
  }

  /// The fraction, or null if there is none that is worth showing.
  String? get fraction =>
      !isExact || isInteger || '$numerator$denominator'.length > 14
      ? null
      : _sign('$numerator/$denominator');
}

enum AngleUnit {
  degrees('Grad', 180),
  radians('Bogenmaß', pi),
  gradians('Gon', 200);

  final String title;

  /// Half a turn in this unit.
  final double half;
  const AngleUnit(this.title, this.half);
}

/// Letters that can hold a number.
const calculatorVariables = ['A', 'B', 'C', 'D', 'E', 'F', 'x', 'y', 'M'];

/// Works out [text]. Missing brackets at the end are fine.
CalculatorValue calculate(
  String text, {
  CalculatorValue? answer,
  AngleUnit unit = .degrees,
  Map<String, CalculatorValue> variables = const {},
}) => _Parser(
  _tokens(text),
  answer ?? CalculatorValue.zero,
  unit,
  variables,
).run();

/// [text] as a function of x, for example to draw up a table.
double Function(double x) calculatorFunction(
  String text, {
  CalculatorValue? answer,
  AngleUnit unit = .degrees,
  Map<String, CalculatorValue> variables = const {},
}) {
  final tokens = _tokens(text);
  if (tokens.isEmpty) throw const CalculatorException('Da fehlt noch etwas');
  return _Parser(
    tokens,
    answer ?? CalculatorValue.zero,
    unit,
    variables,
  ).function(tokens);
}

const _functions = {
  'sin⁻¹',
  'cos⁻¹',
  'tan⁻¹',
  'asin',
  'acos',
  'atan',
  'sin',
  'cos',
  'tan',
  'ln',
  'log',
  '√',
  '∛',
  'abs',
  'sinh',
  'cosh',
  'tanh',
  'asinh',
  'acosh',
  'atanh',
  'Int',
  'Intg',
  'Rnd',
  'exp',
};

/// Functions with several values in brackets, set apart by semicolons.
const _lists = {
  'logₐ': 2,
  'ʸ√': 2,
  'ggT': 2,
  'kgV': 2,
  'RanInt': 2,
  '∫': 3,
  'd/dx': 2,
  'Σ': 3,
  'Π': 3,
};
const _constants = {'π', 'pi', 'e', 'Ans', 'Ran#', ...calculatorVariables};
const _signs = {'*': '×', '·': '×', '/': '÷', ':': '÷', '−': '-', '–': '-'};

final _token = RegExp(
  r'\d+(?:[.,]\d*)?|[.,]\d+|(?:sin|cos|tan)⁻¹|⁻¹|logₐ|ʸ√|d/dx|Ran#'
  r'|[A-Za-z]+|[^\s]',
);

List<String> _tokens(String text) {
  final result = <String>[];
  for (final match in _token.allMatches(text)) {
    final token = match[0]!;
    if (!RegExp(r'^[A-Za-z]').hasMatch(token) ||
        token.contains('⁻') ||
        _lists.containsKey(token) ||
        token == 'Ran#') {
      result.add(_signs[token] ?? token);
      continue;
    }
    // Written without a gap, such as "esin" or "Anse".
    var rest = token;
    while (rest.isNotEmpty) {
      String longest(bool Function(String word) fits) => [
        ..._functions,
        ..._lists.keys,
        ..._constants,
        'P',
      ].where(fits).fold('', (a, b) => b.length > a.length ? b : a);
      var word = longest(rest.startsWith);
      // Words may be written in any way, single letters may not: e is a
      // constant and E can hold a number.
      final loose = longest(
        (e) => e.length > 1 && rest.toLowerCase().startsWith(e.toLowerCase()),
      );
      if (loose.length > word.length) word = loose;
      if (word.isEmpty) {
        throw CalculatorException('„$rest“ kenne ich nicht');
      }
      result.add(word);
      rest = rest.substring(word.length);
    }
  }
  return result;
}

class _Parser {
  final List<String> tokens;
  final CalculatorValue answer;
  final AngleUnit unit;
  final Map<String, CalculatorValue> variables;
  int _index = 0;

  _Parser(this.tokens, this.answer, this.unit, this.variables);

  double Function(double x) function(List<String> tokens) =>
      (x) => _Parser(tokens, answer, unit, {
        ...variables,
        'x': CalculatorValue(x),
      }).run().value;

  String? get _next => _index < tokens.length ? tokens[_index] : null;

  bool _take(String token) {
    if (_next != token) return false;
    _index++;
    return true;
  }

  CalculatorValue run() {
    if (tokens.isEmpty) throw const CalculatorException('');
    final result = _sum();
    if (_next == ')') {
      throw const CalculatorException('Eine Klammer zu viel');
    }
    if (_next != null) {
      throw CalculatorException('„$_next“ passt hier nicht');
    }
    if (result.value.isNaN) throw const CalculatorException('Nicht definiert');
    if (result.value.isInfinite) {
      throw const CalculatorException('Das Ergebnis ist zu groß');
    }
    return result;
  }

  CalculatorValue _sum() {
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

  CalculatorValue _product() {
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

  /// Without a sign between them, such as 2π, things belong together more
  /// closely: 1÷2π is 1÷(2π), like on school calculators.
  CalculatorValue _group() {
    var result = _signed();
    while (_startsValue(_next)) {
      result = result * _choose();
    }
    return result;
  }

  bool _startsValue(String? token) =>
      token != null &&
      (token == '(' ||
          _functions.contains(token) ||
          _lists.containsKey(token) ||
          // Behind a number it asks for combinations.
          token != 'C' && _constants.contains(token) ||
          _isNumber(token));

  static bool _isNumber(String token) => RegExp(r'^[.,]?\d').hasMatch(token);

  CalculatorValue _signed() {
    if (_take('-')) return -_signed();
    if (_take('+')) return _signed();
    return _choose();
  }

  CalculatorValue _choose() {
    var result = _power();
    while (_next == 'C' || _next == 'P') {
      final combination = _next == 'C';
      _index++;
      final n = _count(result), k = _count(_power());
      if (k > n) {
        result = CalculatorValue.zero;
        continue;
      }
      var top = BigInt.one, bottom = BigInt.one;
      for (var i = 0; i < k; i++) {
        top *= BigInt.from(n - i);
        if (combination) bottom *= BigInt.from(i + 1);
      }
      result = CalculatorValue.fraction(top, bottom);
    }
    return result;
  }

  int _count(CalculatorValue value) {
    if (!value.isInteger || value.value < 0 || value.value > 1000) {
      throw const CalculatorException('Hier geht nur eine Zahl von 0 bis 1000');
    }
    return value.value.toInt();
  }

  CalculatorValue _power() {
    final base = _postfix();
    return _take('^') ? base.power(_signedPower()) : base;
  }

  CalculatorValue _signedPower() {
    if (_take('-')) return -_signedPower();
    return _power();
  }

  CalculatorValue _postfix() {
    var result = _value();
    while (true) {
      if (_take('!')) {
        final n = _count(result);
        if (n > 170) {
          throw const CalculatorException('Das Ergebnis ist zu groß');
        }
        var product = BigInt.one;
        for (var i = 2; i <= n; i++) {
          product *= BigInt.from(i);
        }
        result = CalculatorValue.fraction(product, BigInt.one);
      } else if (_take('%')) {
        result = result / _whole(100);
      } else if (_take('²')) {
        result = result.power(_whole(2));
      } else if (_take('³')) {
        result = result.power(_whole(3));
      } else if (_take('⁻¹')) {
        result = result.power(_whole(-1));
      } else if (_take('⁄')) {
        result = result / (_take('-') ? -_value() : _value());
      } else if (_take('ᴇ')) {
        final negative = _take('-');
        if (_next == null || !_isNumber(_next!)) {
          throw const CalculatorException('Nach ᴇ fehlt die Hochzahl');
        }
        final exponent = _number(tokens[_index++]);
        if (!exponent.isInteger || exponent.value > 400) {
          throw const CalculatorException('Die Hochzahl passt nicht');
        }
        result = result * _whole(10).power(negative ? -exponent : exponent);
      } else if (_take('°')) {
        // 12°30'15 is written like on a clock.
        for (final (sign, parts) in const [("'", 60), ('"', 3600)]) {
          final next = _next;
          if (next == null || !_isNumber(next)) break;
          _index++;
          result = result + _number(next) / _whole(parts);
          _take(sign);
        }
      } else {
        return result;
      }
    }
  }

  static CalculatorValue _whole(int number) =>
      CalculatorValue.fraction(BigInt.from(number), BigInt.one);

  CalculatorValue _value() {
    final token = _next;
    if (token == null) {
      throw const CalculatorException('Da fehlt noch etwas');
    }
    _index++;
    if (_isNumber(token)) return _number(token);
    if (token == '(') {
      final result = _sum();
      if (_next != null && !_take(')')) {
        throw CalculatorException('„$_next“ passt hier nicht');
      }
      return result;
    }
    if (_lists[token] case final count?) return _list(token, count);
    if (_functions.contains(token)) {
      // With brackets only what they hold counts: sin(30)² is (sin 30)².
      final argument = _next == '('
          ? _value()
          : _next == '-'
          ? _signed()
          : _postfix();
      return _apply(token, argument);
    }
    return switch (token) {
      'π' || 'pi' => const CalculatorValue(pi),
      'e' => const CalculatorValue(e),
      'Ans' => answer,
      'Ran#' => _whole(_random.nextInt(1000)) / _whole(1000),
      _ when calculatorVariables.contains(token) =>
        variables[token] ??
            (throw CalculatorException('$token hat noch keinen Wert')),
      _ => throw CalculatorException('„$token“ passt hier nicht'),
    };
  }

  CalculatorValue _number(String token) {
    final text = token.replaceFirst(',', '.');
    final [whole, ...rest] = text.split('.');
    final digits = rest.isEmpty ? '' : rest.first;
    return CalculatorValue.fraction(
      BigInt.parse('${whole.isEmpty ? '0' : whole}$digits'),
      BigInt.from(10).pow(digits.length),
    );
  }

  static final _random = Random();

  CalculatorValue _list(String name, int count) {
    if (!_take('(')) throw CalculatorException('Nach $name fehlt die Klammer');
    // What is added up or integrated is worked out again for every x.
    final repeats = const {'∫', 'd/dx', 'Σ', 'Π'}.contains(name);
    double Function(double)? inner;
    if (repeats) {
      final start = _index;
      for (var depth = 0; _next != null; _index++) {
        if (_next == '(') depth++;
        if (_next == ')' && --depth < 0) break;
        if (_next == ';' && depth == 0) break;
      }
      if (_index == start) {
        throw const CalculatorException('Da fehlt noch etwas');
      }
      inner = function(tokens.sublist(start, _index));
    }
    final values = <CalculatorValue>[];
    for (var i = repeats ? 1 : 0; i < count; i++) {
      if (i > 0 && !_take(';')) {
        throw CalculatorException(
          '$name braucht $count Angaben, getrennt durch ;',
        );
      }
      values.add(_sum());
    }
    if (_next != null && !_take(')')) {
      throw CalculatorException('„$_next“ passt hier nicht');
    }
    BigInt whole(CalculatorValue value) => value.isInteger
        ? value.numerator!
        : throw CalculatorException('$name geht nur mit ganzen Zahlen');
    switch (name) {
      case 'logₐ':
        final base = values[0].value, x = values[1].value;
        if (base <= 0 || base == 1 || x <= 0) {
          throw const CalculatorException(
            'Der Logarithmus braucht positive Zahlen',
          );
        }
        return _tidy(log(x) / log(base));
      case 'ʸ√':
        final root = values[0], x = values[1];
        final result = x.power(_whole(1) / root);
        final near = CalculatorValue.fraction(
          BigInt.from(result.value.isFinite ? result.value.round() : 0),
          BigInt.one,
        );
        return root.isInteger &&
                x.isExact &&
                near.power(root).value == x.value &&
                near.value.abs() < 1e9
            ? near
            : result;
      case 'ggT':
        return CalculatorValue.fraction(
          whole(values[0]).gcd(whole(values[1])),
          BigInt.one,
        );
      case 'kgV':
        final a = whole(values[0]), b = whole(values[1]);
        if (a == BigInt.zero || b == BigInt.zero) return CalculatorValue.zero;
        return CalculatorValue.fraction((a * b).abs() ~/ a.gcd(b), BigInt.one);
      case 'RanInt':
        final a = whole(values[0]).toInt(), b = whole(values[1]).toInt();
        if (b < a || b - a >= 1 << 32) {
          throw const CalculatorException('Die zweite Zahl muss größer sein');
        }
        return _whole(a + _random.nextInt(b - a + 1));
      case '∫':
        return _tidy(integrate(inner!, values[0].value, values[1].value));
      case 'd/dx':
        return _tidy(derive(inner!, values[0].value));
      default:
        final a = whole(values[0]).toInt(), b = whole(values[1]).toInt();
        if (b - a > 100000) {
          throw const CalculatorException('Das sind zu viele Glieder');
        }
        var result = _whole(name == 'Σ' ? 0 : 1);
        for (var i = a; i <= b; i++) {
          final part = _tidy(inner!(i.toDouble()));
          result = name == 'Σ' ? result + part : result * part;
        }
        return result;
    }
  }

  CalculatorValue _apply(String name, CalculatorValue argument) {
    final x = argument.value;
    final angle = unit == .radians ? x : x / unit.half * pi;
    CalculatorValue inverse(double radians) => radians.isNaN
        ? throw const CalculatorException('Geht nur von −1 bis 1')
        : _tidy(unit == .radians ? radians : radians / pi * unit.half);
    return switch (name) {
      'sin' => _tidy(sin(angle)),
      'cos' => _tidy(cos(angle)),
      'tan' =>
        cos(angle).abs() < 1e-14
            ? throw const CalculatorException('Nicht definiert')
            : _tidy(tan(angle)),
      'asin' || 'sin⁻¹' => inverse(asin(x)),
      'acos' || 'cos⁻¹' => inverse(acos(x)),
      'atan' || 'tan⁻¹' => inverse(atan(x)),
      'ln' || 'log' =>
        x <= 0
            ? throw const CalculatorException(
                'Der Logarithmus braucht eine positive Zahl',
              )
            : _tidy(name == 'ln' ? log(x) : log(x) / ln10),
      'sinh' => _tidy((exp(x) - exp(-x)) / 2),
      'cosh' => _tidy((exp(x) + exp(-x)) / 2),
      'tanh' => _tidy(
        x.abs() > 20 ? x.sign : (exp(2 * x) - 1) / (exp(2 * x) + 1),
      ),
      'asinh' => _tidy(x.sign * log(x.abs() + sqrt(x * x + 1))),
      'acosh' =>
        x < 1
            ? throw const CalculatorException('Geht nur ab 1')
            : _tidy(log(x + sqrt(x * x - 1))),
      'atanh' =>
        x.abs() >= 1
            ? throw const CalculatorException('Geht nur zwischen −1 und 1')
            : _tidy(log((1 + x) / (1 - x)) / 2),
      'exp' => CalculatorValue(exp(x)),
      // Int cuts off, Intg goes down to the next whole number.
      'Int' || 'Intg' =>
        !x.isFinite
            ? argument
            : argument.isExact
            ? CalculatorValue.fraction(
                name == 'Int' || !argument.numerator!.isNegative
                    ? argument.numerator! ~/ argument.denominator!
                    : -((-argument.numerator! +
                              argument.denominator! -
                              BigInt.one) ~/
                          argument.denominator!),
                BigInt.one,
              )
            : _tidy(name == 'Int' ? x.truncateToDouble() : x.floorToDouble()),
      'Rnd' => _tidy(double.parse(x.toStringAsPrecision(10))),
      '√' => argument.squareRoot(),
      '∛' => _tidy(x < 0 ? -pow(-x, 1 / 3) : pow(x, 1 / 3)),
      _ => argument.value < 0 ? -argument : argument,
    };
  }

  /// Takes the error of the last binary digits out, so that sin 30° is
  /// exactly ½ and cos 90° is 0.
  static CalculatorValue _tidy(num value) {
    final doubled = value * 2;
    final rounded = doubled.roundToDouble();
    if ((doubled - rounded).abs() < 1e-13 && rounded.abs() < 1e9) {
      return CalculatorValue.fraction(BigInt.from(rounded), BigInt.two);
    }
    return CalculatorValue(value.toDouble());
  }
}

/// Points and weights of the rule by Gauss and Kronrod with 15 points.
const _kronrod = [
  (
    0.991455371120812639206854697526329,
    0.022935322010529224963732008058970,
    .0,
  ),
  (
    0.949107912342758524526189684047851,
    0.063092092629978553290700663189204,
    0.129484966168869693270611432679082,
  ),
  (
    0.864864423359769072789712788640926,
    0.104790010322250183839876322541518,
    .0,
  ),
  (
    0.741531185599394439863864773280788,
    0.140653259715525918745189590510238,
    0.279705391489276667901467771423780,
  ),
  (
    0.586087235467691130294144258736310,
    0.169004726639267902826583426598550,
    .0,
  ),
  (
    0.405845151377397166906606412076961,
    0.190350578064785409913256402421014,
    0.381830050505118944950369775488975,
  ),
  (
    0.207784955007898467600689403773245,
    0.204432940075298892414161999234649,
    .0,
  ),
  (
    0.0,
    0.209482141084727828012999174891714,
    0.417959183673469387755102040816327,
  ),
];

/// The integral of [function] from [a] to [b]. It looks closer where the
/// function bends more.
double integrate(double Function(double) function, double a, double b) {
  if (a == b) return 0;
  var calls = 0;
  double part(double a, double b, double tolerance, int depth) {
    final middle = (a + b) / 2, half = (b - a) / 2;
    var fine = .0, coarse = .0;
    for (final (at, weight, rough) in _kronrod) {
      final sum = at == 0
          ? function(middle)
          : function(middle - half * at) + function(middle + half * at);
      fine += weight * sum;
      coarse += rough * sum;
    }
    calls += 15;
    fine *= half;
    coarse *= half;
    if ((fine - coarse).abs() <= max(tolerance, fine.abs() * 1e-13) ||
        depth > 45) {
      return fine;
    }
    if (calls > 200000) {
      throw const CalculatorException(
        'Das Integral lässt sich nicht berechnen',
      );
    }
    return part(a, middle, tolerance / 2, depth + 1) +
        part(middle, b, tolerance / 2, depth + 1);
  }

  // Several parts at the start, so that no narrow peak is overlooked.
  var result = .0;
  for (var i = 0; i < 8; i++) {
    result += part(a + (b - a) * i / 8, a + (b - a) * (i + 1) / 8, 1e-12, 0);
  }
  return result;
}

/// The slope of [function] at [x], from ever smaller steps.
double derive(double Function(double) function, double x) {
  var step = max(x.abs(), 1.0) * .1;
  final table = <List<double>>[];
  var best = double.nan, error = double.infinity;
  for (var i = 0; i < 12; i++) {
    final row = [(function(x + step) - function(x - step)) / (2 * step)];
    var factor = 2.56;
    for (var j = 0; j < i; j++) {
      row.add((row[j] * factor - table[i - 1][j]) / (factor - 1));
      factor *= 2.56;
      final now = max(
        (row[j + 1] - row[j]).abs(),
        (row[j + 1] - table[i - 1][j]).abs(),
      );
      if (now <= error) {
        error = now;
        best = row[j + 1];
      }
    }
    if (i > 0 && (row[i] - table[i - 1][i - 1]).abs() > 2 * error) break;
    table.add(row);
    step /= 1.6;
  }
  if (best.isNaN || error > max(best.abs(), 1.0) * 1e-3) {
    throw const CalculatorException('Hier gibt es keine Ableitung');
  }
  return best;
}

/// Where [function] becomes zero, as close to [start] as it can be found.
double solve(double Function(double) function, double start) {
  double? value(double x) {
    try {
      final y = function(x);
      return y.isFinite ? y : null;
    } on CalculatorException {
      return null;
    }
  }

  if (value(start) == 0) return start;
  // Newton first, it also finds places where the curve only touches zero.
  var x = start;
  for (var i = 0; i < 60; i++) {
    final y = value(x);
    if (y == null) break;
    if (y == 0) return x;
    final step = max(x.abs(), 1.0) * 1e-6;
    final right = value(x + step), left = value(x - step);
    if (right == null || left == null || right == left) break;
    final next = x - y * 2 * step / (right - left);
    if (!next.isFinite) break;
    if ((next - x).abs() <= max(next.abs(), 1.0) * 1e-14) {
      if (y.abs() < 1e-8) return next;
      break;
    }
    x = next;
  }
  final last = value(x);
  if (last != null && last.abs() < 1e-13) return x;
  // Then a change of sign, searched outwards from the start.
  for (var width = .01; width < 1e9; width *= 1.25) {
    for (final side in const [1.0, -1.0]) {
      var a = start + side * width / 1.25, b = start + side * width;
      if (width == .01) a = start;
      var ya = value(a);
      final yb = value(b);
      if (ya == null || yb == null || ya.sign == yb.sign) continue;
      for (var i = 0; i < 200; i++) {
        final middle = (a + b) / 2, y = value(middle);
        if (y == null || middle == a || middle == b) break;
        if (y == 0) return middle;
        if (y.sign == ya!.sign) {
          a = middle;
          ya = y;
        } else {
          b = middle;
        }
      }
      // At a pole the sign changes too, but the value is far from zero.
      if ((value(a) ?? 1).abs() < 1e-6) return a;
    }
  }
  throw const CalculatorException('Keine Lösung gefunden');
}

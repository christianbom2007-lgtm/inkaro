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

  /// The fraction, or null if there is none that is worth showing.
  String? get fraction =>
      !isExact || isInteger || '$numerator$denominator'.length > 14
      ? null
      : _sign('$numerator/$denominator');
}

/// Works out [text]. Missing brackets at the end are fine.
CalculatorValue calculate(
  String text, {
  CalculatorValue? answer,
  bool degrees = true,
}) => _Parser(_tokens(text), answer ?? CalculatorValue.zero, degrees).run();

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
};
const _constants = {'π', 'pi', 'e', 'Ans'};
const _signs = {'*': '×', '·': '×', '/': '÷', ':': '÷', '−': '-', '–': '-'};

final _token = RegExp(
  r'\d+(?:[.,]\d*)?|[.,]\d+|(?:sin|cos|tan)⁻¹|[A-Za-z]+|[^\s]',
);

List<String> _tokens(String text) {
  final result = <String>[];
  for (final match in _token.allMatches(text)) {
    final token = match[0]!;
    if (!RegExp(r'^[A-Za-z]').hasMatch(token) || token.contains('⁻')) {
      result.add(_signs[token] ?? token);
      continue;
    }
    // Written without a gap, such as "esin" or "Anse".
    var rest = token;
    while (rest.isNotEmpty) {
      final word = [..._functions, ..._constants, 'C', 'P']
          .where((e) => rest.toLowerCase().startsWith(e.toLowerCase()))
          .fold('', (a, b) => b.length > a.length ? b : a);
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
  final bool degrees;
  int _index = 0;

  _Parser(this.tokens, this.answer, this.degrees);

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
          _constants.contains(token) ||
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

  CalculatorValue _apply(String name, CalculatorValue argument) {
    final x = argument.value;
    final angle = degrees ? x * pi / 180 : x;
    CalculatorValue inverse(double radians) => radians.isNaN
        ? throw const CalculatorException('Geht nur von −1 bis 1')
        : _tidy(degrees ? radians * 180 / pi : radians);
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

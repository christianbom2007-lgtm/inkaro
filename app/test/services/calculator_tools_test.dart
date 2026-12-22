import 'package:butterfly/services/calculator.dart';
import 'package:butterfly/services/calculator_tools.dart';
import 'package:flutter_test/flutter_test.dart';

Matcher _near(double value) => closeTo(value, 1e-9);

void main() {
  test('Primfaktoren', () {
    expect(primeFactors(360), [(2, 3), (3, 2), (5, 1)]);
    expect(primeFactors(97), [(97, 1)]);
    expect(primeFactors(9999999999973), isNotEmpty);
    expect(() => primeFactors(1), throwsA(isA<CalculatorException>()));
  });

  test('komplexe Zahlen', () {
    String run(String text) => calculateComplex(text).toString();
    expect(run('(2+3i)×(1−i)'), '5 + i');
    expect(run('i²'), '−1');
    expect(run('√(-4)'), '2i');
    expect(run('(1+i)÷(1-i)'), 'i');
    expect(run('abs(3+4i)'), '5');
    expect(run('arg(1+i)'), '45');
    expect(run('conj(2-i)'), '2 + i');
    expect(run('2∠90'), '2i');
    expect(run('(1+i)^4'), '−4');
    expect(run('2i^2'), '−2');
    expect(calculateComplex('3+4i').toPolar(.degrees), startsWith('5 ∠ 53,13'));
    expect(() => run('2+'), throwsA(isA<CalculatorException>()));
    expect(() => run('1÷0'), throwsA(isA<CalculatorException>()));
  });

  test('Matrizen', () {
    const a = [
      [1.0, 2.0],
      [3.0, 4.0],
    ];
    expect(matrixDeterminant(a), -2);
    expect(matrixInverse(a), [
      [-2, 1],
      [1.5, -.5],
    ]);
    expect(matrixMultiply(a, matrixInverse(a)), [
      [1, 0],
      [0, 1],
    ]);
    expect(matrixTranspose(a)[0], [1, 3]);
    expect(matrixAdd(a, a, -1), [
      [0, 0],
      [0, 0],
    ]);
    expect(
      matrixDeterminant([
        [0, 0, 1],
        [0, 1, 0],
        [1, 0, 0],
      ]),
      -1,
    );
    expect(
      () => matrixInverse([
        [1, 2],
        [2, 4],
      ]),
      throwsA(isA<CalculatorException>()),
    );
  });

  test('Gleichungssysteme', () {
    expect(
      solveLinear([
        [2, 1, -1, 8],
        [-3, -1, 2, -11],
        [-2, 1, 2, -3],
      ]),
      [2, 3, -1],
    );
    expect(
      () => solveLinear([
        [1, 1, 1],
        [2, 2, 2],
      ]),
      throwsA(
        isA<CalculatorException>().having(
          (e) => e.message,
          '',
          contains('Unendlich'),
        ),
      ),
    );
    expect(
      () => solveLinear([
        [1, 1, 1],
        [2, 2, 3],
      ]),
      throwsA(
        isA<CalculatorException>().having(
          (e) => e.message,
          '',
          contains('Keine'),
        ),
      ),
    );
  });

  test('Nullstellen von Polynomen', () {
    String run(List<double> factors) => polynomialRoots(factors).join(' | ');
    expect(run([1, -5, 6]), '2 | 3');
    expect(run([1, 0, 1]), '−i | i');
    expect(run([1, -6, 11, -6]), '1 | 2 | 3');
    expect(run([1, -3, 3, -1]), '1 | 1 | 1');
    expect(run([1, 0, -5, 0, 4]), '−2 | −1 | 1 | 2');
    expect(run([2, -8]), '4');
    expect(run([1, 0, 0, -8]).split(' | '), contains('2'));
    expect(run([1, -4, 5, -2]), '1 | 1 | 2');
  });

  test('Ungleichungen', () {
    String run(List<double> factors, String sign) => solveInequality(
      factors,
      above: sign.startsWith('>'),
      orEqual: sign.endsWith('='),
    );
    expect(run([1, -5, 6], '>'), 'x < 2  oder  x > 3');
    expect(run([1, -5, 6], '<='), '2 ≤ x ≤ 3');
    expect(run([1, 0, 1], '>'), 'Alle Zahlen');
    expect(run([1, 0, 1], '<'), 'Keine Lösung');
    expect(run([1, -2, 1], '<='), 'x = 1');
    expect(run([1, -2, 1], '>='), 'Alle Zahlen');
    expect(run([1, -2, 1], '>'), 'x < 1  oder  x > 1');
    expect(run([1, 0, -1, 0], '>'), '−1 < x < 0  oder  x > 1');
  });

  test('Statistik', () {
    final result = {
      for (final (name, value) in describe([2, 4, 4, 4, 5, 5, 7, 9]))
        name: value,
    };
    expect(result['Mittelwert x̄'], 5);
    expect(result['Streuung σ'], 2);
    expect(result['Median'], 4.5);
    expect(result['Unteres Quartil'], 4);
    expect(result['Oberes Quartil'], 6);
    expect(describe([3]).last.$2, 3);
  });

  test('Regression', () {
    final line = regression(.linear, [(1, 3), (2, 5), (3, 7)]);
    expect(line.factors, [_near(1), _near(2)]);
    expect(line.r2, _near(1));
    final curve = regression(.quadratic, [(0, 1), (1, 2), (2, 5), (3, 10)]);
    expect(curve.factors, [_near(1), _near(0), _near(1)]);
    final grows = regression(.exponential, [(0, 2), (1, 4), (2, 8)]);
    expect(grows.factors.first, _near(2));
    expect(grows.curve(3), _near(16));
    expect(regression(.power, [(1, 3), (2, 12), (4, 48)]).factors, [
      _near(3),
      _near(2),
    ]);
    expect(
      () => regression(.linear, [(1, 1), (1, 2)]),
      throwsA(isA<CalculatorException>()),
    );
  });

  test('Verteilungen', () {
    expect(normalBelow(0), .5);
    expect(normalBelow(1.96), closeTo(.9750021048517795, 1e-13));
    expect(normalBelow(-5), closeTo(2.866515718791939e-7, 1e-18));
    expect(normalBetween(85, 115, 100, 15), closeTo(.6826894921370859, 1e-12));
    expect(normalInverse(.975, 0, 1), closeTo(1.959963984540054, 1e-10));
    expect(normalDensity(0, 0, 1), closeTo(.3989422804014327, 1e-14));
    expect(binomial(3, 10, .5), closeTo(.1171875, 1e-12));
    expect(binomialBetween(0, 10, 10, .3), _near(1));
    expect(poisson(2, 3), closeTo(.22404180765538775, 1e-13));
    expect(poissonBetween(0, 2, 3), closeTo(.42319008112684353, 1e-13));
  });

  test('Zahlensysteme', () {
    expect(calculateBase('FF+1', 16), BigInt.from(256));
    expect(calculateBase('1100 and 1010', 2), BigInt.from(8));
    expect(calculateBase('1100 xor 1010', 2), BigInt.from(6));
    expect(calculateBase('not 0', 10), BigInt.from(-1));
    expect(calculateBase('2+3×4', 10), BigInt.from(14));
    expect(calculateBase('1 << 10', 10), BigInt.from(1024));
    expect(() => calculateBase('12', 2), throwsA(isA<CalculatorException>()));
  });

  test('Konstanten und Einheiten', () {
    for (final (name, _, value, _) in calculatorConstants) {
      expect(calculate(value).value, greaterThan(0), reason: name);
    }
    expect(convertUnit('Länge', 'km', 'm', 1.5), 1500);
    expect(convertUnit('Geschwindigkeit', 'km/h', 'm/s', 36), _near(10));
    expect(convertUnit('Temperatur', '°C', '°F', 100), 212);
    expect(convertUnit('Temperatur', '°F', 'K', 32), _near(273.15));
  });
}

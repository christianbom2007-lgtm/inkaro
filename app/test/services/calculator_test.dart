import 'package:butterfly/services/calculator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  String run(
    String text, {
    AngleUnit unit = .degrees,
    CalculatorValue? answer,
    Map<String, CalculatorValue> variables = const {},
  }) =>
      calculate(text, unit: unit, answer: answer, variables: variables).decimal;

  test('rechnet in der richtigen Reihenfolge', () {
    expect(run('2+3×4'), '14');
    expect(run('(2+3)×4'), '20');
    expect(run('-2^2'), '−4');
    expect(run('2^3^2'), '512');
    expect(run('2^-1'), '0,5');
    expect(run('10-4-3'), '3');
    expect(run('100÷10÷5'), '2');
    expect(run('2(3+4)'), '14');
    expect(run('1÷2π'), '0,1591549431');
    expect(run('0,1+0,2'), '0,3');
    expect(run('5!'), '120');
    expect(run('200×15%'), '30');
    expect(run('3²+4²'), '25');
  });

  test('Brüche bleiben genau', () {
    expect(calculate('1÷3+1÷6').fraction, '1/2');
    expect(calculate('1÷3').fraction, '1/3');
    expect(calculate('1÷3×3').decimal, '1');
    expect(calculate('√(4÷9)').fraction, '2/3');
    expect(calculate('√2').fraction, isNull);
    expect(calculate('-3÷4').fraction, '−3/4');
  });

  test('Wurzeln, Winkel und Logarithmen', () {
    expect(run('√9'), '3');
    expect(run('∛27'), '3');
    expect(run('∛-8'), '−2');
    expect(run('8^(1÷3)'), '2');
    expect(run('sin30'), '0,5');
    expect(run('cos(90)'), '0');
    expect(run('sin(π÷2)', unit: .radians), '1');
    expect(run('sin⁻¹(1)'), '90');
    expect(run('tan45'), '1');
    expect(run('ln e'), '1');
    expect(run('log1000'), '3');
    expect(run('2sin(30'), '1');
  });

  test('Stochastik und letztes Ergebnis', () {
    expect(run('49C6'), '13983816');
    expect(run('5P2'), '20');
    expect(run('Ans×2', answer: calculate('1÷3')), '0,6666666667');
  });

  test('große und kleine Zahlen', () {
    expect(run('10^15'), '1·10^15');
    expect(run('1÷10^12'), '1·10^−12'.replaceFirst('−', '-'));
    expect(run('123456,789×2'), '246913,578');
  });

  test('sagt, was nicht geht', () {
    for (final (text, message) in [
      ('1÷0', 'Durch 0'),
      ('√-1', 'negativen'),
      ('tan90', 'Nicht definiert'),
      ('2+', 'fehlt'),
      ('2)', 'Klammer'),
      ('ln0', 'positive'),
      ('sin⁻¹2', 'von −1 bis 1'),
      ('2,5!', '0 bis 1000'),
      ('hallo', 'kenne ich nicht'),
      ('200!', 'zu groß'),
      ('10^999', 'zu groß'),
    ]) {
      expect(
        () => calculate(text),
        throwsA(
          isA<CalculatorException>().having(
            (e) => e.message,
            text,
            contains(message),
          ),
        ),
      );
    }
  });

  test('erweiterte Funktionen', () {
    expect(run('logₐ(2;1024)'), '10');
    expect(run('ʸ√(5;243)'), '3');
    expect(run('ʸ√(3;-27)'), '−3');
    expect(run('ggT(84;36)'), '12');
    expect(run('kgV(12;18)'), '36');
    expect(run('4⁻¹'), '0,25');
    expect(run('sin⁻¹(0,5)'), '30');
    expect(run('asinh(sinh(2))'), '2');
    expect(run('atanh(tanh(0,5))'), '0,5');
    expect(run('Int(-2,7)'), '−2');
    expect(run('Intg(-2,7)'), '−3');
    expect(run('Intg(-3)'), '−3');
    expect(run('1,5ᴇ3'), '1500');
    expect(run('2ᴇ-2×3'), '0,06');
    expect(run("12°30'"), '12,5');
    expect(run("1°30'36\""), '1,51');
    expect(run('sin(100)', unit: .gradians), '1');
    expect(run('5C2'), '10');
    final random = calculate('RanInt(3;7)').value;
    expect(random, inInclusiveRange(3, 7));
    expect(calculate('Ran#').value, inInclusiveRange(0, .999));
  });

  test('Speicher und Buchstaben', () {
    final variables = {
      'A': calculate('5'),
      'C': calculate('2'),
      'x': calculate('3'),
    };
    expect(run('2A+x²', variables: variables), '19');
    expect(run('C×3', variables: variables), '6');
    expect(run('AC2', variables: variables), '10');
    expect(() => calculate('B+1'), throwsA(isA<CalculatorException>()));
  });

  test('Integral, Ableitung, Summe und Produkt', () {
    expect(run('∫(x²;0;3)'), '9');
    expect(run('∫(sin(x);0;π)', unit: .radians), '2');
    expect(run('∫(1÷√(x);0;1)').substring(0, 3), anyOf('2', '1,9', '2,0'));
    expect(calculate('∫(e^(-(x²));-10;10)').value, closeTo(1.7724538509, 1e-9));
    expect(calculate('d/dx(x³;2)').value, closeTo(12, 1e-9));
    expect(calculate('d/dx(sin(x);0)', unit: .radians).value, closeTo(1, 1e-9));
    expect(run('Σ(x;1;100)'), '5050');
    expect(run('Σ(1÷x²;1;3)').substring(0, 6), '1,3611');
    expect(run('Π(x;1;5)'), '120');
    expect(run('2×Σ(Σ(x;1;3)+x;1;2)'), '30');
  });

  test('Lösen', () {
    double find(String text, double start) =>
        solve(calculatorFunction(text, unit: .radians), start);
    expect(find('x²-2', 1), closeTo(1.41421356237, 1e-10));
    expect(find('cos(x)-x', 0), closeTo(.739085133215, 1e-10));
    expect(find('(x-3)²', 0), closeTo(3, 1e-4));
    expect(find('ln(x)-1', 1), closeTo(2.71828182846, 1e-9));
    expect(find('x³-1000', 1), closeTo(10, 1e-9));
    expect(() => find('x²+1', 0), throwsA(isA<CalculatorException>()));
  });

  test('andere Schreibweisen', () {
    Map<String, String> forms(String text) => {
      for (final (name, form) in calculate(text, unit: .radians).forms)
        name: form,
    };
    expect(forms('7÷3')['Gemischt'], '2 1/3');
    expect(forms('√12')['Mit Wurzel'], '2√3');
    expect(forms('√2÷2')['Mit Wurzel'], '√2/2');
    expect(forms('-3π÷4')['Mit π'], '−3π/4');
    expect(forms('12345')['Technisch'], '12,345·10^3');
    expect(forms('1000')['Technisch'], '1·10^3');
    expect(forms('12,5')['Grad, Minuten, Sekunden'], '12°30\'0"');
    expect(forms('ln2').keys, isNot(contains('Mit Wurzel')));
  });
}

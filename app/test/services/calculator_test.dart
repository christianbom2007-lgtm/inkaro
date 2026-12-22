import 'package:butterfly/services/calculator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  String run(String text, {bool degrees = true, CalculatorValue? answer}) =>
      calculate(text, degrees: degrees, answer: answer).decimal;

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
    expect(run('sin(π÷2)', degrees: false), '1');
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
}

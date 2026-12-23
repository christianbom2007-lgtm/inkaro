import 'dart:math';

import 'package:butterfly/services/calculator.dart';
import 'package:butterfly/services/calculator_input.dart';
import 'package:butterfly/widgets/textbook.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// The caret is written as a bar.
CalculatorInput read(String text) =>
    (text: text.replaceFirst('|', ''), at: text.indexOf('|'));
String show(CalculatorInput input) =>
    input.text.replaceRange(input.at, input.at, '|');

void main() {
  test('Bruch nimmt mit, was davor steht', () {
    for (final (before, after) in const [
      ('|', '(|)⁄()'),
      ('12|', '(12)⁄(|)'),
      ('3+2π|', '3+(2π)⁄(|)'),
      ('(1+2)|', '(1+2)⁄(|)'),
      ('5×√(2)|+1', '5×(√(2))⁄(|)+1'),
      ('√(4|)', '√((4)⁄(|))'),
      ('3^(2)|', '(3^(2))⁄(|)'),
      ('1+|', '1+(|)⁄()'),
      ('(1)⁄(2)|', '((1)⁄(2))⁄(|)'),
    ]) {
      expect(show(writeFraction(read(before))), after, reason: before);
    }
  });

  test('Löschen geht in Brüche hinein und löst sie erst vorn auf', () {
    for (final (before, after) in const [
      ('12|', '1|'),
      ('(1)⁄(23)|', '(1)⁄(2|)'),
      ('(1)⁄(|)', '1|'),
      ('(1)⁄(|2)', '1|2'),
      ('(|1)⁄(2)', '|12'),
      ('√(|)', '|'),
      ('√(2)|', '√(|)'),
      ('3^(|2)', '3|2'),
      ('(1+2)|', '(1+2|'),
      ('sin(|', '|'),
      ('5sin⁻¹(|', '5|'),
      ('∫(|;;)', '|'),
      ('∫(x;1|;)', '∫(x;|;)'),
      ('∫(x;|;)', '∫(|;;)'),
      ('Ans|', '|'),
      ('2x³⁻¹|', '2x³|'),
      ('|7', '|7'),
    ]) {
      expect(show(eraseBefore(read(before))), after, reason: before);
    }
  });

  test('Klammern bleiben immer in Paaren', () {
    final random = Random(5);
    for (var i = 0; i < 1500; i++) {
      CalculatorInput input = (text: '', at: 0);
      for (var n = random.nextInt(24); n >= 0; n--) {
        input = switch (random.nextInt(9)) {
          0 || 1 => writeFraction(input),
          2 => writeInto(input, '√()', 2),
          3 => writeInto(input, '^()', 2),
          4 => writeInto(input, '∫(;;)', 2),
          // Only places that can be tapped.
          5 => (
            text: input.text,
            at: TextbookLayout(input.text, const TextStyle(fontSize: 20))
                .nearest(
                  Offset(random.nextDouble() * 200, random.nextDouble() * 80),
                ),
          ),
          6 || 7 => eraseBefore(input),
          _ => writeInto(input, '7'),
        };
        expect(input.at, inInclusiveRange(0, input.text.length));
      }
      // Everything can be taken away again.
      final before = input.text;
      input = (text: input.text, at: input.text.length);
      for (var n = 0; n < 200 && input.at > 0; n++) {
        input = eraseBefore(input);
      }
      expect(input.text, '', reason: before);
    }
  });

  test('Brüche rechnen und Ergebnisse stehen genau da', () {
    String exact(String text) => calculate(text).exact;
    expect(exact('(1)⁄(3)+(1)⁄(6)'), '(1)⁄(2)');
    expect(exact('−(5)⁄(6)'), '−(5)⁄(6)');
    expect(exact('2(1)⁄(2)'), '1');
    expect(exact('((1)⁄(2))⁄(4)'), '(1)⁄(8)');
    expect(exact('√((1)⁄(4))'), '(1)⁄(2)');
    expect(exact('√(72)'), '6√(2)');
    expect(exact('√(2)÷2'), '(√(2))⁄(2)');
    expect(exact('5π÷6'), '(5π)⁄(6)');
    expect(exact('2^(10)'), '1024');
    expect(exact('sin(20)'), calculate('sin(20)').decimal);
    expect(() => calculate('(1)⁄()'), throwsA(isA<CalculatorException>()));
    expect(() => calculate('(1)⁄(0)'), throwsA(isA<CalculatorException>()));
  });
}

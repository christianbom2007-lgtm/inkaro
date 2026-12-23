import 'dart:typed_data';

/// Ends a program that was too greedy or that uses what is not there.
class Halt implements Exception {
  final String message;
  final int? line;
  const Halt(this.message, [this.line]);
  @override
  String toString() => line == null ? message : 'Zeile $line: $message';
}

/// What a program may use. There is no way out of it: a program sees nothing
/// but its own values, no files, no network and nothing of the app.
class Limits {
  static const _mostText = 40000, _mostRoom = 16000000, mostLength = 2000000;
  static const deepest = 400;

  final void Function(String text) write;
  int _written = 0, _room = 0, depth = 0;
  Limits(this.write);

  void out(String text) {
    if (_written + text.length > _mostText) {
      write(text.substring(0, _mostText - _written));
      throw const Halt('Die Ausgabe ist zu lang, hier ist Schluss.');
    }
    _written += text.length;
    write(text);
  }

  /// Has to be asked before anything becomes larger by [count].
  void grow(int count) {
    _room += count;
    if (count > mostLength || _room > _mostRoom) {
      throw const Halt('Das Programm braucht zu viel Speicher.');
    }
  }
}

/// [value] with [digits] places, from its exact value. Halves go to the even
/// neighbour like in Python, or upwards like in JavaScript.
String fixed(double value, int digits, {bool even = true}) {
  final bits = (ByteData(8)..setFloat64(0, value)).getUint64(0);
  final negative = bits < 0;
  final exponent = (bits >> 52) & 0x7ff;
  final fraction = bits & 0xfffffffffffff;
  final mantissa = BigInt.from(
    exponent == 0 ? fraction : fraction | 0x10000000000000,
  );
  final power = (exponent == 0 ? 1 : exponent) - 1075;
  var top = mantissa * BigInt.from(10).pow(digits), bottom = BigInt.one;
  if (power > 0) {
    top <<= power;
  } else {
    bottom <<= -power;
  }
  var whole = top ~/ bottom;
  final twice = (top - whole * bottom) * BigInt.two;
  final side = twice.compareTo(bottom);
  if (side > 0 || side == 0 && (!even || whole.isOdd)) whole += BigInt.one;
  var text = '$whole'.padLeft(digits + 1, '0');
  if (digits > 0) {
    final at = text.length - digits;
    text = '${text.substring(0, at)}.${text.substring(at)}';
  }
  return negative ? '-$text' : text;
}

/// The shortest digits that give [value] back, and its exponent.
(String digits, int exponent) shortest(double value) {
  final [mantissa, exponent] = value.abs().toStringAsExponential().split('e');
  return (mantissa.replaceAll('.', ''), int.parse(exponent));
}

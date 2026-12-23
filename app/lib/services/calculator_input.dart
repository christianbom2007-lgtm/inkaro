/// A calculation while it is being written: the text and the place in it.
///
/// Fractions, roots and powers are kept in brackets that nobody sees, so
/// `(1)⁄(2)` is one half. Everything here keeps these brackets in pairs.
typedef CalculatorInput = ({String text, int at});

/// Signs whose brackets are not shown.
const _hidden = {'√', '∛', '^', '⁄'};

/// Functions with several places to fill in.
const _lists = ['∫', 'Σ', 'Π', 'logₐ', 'ʸ√', 'd/dx'];

final _word = RegExp(
  r'(?:sin⁻¹|cos⁻¹|tan⁻¹|logₐ|ʸ√|d/dx|Ran#|⁻¹|[A-Za-z]{2,}|[∫ΣΠ](?=\()|[A-Za-z])\(?$',
);

/// Where the bracket that opens at [open] closes, or null.
int? _closing(String text, int open) {
  for (var i = open, depth = 0; i < text.length; i++) {
    if (text[i] == '(') depth++;
    if (text[i] == ')' && --depth == 0) return i;
  }
  return null;
}

/// Where the bracket that closes at [close] opens, or null.
int? _opening(String text, int close) {
  for (var i = close, depth = 0; i >= 0; i--) {
    if (text[i] == ')') depth++;
    if (text[i] == '(' && --depth == 0) return i;
  }
  return null;
}

String? _listBefore(String text, int open) {
  final before = text.substring(0, open);
  return _lists.where(before.endsWith).firstOrNull;
}

/// Whether nobody sees the bracket that opens at [open].
bool _isHidden(String text, int open) {
  if (open > 0 && _hidden.contains(text[open - 1])) return true;
  if (_listBefore(text, open) != null) return true;
  final close = _closing(text, open);
  return close != null && close + 1 < text.length && text[close + 1] == '⁄';
}

/// Writes [insert] at the caret, which then stands [inside] it.
CalculatorInput writeInto(CalculatorInput input, String insert, [int? inside]) {
  final (:text, :at) = input;
  return (
    text: text.replaceRange(at, at, insert),
    at: at + (inside ?? insert.length),
  );
}

/// Turns what stands before the caret into the top of a fraction, up to the
/// last plus, minus or sign like it.
CalculatorInput writeFraction(CalculatorInput input) {
  final (:text, :at) = input;
  var start = at;
  for (var depth = 0; start > 0; start--) {
    final sign = text[start - 1];
    if (sign == ')') depth++;
    if (sign == '(' && --depth < 0) break;
    final tens = start > 1 && text[start - 2] == 'ᴇ';
    if (depth == 0 && !tens && '+−-×÷·*/=;'.contains(sign)) break;
  }
  if (start == at) return writeInto(input, '()⁄()', 1);
  var top = text.substring(start, at);
  if (top[0] != '(' || _closing(top, 0) != top.length - 1) top = '($top)';
  return (
    text: text.replaceRange(start, at, '$top⁄()'),
    at: start + top.length + 2,
  );
}

/// Takes away what stands before the caret. A fraction, a root or a power is
/// entered from behind first, and only falls apart at its beginning.
CalculatorInput eraseBefore(CalculatorInput input) {
  var (:text, :at) = input;
  while (at > 0) {
    final sign = text[at - 1];
    if (sign == ')') {
      final open = _opening(text, at - 1);
      if (open == null || !_isHidden(text, open)) break;
      at--;
      continue;
    }
    if (sign == ';') {
      at--;
      continue;
    }
    if (sign == '(' && _isHidden(text, at - 1)) return _open(text, at - 1);
    break;
  }
  if (at == 0) return (text: text, at: 0);
  final word = _word.firstMatch(text.substring(0, at));
  final start = word?.start ?? at - 1;
  return (text: text.replaceRange(start, at, ''), at: start);
}

/// Removes a structure and leaves what stood in it.
CalculatorInput _open(String text, int open) {
  final close = _closing(text, open) ?? text.length;
  final inside = text.substring(open + 1, close);
  final end = (close + 1).clamp(0, text.length);
  if (_listBefore(text, open) case final name?) {
    final start = open - name.length;
    final rest = inside.replaceAll(';', '');
    return (text: text.replaceRange(start, end, rest), at: start);
  }
  if (open > 0 && text[open - 1] == '⁄') {
    // From the lower part back into the upper one.
    var start = open - 1, top = '';
    if (start > 0 && text[start - 1] == ')') {
      final first = _opening(text, start - 1);
      if (first != null) {
        top = text.substring(first + 1, start - 1);
        start = first;
      }
    }
    return (
      text: text.replaceRange(start, end, '$top$inside'),
      at: start + top.length,
    );
  }
  if (open > 0 && _hidden.contains(text[open - 1])) {
    return (text: text.replaceRange(open - 1, end, inside), at: open - 1);
  }
  // The upper part, with a lower one behind it.
  var last = end + 1, bottom = '';
  if (last < text.length && text[last] == '(') {
    final close = _closing(text, last);
    if (close != null) {
      bottom = text.substring(last + 1, close);
      last = close + 1;
    }
  }
  return (
    text: text.replaceRange(open, last.clamp(0, text.length), '$inside$bottom'),
    at: open,
  );
}

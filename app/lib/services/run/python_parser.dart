part of 'python.dart';

typedef Ev = Object? Function(Env env);

/// Writes a value to a place.
typedef Put = void Function(Env env, Object? value);

enum _T { name, number, text, op, newline, indent, dedent, end }

class _Token(
  final _T type,
  final String text,
  final int line, [
  final Object? value,
]);

/// Pieces of a string: plain text, or an expression with how to show it.
class _Text(final List<Object> parts);

class _Hole(final Ev value, final String show, final _Text? spec);

const _keywords = {
  'and', 'as', 'assert', 'async', 'await', 'break', 'class', 'continue', //
  'def', 'del', 'elif', 'else', 'except', 'False', 'finally', 'for', 'from',
  'global', 'if', 'import', 'in', 'is', 'lambda', 'None', 'nonlocal', 'not',
  'or', 'pass', 'raise', 'return', 'True', 'try', 'while', 'with', 'yield',
};

/// What a statement did with the way through the program.
class _Signal {
  static const next = _Signal('continue'), stop = _Signal('break');
  final String name;
  const _Signal(this.name);
}

class _Return(final Object? value) extends _Signal {
  this : super('return');
}

abstract class Stmt {
  int line = 0;
  _Signal? exec(Env env);

  /// The same for a function that yields. [end] is told how it went on.
  Iterable<Object?> gen(Env env, void Function(_Signal?) end) sync* {
    end(exec(env));
  }
}

class _Do(final void Function(Env env) run) extends Stmt {
  @override
  _Signal? exec(Env env) {
    run(env);
    return null;
  }
}

class _Yield(final Ev value, final bool all, final Put? put) extends Stmt {
  @override
  _Signal? exec(Env env) => throw const Halt('yield steht außerhalb.');
  @override
  Iterable<Object?> gen(Env env, void Function(_Signal?) end) sync* {
    if (all) {
      yield* env.py.iterate(value(env));
    } else {
      yield value(env);
    }
    put?.call(env, null);
    end(null);
  }
}

class _Jump(final _Signal Function(Env env) signal) extends Stmt {
  @override
  _Signal? exec(Env env) => signal(env);
}

class _Block(final List<Stmt> body) extends Stmt {
  @override
  _Signal? exec(Env env) {
    for (final stmt in body) {
      try {
        final signal = stmt.exec(env);
        if (signal != null) return signal;
      } on PyError catch (error) {
        error.line ??= stmt.line;
        rethrow;
      } on Halt catch (halt) {
        if (halt.line != null) rethrow;
        throw Halt(halt.message, stmt.line);
      }
    }
    return null;
  }

  @override
  Iterable<Object?> gen(Env env, void Function(_Signal?) end) sync* {
    for (final stmt in body) {
      _Signal? signal;
      yield* stmt.gen(env, (e) => signal = e);
      if (signal != null) {
        end(signal);
        return;
      }
    }
    end(null);
  }
}

class _If(final Ev test, final Stmt then, final Stmt? other) extends Stmt {
  @override
  _Signal? exec(Env env) =>
      env.py.truth(test(env)) ? then.exec(env) : other?.exec(env);
  @override
  Iterable<Object?> gen(Env env, void Function(_Signal?) end) sync* {
    final chosen = env.py.truth(test(env)) ? then : other;
    if (chosen == null) {
      end(null);
    } else {
      yield* chosen.gen(env, end);
    }
  }
}

class _While(final Ev test, final Stmt body, final Stmt? other) extends Stmt {
  @override
  _Signal? exec(Env env) {
    while (env.py.truth(test(env))) {
      final signal = body.exec(env);
      if (identical(signal, _Signal.stop)) return null;
      if (signal is _Return) return signal;
    }
    return other?.exec(env);
  }

  @override
  Iterable<Object?> gen(Env env, void Function(_Signal?) end) sync* {
    while (env.py.truth(test(env))) {
      _Signal? signal;
      yield* body.gen(env, (e) => signal = e);
      if (identical(signal, _Signal.stop)) {
        end(null);
        return;
      }
      if (signal is _Return) {
        end(signal);
        return;
      }
    }
    if (other == null) {
      end(null);
    } else {
      yield* other!.gen(env, end);
    }
  }
}

class _For(final Put put, final Ev over, final Stmt body, final Stmt? other)
    extends Stmt {
  @override
  _Signal? exec(Env env) {
    for (final value in env.py.iterate(over(env))) {
      put(env, value);
      final signal = body.exec(env);
      if (identical(signal, _Signal.stop)) return null;
      if (signal is _Return) return signal;
    }
    return other?.exec(env);
  }

  @override
  Iterable<Object?> gen(Env env, void Function(_Signal?) end) sync* {
    for (final value in env.py.iterate(over(env))) {
      put(env, value);
      _Signal? signal;
      yield* body.gen(env, (e) => signal = e);
      if (identical(signal, _Signal.stop)) {
        end(null);
        return;
      }
      if (signal is _Return) {
        end(signal);
        return;
      }
    }
    if (other == null) {
      end(null);
    } else {
      yield* other!.gen(env, end);
    }
  }
}

class _Handler(final Ev? type, final String? name, final Stmt body);

/// Goes on with a part that yields. An error in it comes back instead of
/// being thrown, as it could not be caught around a `yield*`.
Iterable<Object?> _guarded(
  Iterable<Object?> part,
  void Function(PyError) fail,
) sync* {
  final iterator = part.iterator;
  while (true) {
    final bool more;
    try {
      more = iterator.moveNext();
    } on PyError catch (error) {
      fail(error);
      return;
    }
    if (!more) return;
    yield iterator.current;
  }
}

class _Try(
  final Stmt body,
  final List<_Handler> handlers,
  final Stmt? other,
  final Stmt? last,
) extends Stmt {
  _Handler? _handler(Env env, PyError error) {
    for (final e in handlers) {
      if (env.py.catches(e.type?.call(env), error, e.type)) return e;
    }
    return null;
  }

  @override
  _Signal? exec(Env env) {
    _Signal? run() {
      final _Signal? signal;
      try {
        signal = body.exec(env);
      } on PyError catch (error) {
        final handler = _handler(env, error);
        if (handler == null) rethrow;
        if (handler.name case final name?) env.write(name, error.value);
        final before = env.py.handling;
        env.py.handling = error;
        try {
          return handler.body.exec(env);
        } finally {
          env.py.handling = before;
        }
      }
      return signal ?? other?.exec(env);
    }

    if (last == null) return run();
    final _Signal? signal;
    try {
      signal = run();
    } on PyError {
      // Whatever ends the last part counts, as in Python.
      if (last!.exec(env) case final after?) return after;
      rethrow;
    }
    return last!.exec(env) ?? signal;
  }

  @override
  Iterable<Object?> gen(Env env, void Function(_Signal?) end) sync* {
    _Signal? signal;
    PyError? thrown;
    yield* _guarded(
      body.gen(env, (e) => signal = e),
      (error) => thrown = error,
    );
    if (thrown case final error?) {
      _Handler? handler;
      try {
        handler = _handler(env, error);
      } on PyError catch (other) {
        thrown = other;
      }
      if (handler != null) {
        thrown = null;
        if (handler.name case final name?) env.write(name, error.value);
        final before = env.py.handling;
        env.py.handling = error;
        yield* _guarded(
          handler.body.gen(env, (e) => signal = e),
          (error) => thrown = error,
        );
        env.py.handling = before;
      }
    } else if (signal == null && other != null) {
      yield* _guarded(
        other!.gen(env, (e) => signal = e),
        (error) => thrown = error,
      );
    }
    if (last != null) {
      _Signal? after;
      yield* last!.gen(env, (e) => after = e);
      if (after != null) {
        signal = after;
        thrown = null;
      }
    }
    if (thrown case final error?) throw error;
    end(signal);
  }
}

class _With(final List<(Ev, Put?)> items, final Stmt body) extends Stmt {
  Object? _enter(Env env, int index) {
    final (make, put) = items[index];
    final manager = make(env), value = env.py.invoke(manager, '__enter__');
    put?.call(env, value);
    return manager;
  }

  /// Whether it wants to hear nothing more of [error].
  static bool _leave(Env env, Object? manager, [PyError? error]) =>
      env.py.truth(
        env.py.invoke(manager, '__exit__', [
          error?.value.type,
          error?.value,
          null,
        ]),
      );

  @override
  _Signal? exec(Env env) => _open(env, 0);
  _Signal? _open(Env env, int index) {
    if (index == items.length) return body.exec(env);
    final manager = _enter(env, index);
    final _Signal? signal;
    try {
      signal = _open(env, index + 1);
    } on PyError catch (error) {
      if (_leave(env, manager, error)) return null;
      rethrow;
    }
    _leave(env, manager);
    return signal;
  }

  @override
  Iterable<Object?> gen(Env env, void Function(_Signal?) end) =>
      _openGen(env, 0, end);
  Iterable<Object?> _openGen(
    Env env,
    int index,
    void Function(_Signal?) end,
  ) sync* {
    if (index == items.length) {
      yield* body.gen(env, end);
      return;
    }
    final manager = _enter(env, index);
    _Signal? signal;
    PyError? thrown;
    yield* _guarded(
      _openGen(env, index + 1, (e) => signal = e),
      (error) => thrown = error,
    );
    if (thrown case final error?) {
      if (!_leave(env, manager, error)) throw error;
      signal = null;
    } else {
      _leave(env, manager);
    }
    end(signal);
  }
}

class _Parser {
  final String source;
  final int firstLine;
  final tokens = <_Token>[];
  int _at = 0;

  /// Whether the function being read yields, and which names it writes.
  bool _yields = false;
  Set<String> _written = {};
  Set<String> _globals = {}, _outer = {};

  _Parser(this.source, [this.firstLine = 1]) {
    _tokenize();
  }

  Never _wrong(String message, [int? line]) =>
      throw Halt('SyntaxError: $message', line ?? _now.line);

  // ---------------------------------------------------------------- Tokens

  static final _number = RegExp(
    r'0[xX][0-9a-fA-F_]+|0[bB][01_]+|0[oO][0-7_]+|'
    r'(?:\d[\d_]*\.?(?:\d[\d_]*)?|\.\d[\d_]*)(?:[eE][+-]?\d+)?',
  );
  static final _nameStart = RegExp(r'[\p{L}_][\p{L}\p{N}_]*', unicode: true);
  static final _string = RegExp('([a-zA-Z]{0,2})(\'\'\'|"""|\'|")');
  static const _ops = [
    '**=', '//=', '>>=', '<<=', '...', '**', '//', '>>', '<<', '<=', '>=', //
    '==', '!=', '->', '+=', '-=', '*=', '/=', '%=', '&=', '|=', '^=', ':=',
    '+', '-', '*', '/', '%', '@', '&', '|', '^', '~', '<', '>', '(', ')',
    '[', ']', '{', '}', ',', ':', '.', ';', '=',
  ];

  void _tokenize() {
    var at = 0, line = firstLine, deep = 0;
    final indents = [0];
    var fresh = true;
    void add(_T type, String text, [Object? value]) =>
        tokens.add(_Token(type, text, line, value));
    while (true) {
      if (fresh && deep == 0) {
        var width = 0, start = at;
        while (at < source.length && ' \t\f'.contains(source[at])) {
          width += source[at] == '\t' ? 8 - width % 8 : 1;
          at++;
        }
        if (at >= source.length) break;
        if (source[at] == '\n') {
          at++;
          line++;
          continue;
        }
        if (source[at] == '#') {
          while (at < source.length && source[at] != '\n') {
            at++;
          }
          continue;
        }
        fresh = false;
        if (width > indents.last) {
          indents.add(width);
          add(_T.indent, source.substring(start, at));
        }
        while (width < indents.last) {
          indents.removeLast();
          add(_T.dedent, '');
          if (width > indents.last) {
            throw Halt('IndentationError: Die Einrückung passt nicht.', line);
          }
        }
      }
      if (at >= source.length) break;
      final char = source[at];
      if (char == '\n') {
        if (deep == 0) {
          add(_T.newline, '\n');
          fresh = true;
        }
        at++;
        line++;
        continue;
      }
      if (' \t\f'.contains(char)) {
        at++;
        continue;
      }
      if (char == '#') {
        while (at < source.length && source[at] != '\n') {
          at++;
        }
        continue;
      }
      if (char == r'\' && source.startsWith('\n', at + 1)) {
        at += 2;
        line++;
        continue;
      }
      final string = _string.matchAsPrefix(source, at);
      if (string != null) {
        final prefix = string[1]!.toLowerCase(), quote = string[2]!;
        final raw = prefix.contains('r'), format = prefix.contains('f');
        if (prefix.contains('b')) {
          throw Halt('Bytes (b"…") gibt es hier nicht.', line);
        }
        final from = string.end;
        var end = from;
        while (!source.startsWith(quote, end)) {
          if (end >= source.length ||
              quote.length == 1 && source[end] == '\n') {
            throw Halt(
              'SyntaxError: Der Text hat kein Ende, ein $quote fehlt.',
              line,
            );
          }
          end += source[end] == r'\' ? 2 : 1;
        }
        final body = source.substring(from, end);
        add(
          _T.text,
          body,
          format
              ? _format(body, line, raw)
              : _Text([raw ? body : _unescape(body)]),
        );
        line += '\n'.allMatches(body).length;
        at = end + quote.length;
        continue;
      }
      final number = _number.matchAsPrefix(source, at);
      if (number != null && number[0] != '.') {
        final text = number[0]!.replaceAll('_', '').toLowerCase();
        add(_T.number, text, _readNumber(text));
        at = number.end;
        if (_nameStart.matchAsPrefix(source, at) != null) {
          throw Halt('SyntaxError: Das ist keine gültige Zahl.', line);
        }
        continue;
      }
      final name = _nameStart.matchAsPrefix(source, at);
      if (name != null) {
        add(_T.name, name[0]!);
        at = name.end;
        continue;
      }
      final op = _ops.where((e) => source.startsWith(e, at)).firstOrNull;
      if (op == null) {
        throw Halt(
          'SyntaxError: Das Zeichen „$char“ gehört hier nicht hin.',
          line,
        );
      }
      if ('([{'.contains(op)) deep++;
      if (')]}'.contains(op)) deep = deep > 0 ? deep - 1 : 0;
      add(_T.op, op);
      at += op.length;
    }
    if (tokens.isNotEmpty && tokens.last.type != _T.newline) {
      add(_T.newline, '\n');
    }
    while (indents.length > 1) {
      indents.removeLast();
      add(_T.dedent, '');
    }
    add(_T.end, 'das Ende');
  }

  static Object _readNumber(String text) {
    final base = switch (text.length > 1 ? text.substring(0, 2) : '') {
      '0x' => 16,
      '0b' => 2,
      '0o' => 8,
      _ => 10,
    };
    if (base != 10) return _norm(BigInt.parse(text.substring(2), radix: base));
    if (RegExp(r'^\d+$').hasMatch(text)) return _norm(BigInt.parse(text));
    return double.parse(text.endsWith('.') ? '${text}0' : text);
  }

  static String _unescape(String text) {
    if (!text.contains(r'\')) return text;
    return text.replaceAllMapped(
      RegExp(
        r'\\(?:x([0-9a-fA-F]{2})|u([0-9a-fA-F]{4})|U([0-9a-fA-F]{8})|'
        r'([0-7]{1,3})|([\s\S]))',
      ),
      (match) {
        final code = match[1] ?? match[2] ?? match[3];
        if (code != null) {
          return String.fromCharCode(int.parse(code, radix: 16));
        }
        if (match[4] != null) {
          return String.fromCharCode(int.parse(match[4]!, radix: 8));
        }
        return switch (match[5]!) {
          'n' => '\n',
          't' => '\t',
          'r' => '\r',
          'b' => '\b',
          'f' => '\f',
          'v' => '\v',
          'a' => '\x07',
          '\n' => '',
          '\\' || "'" || '"' => match[5]!,
          final other => '\\$other',
        };
      },
    );
  }

  /// Splits an f-string. Also used for what stands after the colon in one.
  static _Text _format(String text, int line, bool raw, [bool spec = false]) {
    final parts = <Object>[];
    final plain = StringBuffer();
    void flush() {
      if (plain.isEmpty) return;
      parts.add(raw ? '$plain' : _unescape('$plain'));
      plain.clear();
    }

    var at = 0;
    while (at < text.length) {
      final char = text[at];
      if (!spec &&
          (char == '{' || char == '}') &&
          text.startsWith(char, at + 1)) {
        plain.write(char);
        at += 2;
        continue;
      }
      if (char == '}') {
        throw Halt('SyntaxError: Im f-Text steht ein } zu viel.', line);
      }
      if (char != '{') {
        plain.write(char);
        at++;
        continue;
      }
      flush();
      final start = ++at;
      var deep = 0;
      String? quote;
      int? colon, bang, equals;
      for (; at < text.length; at++) {
        final c = text[at];
        if (quote != null) {
          if (c == quote) quote = null;
        } else if (c == '"' || c == "'") {
          quote = c;
        } else if ('([{'.contains(c)) {
          deep++;
        } else if (deep > 0 && ')]}'.contains(c)) {
          deep--;
        } else if (deep == 0 && c == '}') {
          break;
        } else if (deep == 0 && colon == null && c == ':') {
          colon = at;
        } else if (deep == 0 &&
            colon == null &&
            c == '!' &&
            !text.startsWith('=', at + 1)) {
          bang = at;
        } else if (deep == 0 &&
            colon == null &&
            c == '=' &&
            !'=!<>'.contains(text[at - 1]) &&
            RegExp(r'=\s*[!:}]').matchAsPrefix(text, at) != null) {
          equals = at;
        }
      }
      if (at >= text.length) {
        throw Halt('SyntaxError: Im f-Text fehlt ein }.', line);
      }
      final end = equals ?? bang ?? colon ?? at;
      final inner = text.substring(start, end);
      if (inner.trim().isEmpty) {
        throw Halt('SyntaxError: Im f-Text sind die Klammern leer.', line);
      }
      if (equals != null) {
        parts.add(text.substring(start, equals + 1));
      }
      final parser = _Parser('(${inner.trim()}\n)', line);
      final value = parser._tuple();
      parser._end();
      final show = bang == null ? '' : text.substring(bang + 1, colon ?? at);
      parts.add(
        _Hole(
          value,
          show.isEmpty && equals != null && colon == null ? 'r' : show.trim(),
          colon == null
              ? null
              : _format(text.substring(colon + 1, at), line, raw, true),
        ),
      );
      at++;
    }
    flush();
    return _Text(parts);
  }

  // ------------------------------------------------------------ Statements

  _Token get _now => tokens[_at];
  bool _is(String text) =>
      _now.text == text && (_now.type == _T.op || _now.type == _T.name);
  bool _take(String text) {
    if (!_is(text)) return false;
    _at++;
    return true;
  }

  void _want(String text) {
    if (!_take(text)) {
      _wrong(
        _now.type == _T.newline || _now.type == _T.end
            ? 'Hier fehlt „$text“.'
            : 'Hier wird „$text“ erwartet, da steht aber „${_now.text.trim()}“.',
      );
    }
  }

  String _name() {
    if (_now.type != _T.name || _keywords.contains(_now.text)) {
      _wrong('Hier wird ein Name erwartet.');
    }
    return tokens[_at++].text;
  }

  void _end() {
    while (_now.type == _T.newline) {
      _at++;
    }
    if (_now.type != _T.end) _wrong('„${_now.text.trim()}“ ist hier zu viel.');
  }

  Stmt program() {
    final body = <Stmt>[];
    while (_now.type != _T.end) {
      if (_now.type == _T.newline) {
        _at++;
        continue;
      }
      if (_now.type == _T.indent) {
        throw Halt(
          'IndentationError: Diese Zeile ist zu weit eingerückt.',
          _now.line,
        );
      }
      body.addAll(_statement());
    }
    if (_yields) {
      throw const Halt('SyntaxError: yield steht außerhalb einer Funktion.');
    }
    return _Block(body);
  }

  Stmt _suite() {
    _want(':');
    if (_now.type != _T.newline) return _Block(_simpleLine());
    _at++;
    if (_now.type != _T.indent) {
      throw Halt(
        'IndentationError: Hier wird ein eingerückter Block erwartet.',
        _now.line,
      );
    }
    _at++;
    final body = <Stmt>[];
    while (_now.type != _T.dedent && _now.type != _T.end) {
      if (_now.type == _T.newline) {
        _at++;
        continue;
      }
      if (_now.type == _T.indent) {
        throw Halt(
          'IndentationError: Diese Zeile ist zu weit eingerückt.',
          _now.line,
        );
      }
      body.addAll(_statement());
    }
    if (_now.type == _T.dedent) _at++;
    return _Block(body);
  }

  List<Stmt> _simpleLine() {
    final result = <Stmt>[];
    do {
      if (_now.type == _T.newline) break;
      final line = _now.line;
      result.add(_simple()..line = line);
    } while (_take(';'));
    if (_now.type != _T.newline && _now.type != _T.end) {
      _wrong('„${_now.text}“ passt hier nicht hin.');
    }
    if (_now.type == _T.newline) _at++;
    return result;
  }

  List<Stmt> _statement() {
    final line = _now.line;
    if (_now.type == _T.op && _is('@')) return [_decorated()..line = line];
    final compound = _now.type != _T.name
        ? null
        : switch (_now.text) {
            'if' => _if(),
            'while' => _while(),
            'for' => _for(),
            'def' => _def(const []),
            'class' => _class(const []),
            'try' => _try(),
            'with' => _with(),
            'async' ||
            'await' => throw Halt('async und await gibt es hier nicht.', line),
            'match'
                when tokens[_at + 1].type != _T.op ||
                    '([{'.contains(tokens[_at + 1].text) &&
                        _lineEndsWithColon() =>
              throw Halt(
                'match gibt es hier nicht. Nimm stattdessen if und elif.',
                line,
              ),
            _ => null,
          };
    return compound == null ? _simpleLine() : [compound..line = line];
  }

  bool _lineEndsWithColon() {
    var at = _at;
    while (tokens[at].type != _T.newline && tokens[at].type != _T.end) {
      at++;
    }
    return tokens[at - 1].text == ':';
  }

  Stmt _if() {
    _at++;
    final test = _namedExpr();
    final then = _suite();
    if (_is('elif')) {
      final line = _now.line;
      return _If(test, then, _if()..line = line);
    }
    return _If(test, then, _take('else') ? _suite() : null);
  }

  Stmt _while() {
    _at++;
    final test = _namedExpr();
    return _While(test, _suite(), _take('else') ? _suite() : null);
  }

  Stmt _for() {
    _at++;
    final put = _targets();
    _want('in');
    final over = _tuple();
    return _For(put, over, _suite(), _take('else') ? _suite() : null);
  }

  Stmt _try() {
    _at++;
    final body = _suite();
    final handlers = <_Handler>[];
    while (_take('except')) {
      Ev? type;
      String? name;
      if (!_is(':')) {
        type = _tuple();
        if (_take('as')) {
          name = _name();
          _written.add(name);
        }
      }
      handlers.add(_Handler(type, name, _suite()));
    }
    final other = _take('else') ? _suite() : null;
    final last = _take('finally') ? _suite() : null;
    if (handlers.isEmpty && last == null) {
      _wrong('Nach try fehlt except oder finally.');
    }
    return _Try(body, handlers, other, last);
  }

  Stmt _with() {
    _at++;
    final items = <(Ev, Put?)>[];
    do {
      items.add((_expr(), _take('as') ? _target() : null));
    } while (_take(','));
    return _With(items, _suite());
  }

  Stmt _decorated() {
    final decorators = <Ev>[];
    while (_take('@')) {
      decorators.add(_expr());
      if (_now.type == _T.newline) _at++;
    }
    if (_is('def')) return _def(decorators);
    if (_is('class')) return _class(decorators);
    _wrong('Nach @ kommt eine Funktion oder eine Klasse.');
  }

  static Object? _decorate(Env env, List<Ev> decorators, Object? value) {
    final all = [for (final e in decorators) e(env)];
    for (final e in all.reversed) {
      value = env.py.call(e, [value]);
    }
    return value;
  }

  List<_Param> _params(String end) {
    final params = <_Param>[];
    while (!_is(end)) {
      if (_take('/')) {
        if (!_take(',')) break;
        continue;
      }
      final stars = _take('**') ? 2 : (_take('*') ? 1 : 0);
      if (stars == 1 && _is(',')) {
        params.add(_Param('', null, 1));
      } else {
        final name = _name();
        _written.add(name);
        if (end == ')' && _take(':')) _expr();
        params.add(_Param(name, _take('=') ? _expr() : null, stars));
      }
      if (!_take(',')) break;
    }
    _want(end);
    return params;
  }

  /// Reads a function of its own, with the names that belong to it.
  T _inside<T>(T Function() read) {
    final (yields, written, globals, outer) = (
      _yields,
      _written,
      _globals,
      _outer,
    );
    _yields = false;
    _written = {};
    _globals = {};
    _outer = {};
    try {
      return read();
    } finally {
      _yields = yields;
      _written = written;
      _globals = globals;
      _outer = outer;
    }
  }

  Stmt _def(List<Ev> decorators) {
    _at++;
    final name = _name();
    _written.add(name);
    _want('(');
    final make = _inside(() {
      final params = _params(')');
      if (_take('->')) _expr();
      final body = _suite();
      final yields = _yields, globals = _globals, outer = _outer;
      final locals = _written.difference(globals).difference(outer);
      Object? run(Env env) {
        env
          ..globals = globals
          ..outer = outer;
        if (yields) {
          return PyIter(body.gen(env, (_) {}).iterator);
        }
        final signal = body.exec(env);
        return signal is _Return ? signal.value : null;
      }

      return (Env env) => PyFunc(
        name,
        params,
        [for (final param in params) param.initial?.call(env)],
        run,
        env,
        locals,
      );
    });
    return _Do((env) => env.write(name, _decorate(env, decorators, make(env))));
  }

  Stmt _class(List<Ev> decorators) {
    _at++;
    final name = _name();
    _written.add(name);
    final bases = <Ev>[];
    if (_take('(')) {
      while (!_is(')')) {
        if (_now.type == _T.name && tokens[_at + 1].text == '=') {
          _at += 2;
          _expr();
        } else {
          bases.add(_expr());
        }
        if (!_take(',')) break;
      }
      _want(')');
    }
    final fields = <String>[];
    final body = _inside(() {
      final before = _fields;
      _fields = fields;
      try {
        return _suite();
      } finally {
        _fields = before;
      }
    });
    return _Do((env) {
      final parents = [
        for (final base in bases)
          switch (base(env)) {
            final PyClass type => type,
            _ => env.py.fail(
              'TypeError',
              'Davon kann eine Klasse nicht erben.',
            ),
          },
      ];
      final inner = _ClassEnv(env.py, env);
      body.exec(inner);
      final type = PyClass(
        name,
        parents.isEmpty ? [env.py.object] : parents,
        inner.vars,
      );
      type.values['__fields__'] = PyTuple([...fields]);
      for (final value in type.values.values) {
        final function = switch (value) {
          PyStatic(:final function) => function,
          PyProperty(:final getter, :final setter) => () {
            if (setter is PyFunc) setter.owner = type;
            return getter;
          }(),
          _ => value,
        };
        if (function is PyFunc) function.owner ??= type;
      }
      env.write(name, _decorate(env, decorators, type));
    });
  }

  /// The annotated names of the class being read, for `dataclass`.
  List<String>? _fields;

  Stmt _simple() {
    final word = _now.type == _T.name ? _now.text : '';
    bool ends() => _now.type == _T.newline || _now.type == _T.end || _is(';');
    switch (word) {
      case 'pass':
        _at++;
        return _Do((_) {});
      case 'break':
        _at++;
        return _Jump((_) => _Signal.stop);
      case 'continue':
        _at++;
        return _Jump((_) => _Signal.next);
      case 'return':
        _at++;
        final value = ends() ? null : _tuple();
        return _Jump((env) => _Return(value?.call(env)));
      case 'yield':
        return _yield(null);
      case 'raise':
        _at++;
        if (ends()) {
          return _Do(
            (env) =>
                throw env.py.handling ??
                    env.py.error(
                      'RuntimeError',
                      'No active exception to reraise',
                    ),
          );
        }
        final value = _expr();
        if (_take('from')) _expr();
        return _Do((env) => throw env.py.toError(value(env)));
      case 'global' || 'nonlocal':
        _at++;
        do {
          (word == 'global' ? _globals : _outer).add(_name());
        } while (_take(','));
        final names = _globals;
        return _Do((env) {
          // At the top it changes nothing.
          if (env.parent != null) env.globals = names;
        });
      case 'del':
        _at++;
        final gone = <void Function(Env)>[];
        do {
          gone.add(_delete());
        } while (_take(','));
        return _Do((env) {
          for (final e in gone) {
            e(env);
          }
        });
      case 'assert':
        _at++;
        final test = _expr(), message = _take(',') ? _expr() : null;
        return _Do((env) {
          if (env.py.truth(test(env))) return;
          throw env.py.error(
            'AssertionError',
            message == null ? '' : env.py.str(message(env)),
          );
        });
      case 'import':
        _at++;
        final names = <(String, String)>[];
        do {
          var module = _name();
          while (_take('.')) {
            module += '.${_name()}';
          }
          names.add((module, _take('as') ? _name() : module.split('.').first));
        } while (_take(','));
        _written.addAll(names.map((e) => e.$2));
        return _Do((env) {
          for (final (module, name) in names) {
            env.write(name, env.py.module(module));
          }
        });
      case 'from':
        _at++;
        var module = _name();
        while (_take('.')) {
          module += '.${_name()}';
        }
        _want('import');
        if (_take('*')) {
          return _Do((env) => env.py.module(module).values.forEach(env.write));
        }
        final brackets = _take('(');
        final names = <(String, String)>[];
        do {
          if (brackets && _is(')')) break;
          final name = _name();
          names.add((name, _take('as') ? _name() : name));
        } while (_take(','));
        if (brackets) _want(')');
        _written.addAll(names.map((e) => e.$2));
        return _Do((env) {
          final values = env.py.module(module).values;
          for (final (name, target) in names) {
            if (!values.containsKey(name)) {
              env.py.fail(
                'ImportError',
                "cannot import name '$name' from '$module'",
              );
            }
            env.write(target, values[name]);
          }
        });
    }
    return _assignment();
  }

  Stmt _yield(Put? put) {
    _at++;
    _yields = true;
    final all = _take('from');
    final value =
        _now.type == _T.newline || _now.type == _T.end || _is(';') || _is(')')
        ? (Env _) => null
        : _tuple();
    return _Yield(value, all, put);
  }

  static const _augmented = {
    '+=',
    '-=',
    '*=',
    '/=',
    '//=',
    '%=',
    '**=',
    '&=',
    '|=',
    '^=',
    '>>=',
    '<<=', //
  };

  Stmt _assignment() {
    final start = _at;
    final value = _tuple(true);
    if (_now.type == _T.op && _take(':')) {
      final name = tokens[start].text;
      final alone = _at == start + 2;
      _expr();
      if (alone && _fields != null) _fields!.add(name);
      if (!_take('=')) return _Do((_) {});
      final given = _tuple();
      final put = _again(start, _target);
      return _Do((env) => put(env, given(env)));
    }
    if (_now.type == _T.op && _augmented.contains(_now.text)) {
      final op = tokens[_at++].text;
      final other = _tuple();
      final put = _again(start, _target);
      final plain = op.substring(0, op.length - 1);
      return _Do((env) {
        final before = value(env);
        final right = other(env);
        // A list keeps being the same list.
        if (plain == '+' && before is List<Object?>) {
          final more = [...env.py.iterate(right)];
          env.py.limits.grow(more.length);
          before.addAll(more);
          put(env, before);
        } else {
          put(env, env.py.binary(plain, before, right));
        }
      });
    }
    if (!_is('=')) return _Do(value);
    final puts = <Put>[];
    var from = start;
    late Ev last;
    while (_take('=')) {
      puts.add(_again(from, _targets));
      from = _at;
      if (_is('yield')) return _yield((env, value) => puts.single(env, value));
      last = _tuple(true);
    }
    return _Do((env) {
      final value = last(env);
      for (final put in puts) {
        put(env, value);
      }
    });
  }

  /// Reads the same place once more in another way.
  T _again<T>(int from, T Function() read) {
    final now = _at;
    _at = from;
    final result = read();
    _at = now;
    return result;
  }

  void Function(Env) _delete() {
    final from = _at;
    final (:read, :put, :base, :key, :attribute) = _place();
    if (base == null) {
      final name = tokens[from].text;
      _written.add(name);
      return (env) => env.delete(name);
    }
    return key != null
        ? (env) => env.py.removeItem(base(env), key(env))
        : (env) {
            final object = base(env);
            if (object is! PyObj || !object.values.containsKey(attribute)) {
              env.py.fail('AttributeError', attribute!);
            }
            object.values.remove(attribute);
          };
  }

  Put _targets() {
    final all = <(Put, bool)>[];
    var list = false;
    do {
      if (all.isNotEmpty && (_is('=') || _is('in') || _is(')') || _is(']'))) {
        break;
      }
      final star = _take('*');
      all.add((_target(), star));
      if (star) list = true;
      if (_is(',')) list = true;
    } while (_take(','));
    return list ? _unpack(all) : all.single.$1;
  }

  static Put _unpack(List<(Put, bool)> all) {
    final star = all.indexWhere((e) => e.$2);
    return (env, value) {
      final items = [...env.py.iterate(value)];
      final wanted = all.length;
      if (star < 0 ? items.length != wanted : items.length < wanted - 1) {
        env.py.fail(
          'ValueError',
          items.length > wanted
              ? 'too many values to unpack (expected $wanted)'
              : 'not enough values to unpack (expected '
                    '${star < 0 ? wanted : 'at least ${wanted - 1}'}, '
                    'got ${items.length})',
        );
      }
      for (var i = 0; i < wanted; i++) {
        final after = items.length - (wanted - i);
        all[i].$1(env, switch (i) {
          _ when star < 0 || i < star => items[i],
          _ when i == star => items.sublist(i, after + 1),
          _ => items[after],
        });
      }
    };
  }

  Put _target() {
    if (_is('(') || _is('[')) {
      final end = _is('(') ? ')' : ']';
      _at++;
      final put = _targets();
      _want(end);
      return put;
    }
    final place = _place();
    return place.put;
  }

  ({Ev read, Put put, Ev? base, Ev? key, String? attribute}) _place() {
    final from = _at;
    if (_now.type == _T.name && !_keywords.contains(_now.text)) {
      final name = _now.text;
      final next = tokens[_at + 1];
      if (next.type != _T.op || !const {'.', '[', '('}.contains(next.text)) {
        _at++;
        _written.add(name);
        return (
          read: (env) => env.read(name),
          put: (env, value) => env.write(name, value),
          base: null,
          key: null,
          attribute: null,
        );
      }
    }
    Ev? base, key;
    String? attribute;
    final read = _primary((b, k, a) => (base, key, attribute) = (b, k, a));
    final object = base, index = key, name = attribute;
    if (object == null) {
      _at = from;
      _wrong('Dem lässt sich nichts zuweisen.');
    }
    return (
      read: read,
      put: index != null
          ? (env, value) => env.py.setItem(object(env), index(env), value)
          : (env, value) => env.py.setAttribute(object(env), name!, value),
      base: object,
      key: index,
      attribute: name,
    );
  }

  // ----------------------------------------------------------- Expressions

  Ev _tuple([bool target = false]) {
    final items = <(Ev, bool)>[];
    var list = false;
    do {
      if (items.isNotEmpty &&
          (_now.type == _T.newline ||
              _now.type == _T.end ||
              const {')', ']', '}', '=', ':', ';'}.contains(_now.text))) {
        break;
      }
      final star = _take('*');
      items.add((star ? _binary(5) : _namedExpr(), star));
      list = list || star || _is(',');
    } while (_take(','));
    if (!list) return items.single.$1;
    return (env) => PyTuple(_collect(env, items));
  }

  static List<Object?> _collect(Env env, List<(Ev, bool)> items) => [
    for (final (item, star) in items)
      if (star) ...env.py.iterate(item(env)) else item(env),
  ];

  Ev _namedExpr() {
    if (_now.type == _T.name && tokens[_at + 1].text == ':=') {
      final name = _name();
      _written.add(name);
      _at++;
      final value = _expr();
      return (env) {
        final result = value(env);
        env.write(name, result);
        return result;
      };
    }
    return _expr();
  }

  Ev _expr() {
    if (_is('lambda')) return _lambda();
    if (_is('yield')) {
      throw Halt(
        'yield geht hier nur als eigene Zeile oder nach einem „=“.',
        _now.line,
      );
    }
    final value = _or();
    if (!_take('if')) return value;
    final test = _or();
    _want('else');
    final other = _expr();
    return (env) => env.py.truth(test(env)) ? value(env) : other(env);
  }

  Ev _lambda() {
    _at++;
    return _inside(() {
      final params = _params(':');
      final body = _expr();
      final locals = {..._written};
      return (env) => PyFunc(
        '<lambda>',
        params,
        [for (final param in params) param.initial?.call(env)],
        body,
        env,
        locals,
      );
    });
  }

  Ev _or() {
    var left = _and();
    while (_take('or')) {
      final a = left, b = _and();
      left = (env) {
        final value = a(env);
        return env.py.truth(value) ? value : b(env);
      };
    }
    return left;
  }

  Ev _and() {
    var left = _not();
    while (_take('and')) {
      final a = left, b = _not();
      left = (env) {
        final value = a(env);
        return env.py.truth(value) ? b(env) : value;
      };
    }
    return left;
  }

  Ev _not() {
    if (_take('not')) {
      final value = _not();
      return (env) => !env.py.truth(value(env));
    }
    final first = _binary(0);
    final rest = <(String, Ev)>[];
    while (true) {
      String? op;
      if (_now.type == _T.op &&
          const {'<', '>', '<=', '>=', '==', '!='}.contains(_now.text)) {
        op = tokens[_at++].text;
      } else if (_is('in')) {
        _at++;
        op = 'in';
      } else if (_is('not') && tokens[_at + 1].text == 'in') {
        _at += 2;
        op = 'not in';
      } else if (_take('is')) {
        op = _take('not') ? 'is not' : 'is';
      }
      if (op == null) break;
      rest.add((op, _binary(0)));
    }
    if (rest.isEmpty) return first;
    if (rest case [(final op, final other)]) {
      return (env) => env.py.compare(op, first(env), other(env));
    }
    return (env) {
      var left = first(env);
      Object? result = true;
      for (final (op, other) in rest) {
        final right = other(env);
        result = env.py.compare(op, left, right);
        if (!env.py.truth(result)) return result;
        left = right;
      }
      return result;
    };
  }

  static const _levels = [
    {'|'},
    {'^'},
    {'&'},
    {'<<', '>>'},
    {'+', '-'},
    {'*', '/', '//', '%', '@'},
  ];

  Ev _binary(int level) {
    if (level >= _levels.length) return _unary();
    var left = _binary(level + 1);
    while (_now.type == _T.op && _levels[level].contains(_now.text)) {
      final op = tokens[_at++].text;
      final a = left, b = _binary(level + 1);
      left = (env) => env.py.binary(op, a(env), b(env));
    }
    return left;
  }

  Ev _unary() {
    if (_now.type == _T.op && const {'-', '+', '~'}.contains(_now.text)) {
      final op = tokens[_at++].text, value = _unary();
      return (env) => env.py.unary(op, value(env));
    }
    final base = _primary();
    if (!_take('**')) return base;
    final power = _unary();
    return (env) => env.py.binary('**', base(env), power(env));
  }

  Ev _primary([void Function(Ev? base, Ev? key, String? attribute)? tell]) {
    var value = _atom();
    while (_now.type == _T.op) {
      final object = value;
      if (_take('.')) {
        final name = _name();
        value = (env) => env.py.attribute(object(env), name);
        tell?.call(object, null, name);
      } else if (_take('[')) {
        final key = _index();
        _want(']');
        value = (env) => env.py.item(object(env), key(env));
        tell?.call(object, key, null);
      } else if (_take('(')) {
        value = _call(object);
        tell?.call(null, null, null);
      } else {
        break;
      }
    }
    return value;
  }

  Ev _index() {
    final parts = <Ev>[];
    var list = false;
    do {
      if (_is(']')) break;
      Ev? start, stop, step;
      if (!_is(':')) start = _namedExpr();
      if (_take(':')) {
        if (!_is(':') && !_is(']') && !_is(',')) stop = _expr();
        if (_take(':') && !_is(']') && !_is(',')) step = _expr();
        final (a, b, c) = (start, stop, step);
        parts.add((env) => _Slice(a?.call(env), b?.call(env), c?.call(env)));
      } else {
        parts.add(start!);
      }
      list = list || _is(',');
    } while (_take(','));
    if (parts.isEmpty) _wrong('In den eckigen Klammern fehlt etwas.');
    return list
        ? (env) => PyTuple([for (final part in parts) part(env)])
        : parts.single;
  }

  Ev _call(Ev function) {
    final args = <(Ev, bool)>[];
    final named = <(String?, Ev)>[];
    while (!_is(')')) {
      if (_take('**')) {
        named.add((null, _expr()));
      } else if (_take('*')) {
        args.add((_expr(), true));
      } else if (_now.type == _T.name &&
          tokens[_at + 1].type == _T.op &&
          tokens[_at + 1].text == '=') {
        final name = _name();
        _at++;
        named.add((name, _expr()));
      } else {
        if (named.isNotEmpty) {
          _wrong('Werte ohne Namen stehen vor denen mit Namen.');
        }
        final value = _namedExpr();
        args.add((
          _is('for')
              ? _comprehension(
                  value,
                  null,
                  (env, items) => PyIter(items.iterator),
                )
              : value,
          false,
        ));
      }
      if (!_take(',')) break;
    }
    _want(')');
    if (named.isEmpty && args.every((e) => !e.$2)) {
      final plain = [for (final (arg, _) in args) arg];
      return (env) {
        final target = function(env);
        return env.py.call(
          target,
          [for (final arg in plain) arg(env)],
          const {},
          env,
        );
      };
    }
    return (env) {
      final target = function(env);
      final values = _collect(env, args);
      return env.py.call(target, values, {
        for (final (name, value) in named)
          if (name != null)
            name: value(env)
          else
            for (final MapEntry(:key, :value)
                in env.py.toDict(value(env)).map.entries)
              '$key': value,
      }, env);
    };
  }

  Ev _comprehension(
    Ev value,
    Ev? second,
    Object? Function(Env env, Iterable<Object?> items) build,
  ) {
    final loops = <(Put?, Ev)>[];
    final written = {..._written};
    while (true) {
      if (_take('for')) {
        final put = _targets();
        _want('in');
        loops.add((put, _or()));
      } else if (_take('if')) {
        loops.add((null, _or()));
      } else {
        break;
      }
    }
    // The names inside belong to it alone.
    _written = written;
    Iterable<Object?> run(Env env, int level) sync* {
      if (level == loops.length) {
        yield second == null ? value(env) : PyTuple([value(env), second(env)]);
        return;
      }
      final (put, over) = loops[level];
      if (put == null) {
        if (env.py.truth(over(env))) yield* run(env, level + 1);
        return;
      }
      for (final item in env.py.iterate(over(env))) {
        put(env, item);
        yield* run(env, level + 1);
      }
    }

    return (env) => build(env, run(Env(env.py, env), 0));
  }

  Ev _atom() {
    final token = _now;
    switch (token.type) {
      case _T.number:
        _at++;
        final value = token.value;
        return (_) => value;
      case _T.text:
        final parts = <Object>[];
        while (_now.type == _T.text) {
          parts.addAll((tokens[_at++].value! as _Text).parts);
        }
        if (parts.every((e) => e is String)) {
          final value = parts.join();
          return (_) => value;
        }
        final text = _Text(parts);
        return (env) => env.py.fill(text, env);
      case _T.name:
        if (_keywords.contains(token.text)) {
          final value = switch (token.text) {
            'True' => true,
            'False' => false,
            'None' => null,
            _ => _wrong('„${token.text}“ passt hier nicht hin.'),
          };
          _at++;
          return (_) => value;
        }
        _at++;
        final name = token.text;
        return (env) => env.read(name);
      case _T.op:
        if (_take('...')) return (_) => null;
        if (_take('(')) {
          if (_take(')')) return (_) => PyTuple(const []);
          if (_is('yield')) {
            throw Halt('yield geht hier nur als eigene Zeile.', _now.line);
          }
          final from = _at;
          final first = _is('*') ? null : _namedExpr();
          if (_is('for')) {
            final value = _comprehension(
              first!,
              null,
              (env, items) => PyIter(items.iterator),
            );
            _want(')');
            return value;
          }
          _at = from;
          final value = _tuple();
          _want(')');
          return value;
        }
        if (_take('[')) {
          final items = _items(']');
          if (items.$2 case final Ev whole) return whole;
          final all = items.$1;
          return (env) => _collect(env, all);
        }
        if (_take('{')) return _braces();
      default:
    }
    _wrong(
      token.type == _T.newline || token.type == _T.end
          ? 'Hier hört die Zeile zu früh auf.'
          : token.type == _T.indent || token.type == _T.dedent
          ? 'Hier fehlt etwas.'
          : '„${token.text}“ passt hier nicht hin.',
    );
  }

  (List<(Ev, bool)>, Ev?) _items(String end, [(Ev, bool)? first]) {
    final items = <(Ev, bool)>[?first];
    while (!_is(end)) {
      final star = _take('*');
      final value = star ? _binary(0) : _namedExpr();
      if (!star && items.isEmpty && _is('for')) {
        final whole = _comprehension(value, null, (env, items) {
          final result = <Object?>[];
          for (final item in items) {
            env.py.limits.grow(1);
            result.add(item);
          }
          return result;
        });
        _want(end);
        return (const [], whole);
      }
      items.add((value, star));
      if (!_take(',')) break;
    }
    _want(end);
    return (items, null);
  }

  Ev _braces() {
    if (_take('}')) return (_) => PyDict();
    final pairs = <(Ev?, Ev)>[];
    if (!_is('**')) {
      final star = _take('*');
      final first = star ? _binary(0) : _namedExpr();
      if (star || !_is(':')) {
        if (!star && _is('for')) {
          final set = _comprehension(
            first,
            null,
            (env, items) => _hashedSet(items),
          );
          _want('}');
          return set;
        }
        final all = _is('}')
            ? (() {
                _at++;
                return [(first, star)];
              })()
            : (() {
                _want(',');
                return _items('}', (first, star)).$1;
              })();
        return (env) => _hashedSet(_collect(env, all));
      }
      _at++;
      final value = _expr();
      if (_is('for')) {
        final dict = _comprehension(first, value, (env, items) {
          final result = PyDict();
          for (final item in items.cast<PyTuple>()) {
            env.py.limits.grow(1);
            result.map[item.items[0]] = item.items[1];
          }
          return result;
        });
        _want('}');
        return dict;
      }
      pairs.add((first, value));
      if (!_is('}')) _want(',');
    }
    while (!_is('}')) {
      if (_take('**')) {
        pairs.add((null, _expr()));
      } else {
        final key = _expr();
        _want(':');
        pairs.add((key, _expr()));
      }
      if (!_take(',')) break;
    }
    _want('}');
    return (env) {
      final result = PyDict();
      for (final (key, value) in pairs) {
        if (key == null) {
          result.map.addAll(env.py.toDict(value(env)).map);
        } else {
          result.map[key(env)] = value(env);
        }
      }
      return result;
    };
  }
}

/// The body of a class: functions inside do not see its names.
class _ClassEnv(super.py, super.parent) extends Env;

class _Slice(final Object? start, final Object? stop, final Object? step);

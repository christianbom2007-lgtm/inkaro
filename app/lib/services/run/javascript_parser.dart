part of 'javascript.dart';

typedef Ev = Object? Function(Env env);

/// Runs a statement. What comes back says how to go on, null is the next one.
typedef Run = _Signal? Function(Env env);
typedef Put = void Function(Env env, Object? value);

sealed class _Signal {
  const _Signal();
}

class const _Leave(final String? label, final bool again) extends _Signal;

class const _Result(final Object? value) extends _Signal;

const _stop = _Leave(null, false), _again = _Leave(null, true);

enum _T { name, number, text, template, regex, op, end }

class _Token(
  final _T type,
  final String text,
  final int line,

  /// Whether it stands on a new line, which can end a statement.
  final bool fresh, [
  final Object? value,
]);

const _keywords = {
  'break', 'case', 'catch', 'class', 'const', 'continue', 'debugger', //
  'default', 'delete', 'do', 'else', 'export', 'extends', 'false', 'finally',
  'for', 'function', 'if', 'import', 'in', 'instanceof', 'new', 'null',
  'return', 'super', 'switch', 'this', 'throw', 'true', 'try', 'typeof',
  'var', 'void', 'while', 'with',
};

const _signs = [
  '>>>=', '...', '===', '!==', '**=', '<<=', '>>=', '>>>', '&&=', '||=', //
  '??=', '=>', '==', '!=', '<=', '>=', '&&', '||', '??', '?.', '++', '--',
  '+=', '-=', '*=', '/=', '%=', '&=', '|=', '^=', '<<', '>>', '**', '{',
  '}', '(', ')', '[', ']', ';', ',', '<', '>', '+', '-', '*', '/', '%',
  '&', '|', '^', '!', '~', '?', ':', '=', '.',
];

Never _wrongAt(int line, String message) =>
    throw Halt('SyntaxError: $message', line);

class _Lexer {
  final String source;
  int at = 0, line = 1;
  _Lexer(this.source);

  static final _space = RegExp(r'[ \t\r\f\v\u00a0\ufeff]+'),
      _name = RegExp(r'#?[\p{L}_$][\p{L}\p{N}_$]*', unicode: true),
      _number = RegExp(
        r'0[xX][\da-fA-F_]+n?|0[bB][01_]+n?|0[oO][0-7_]+n?|'
        r'(?:\d[\d_]*\.?[\d_]*|\.\d[\d_]*)(?:[eE][+-]?\d+)?n?',
      );

  /// All tokens, or those up to the brace that ends a gap in a template.
  List<_Token> read({bool gap = false}) {
    final tokens = <_Token>[];
    var fresh = true, open = 0;
    void add(_T type, String text, [Object? value]) {
      tokens.add(_Token(type, text, line, fresh, value));
      fresh = false;
    }

    while (at < source.length) {
      final char = source[at];
      if (char == '\n') {
        line++;
        at++;
        fresh = true;
        continue;
      }
      if (_space.matchAsPrefix(source, at) case final match?) {
        at = match.end;
        continue;
      }
      if (source.startsWith('//', at)) {
        final end = source.indexOf('\n', at);
        at = end < 0 ? source.length : end;
        continue;
      }
      if (source.startsWith('/*', at)) {
        final end = source.indexOf('*/', at);
        if (end < 0) _wrongAt(line, 'Der Kommentar hört nicht auf.');
        final lines = '\n'.allMatches(source.substring(at, end)).length;
        line += lines;
        fresh = fresh || lines > 0;
        at = end + 2;
        continue;
      }
      if (char == '"' || char == "'") {
        final from = line;
        at++;
        final text = _text(char, false);
        tokens.add(_Token(_T.text, char, from, fresh, text));
        fresh = false;
        continue;
      }
      if (char == '`') {
        final from = line;
        at++;
        final parts = <Object>[];
        while (true) {
          parts.add(_text('`', true));
          if (source[at - 1] == '`') break;
          parts.add(read(gap: true));
        }
        tokens.add(_Token(_T.template, '`', from, fresh, parts));
        fresh = false;
        continue;
      }
      if (_number.matchAsPrefix(source, at) case final match?) {
        at = match.end;
        if (_name.matchAsPrefix(source, at) != null) {
          _wrongAt(line, 'Das ist keine Zahl und kein Name.');
        }
        add(_T.number, match[0]!, _value(match[0]!));
        continue;
      }
      if (_name.matchAsPrefix(source, at) case final match?) {
        at = match.end;
        add(_T.name, match[0]!);
        continue;
      }
      if (char == '/' && _startsRegex(tokens)) {
        _regex(add);
        continue;
      }
      final sign = _signs.where((e) => source.startsWith(e, at)).firstOrNull;
      if (sign == null) {
        _wrongAt(line, 'Das Zeichen „$char“ gehört hier nicht hin.');
      }
      // a ? .5 : 1
      final text =
          sign == '?.' &&
              at + 2 < source.length &&
              source.codeUnitAt(at + 2) ^ 48 < 10
          ? '?'
          : sign;
      if (gap && text == '}' && open-- == 0) {
        at++;
        add(_T.end, '}');
        return tokens;
      }
      if (text == '{') open++;
      at += text.length;
      add(_T.op, text);
    }
    if (gap) _wrongAt(line, 'Der Text hört nicht auf.');
    add(_T.end, '');
    return tokens;
  }

  static bool _startsRegex(List<_Token> tokens) {
    final last = tokens.lastOrNull;
    return switch (last?.type) {
      null => true,
      _T.op => !const {')', ']', '}', '++', '--'}.contains(last!.text),
      _T.name =>
        _keywords.contains(last!.text) &&
            !const {
              'this',
              'super',
              'null',
              'true',
              'false',
            }.contains(last.text),
      _ => false,
    };
  }

  void _regex(void Function(_T, String, [Object?]) add) {
    final from = ++at;
    var inside = false;
    while (true) {
      if (at >= source.length || source[at] == '\n') {
        _wrongAt(line, 'Der reguläre Ausdruck hört nicht auf.');
      }
      final char = source[at];
      if (char == r'\') {
        at += 2;
        continue;
      }
      if (char == '[') inside = true;
      if (char == ']') inside = false;
      if (char == '/' && !inside) break;
      at++;
    }
    final pattern = source.substring(from, at++);
    final flags = RegExp('[a-z]*').matchAsPrefix(source, at)![0]!;
    at += flags.length;
    add(_T.regex, '/', (pattern, flags));
  }

  static Object _value(String text) {
    text = text.replaceAll('_', '');
    final big = text.endsWith('n') && !text.startsWith(RegExp('0[xX]x'));
    if (big) text = text.substring(0, text.length - 1);
    final base = switch (text.length > 1 ? text[1].toLowerCase() : '') {
      'x' => 16,
      'b' => 2,
      'o' => 8,
      _ => 10,
    };
    if (base != 10) {
      final value = BigInt.parse(text.substring(2), radix: base);
      return big ? value : value.toDouble();
    }
    if (big) return BigInt.parse(text);
    return double.parse(
      text
          .replaceFirst(RegExp(r'^\.'), '0.')
          .replaceFirst(RegExp(r'\.(?=$|[eE])'), '.0'),
    );
  }

  String _text(String end, bool template) {
    final result = StringBuffer();
    while (true) {
      if (at >= source.length || !template && source[at] == '\n') {
        _wrongAt(line, 'Der Text hört nicht auf, es fehlt ein $end.');
      }
      final char = source[at++];
      if (char == end) return '$result';
      if (template && char == r'$' && at < source.length && source[at] == '{') {
        at++;
        return '$result';
      }
      if (char == '\n') line++;
      if (char != r'\') {
        result.write(char);
        continue;
      }
      if (at >= source.length) continue;
      final next = source[at++];
      switch (next) {
        case 'n':
          result.write('\n');
        case 't':
          result.write('\t');
        case 'r':
          result.write('\r');
        case 'b':
          result.write('\b');
        case 'v':
          result.write('\v');
        case 'f':
          result.write('\f');
        case '0':
          result.write('\u0000');
        case '\n':
          line++;
        case 'x' || 'u':
          final match = RegExp(
            next == 'x'
                ? '([0-9a-fA-F]{2})'
                : r'([0-9a-fA-F]{4})|\{([0-9a-fA-F]{1,6})\}',
          ).matchAsPrefix(source, at);
          if (match == null) _wrongAt(line, 'Dieses Zeichen gibt es nicht.');
          at = match.end;
          final code = int.parse(
            match[1] ?? (match.groupCount > 1 ? match[2]! : '0'),
            radix: 16,
          );
          if (code > 0x10ffff) _wrongAt(line, 'Dieses Zeichen gibt es nicht.');
          result.write(String.fromCharCode(code));
        default:
          result.write(next);
      }
    }
  }
}

/// Names that belong to one block.
class _Scope {
  final lets = <String, bool>{};
  final functions = <String, Ev>{};
  bool get isEmpty => lets.isEmpty && functions.isEmpty;

  Env enter(Env parent) {
    if (isEmpty) return parent;
    final env = Env(parent);
    fill(env);
    return env;
  }

  void fill(Env env) {
    for (final MapEntry(:key, :value) in lets.entries) {
      env.vars[key] = _Var(null, constant: value, ready: false);
    }
    for (final MapEntry(:key, :value) in functions.entries) {
      env.vars[key] = _Var(value(env));
    }
  }
}

/// Names that belong to a whole function.
class _Frame {
  final vars = <String>{};
  bool arguments = false;
}

/// A function as it stands in the source.
class _Code(
  final String name,
  final List<(Put, Ev?)> params,
  final Put? rest,
  final Set<String> names,
  final _Frame frame,
  final _Scope scope,
  final List<Run> body,
  final Ev? value, {
  final bool arrow = false,
  final bool method = false,
}) {
  late final int length = params.takeWhile((e) => e.$2 == null).length;
}

/// An expression, with what has to be known to write to it or to call it.
class _Node(
  final Ev read, {
  final Put? put,
  final _Node? object,
  final Ev? key,
  final String text = '(intermediate value)',
  final String? name,

  /// A chain with `?.` in it that has not ended yet.
  final bool open = false,

  /// Reached by `?.` itself.
  final bool maybe = false,
  final bool isSuper = false,
});

class _Parser {
  final List<_Token> tokens;
  int _at = 0;
  List<_Scope> _scopes;
  _Frame _frame;

  /// How many functions there are so far. A loop without any does not need to
  /// keep the values of every round.
  int _count = 0;

  _Parser(this.tokens, [_Frame? frame, List<_Scope>? scopes])
    : _frame = frame ?? _Frame(),
      _scopes = scopes ?? [_Scope()];

  _Token get _now => tokens[_at];
  int get _line => _now.line;

  bool _is(String text) =>
      _now.text == text && (_now.type == _T.op || _now.type == _T.name);
  bool _take(String text) {
    if (!_is(text)) return false;
    _at++;
    return true;
  }

  Never _wrong(String message) => _wrongAt(_line, message);
  String get _shown => switch (_now) {
    _Token(type: _T.end) => 'das Ende',
    _Token(type: _T.text) => 'ein Text',
    _Token(type: _T.template) => 'ein Text',
    _Token(:final text) => '„$text“',
  };

  void _want(String text) {
    if (!_take(text)) {
      _wrong('Hier wird „$text“ erwartet, da steht aber $_shown.');
    }
  }

  void _end() {
    if (_take(';') || _is('}') || _now.type == _T.end || _now.fresh) return;
    _wrong('Hier wird das Ende der Anweisung erwartet, da steht aber $_shown.');
  }

  String _name([String what = 'ein Name']) {
    if (_now.type != _T.name || _keywords.contains(_now.text)) {
      _wrong('Hier wird $what erwartet, da steht aber $_shown.');
    }
    return tokens[_at++].text;
  }

  // ------------------------------------------------------------ Statements

  ({_Frame frame, _Scope scope, List<Run> body}) program() {
    final body = <Run>[];
    while (_now.type != _T.end) {
      body.add(_statement());
    }
    return (frame: _frame, scope: _scopes.single, body: body);
  }

  static _Signal? _runAll(List<Run> body, Env env) {
    for (final run in body) {
      final signal = run(env);
      if (signal != null) return signal;
    }
    return null;
  }

  T _within<T>(_Scope scope, T Function() read) {
    _scopes.add(scope);
    final result = read();
    _scopes.removeLast();
    return result;
  }

  Run _block() {
    _want('{');
    final scope = _Scope(), body = <Run>[];
    _within(scope, () {
      while (!_is('}')) {
        if (_now.type == _T.end) {
          _wrong('Hier fehlt eine schließende Klammer }.');
        }
        body.add(_statement());
      }
    });
    _want('}');
    return (env) => _runAll(body, scope.enter(env));
  }

  bool get _isLet {
    if (!_is('let')) return false;
    final next = tokens[_at + 1];
    return next.type == _T.name && !_keywords.contains(next.text) ||
        next.type == _T.op && const {'[', '{'}.contains(next.text);
  }

  bool get _isAsync =>
      _is('async') &&
      !tokens[_at + 1].fresh &&
      (tokens[_at + 1].text == 'function' ||
          tokens[_at + 1].text == '(' && _arrowAfter(_at + 1) ||
          tokens[_at + 1].type == _T.name && tokens[_at + 2].text == '=>');

  Run _statement([Set<String> labels = const {}]) {
    final line = _line;
    final run = _plain(labels);
    return (env) {
      _js.line = line;
      return run(env);
    };
  }

  Run _plain(Set<String> labels) {
    if (_now.type == _T.op) {
      if (_is('{')) return _block();
      if (_take(';')) return (_) => null;
    }
    if (_isAsync) _noAsync();
    if (_is('const') || _is('var') || _isLet) {
      final run = _declaration();
      _end();
      return run;
    }
    if (_now.type == _T.name) {
      switch (_now.text) {
        case 'if':
          return _if();
        case 'for':
          return _for(labels);
        case 'while':
          _at++;
          final test = _condition();
          final body = _statement();
          return (env) {
            while (_js.truth(test(env))) {
              switch (_after(body(env), labels)) {
                case (true, final signal):
                  return signal;
                case _:
              }
            }
            return null;
          };
        case 'do':
          _at++;
          final body = _statement();
          _want('while');
          final test = _condition();
          _take(';');
          return (env) {
            do {
              switch (_after(body(env), labels)) {
                case (true, final signal):
                  return signal;
                case _:
              }
            } while (_js.truth(test(env)));
            return null;
          };
        case 'switch':
          return _switch(labels);
        case 'function':
          _at++;
          if (_is('*')) _noGenerator();
          final name = _name();
          final make = _function(name);
          _scopes.last.functions[name] = make;
          return (_) => null;
        case 'class':
          _at++;
          final name = _name();
          _scopes.last.lets[name] = false;
          final make = _class(name);
          return (env) {
            env.vars[name]!.start(make(env));
            return null;
          };
        case 'return':
          _at++;
          if (_is(';') || _is('}') || _now.fresh || _now.type == _T.end) {
            _take(';');
            const nothing = _Result(null);
            return (_) => nothing;
          }
          final value = _expression();
          _end();
          return (env) => _Result(value(env));
        case 'break' || 'continue':
          final again = tokens[_at++].text == 'continue';
          String? label;
          if (_now.type == _T.name && !_now.fresh) label = _name();
          _end();
          final signal = label == null
              ? (again ? _again : _stop)
              : _Leave(label, again);
          return (_) => signal;
        case 'throw':
          final line = _line;
          _at++;
          final value = _expression();
          _end();
          return (env) => throw JsError(value(env), line);
        case 'try':
          return _try();
        case 'import' || 'export':
          throw Halt(
            'Module gibt es hier nicht. Lass import und export weg.',
            _line,
          );
        case 'debugger':
          _at++;
          _end();
          return (_) => null;
      }
      if (tokens[_at + 1].text == ':' &&
          tokens[_at + 1].type == _T.op &&
          !_keywords.contains(_now.text)) {
        final label = _name();
        _at++;
        final body = _statement({...labels, label});
        return (env) {
          final signal = body(env);
          return signal is _Leave && signal.label == label && !signal.again
              ? null
              : signal;
        };
      }
    }
    final value = _expression();
    _end();
    return (env) {
      value(env);
      return null;
    };
  }

  /// Whether a loop ends here, and what it passes on.
  static (bool, _Signal?) _after(_Signal? signal, Set<String> labels) {
    if (signal == null) return const (false, null);
    if (signal is _Leave) {
      if (signal.label == null || labels.contains(signal.label)) {
        return (!signal.again, null);
      }
    }
    return (true, signal);
  }

  Ev _condition() {
    _want('(');
    final test = _expression();
    _want(')');
    return test;
  }

  Run _if() {
    _at++;
    final test = _condition();
    final body = _statement();
    final other = _take('else') ? _statement() : null;
    return (env) => _js.truth(test(env)) ? body(env) : other?.call(env);
  }

  Run _declaration() {
    final kind = tokens[_at++].text;
    final all = <Run>[];
    do {
      final line = _line;
      final simple = _now.type == _T.name;
      final name = simple ? _now.text : null;
      final put = _pattern(kind);
      if (_take('=')) {
        final value = _assignment(name);
        all.add((env) {
          put(env, value(env));
          return null;
        });
      } else if (kind == 'const' || !simple) {
        _wrongAt(line, 'Hier fehlt ein Wert, also ein = dahinter.');
      } else if (kind == 'let') {
        all.add((env) {
          put(env, null);
          return null;
        });
      }
    } while (_take(','));
    return all.length == 1 ? all.single : (env) => _runAll(all, env);
  }

  /// Something that takes a value. [kind] says what new names become, without
  /// it the places exist already.
  Put _pattern(String? kind) {
    if (_take('[')) {
      final parts = <Put?>[];
      Put? rest;
      while (!_is(']')) {
        if (_take(',')) {
          parts.add(null);
          continue;
        }
        if (_take('...')) {
          rest = _pattern(kind);
          break;
        }
        parts.add(_withInitial(_pattern(kind)));
        if (!_is(']')) _want(',');
      }
      _want(']');
      return (env, value) {
        final iterator = _js.iterate(value).iterator;
        for (final part in parts) {
          final item = iterator.moveNext() ? iterator.current : null;
          part?.call(env, item);
        }
        if (rest != null) {
          final others = <Object?>[];
          while (iterator.moveNext()) {
            others.add(iterator.current);
          }
          rest(env, _js.array(others));
        }
      };
    }
    if (_take('{')) {
      final parts = <(Ev, Put)>[];
      Put? rest;
      while (!_is('}')) {
        if (_take('...')) {
          rest = _pattern(kind);
          break;
        }
        final short = _now.type == _T.name ? _now.text : null;
        final at = _at;
        final key = _key();
        if (_take(':')) {
          parts.add((key, _withInitial(_pattern(kind))));
        } else {
          if (short == null) _wrong('Hier wird „:“ erwartet.');
          _at = at;
          parts.add((key, _withInitial(_pattern(kind))));
        }
        if (!_is('}')) _want(',');
      }
      _want('}');
      return (env, value) {
        if (value == null || value == jsNull) {
          _js.fail(
            'TypeError',
            "Cannot destructure '${_js.str(value)}' as it is "
                '${_js.str(value)}.',
          );
        }
        final used = <Object>{};
        for (final (key, put) in parts) {
          final name = _js.key(key(env));
          used.add(name);
          put(env, _js.get(value, name));
        }
        if (rest != null) {
          final result = _js.object();
          for (final key in _js.keys(value)) {
            if (!used.contains(key)) result.props[key] = _js.get(value, key);
          }
          rest(env, result);
        }
      };
    }
    if (kind == null) {
      final node = _suffixes(_atom());
      return node.put ?? _wrong('Dem lässt sich nichts zuweisen.');
    }
    final name = _name();
    if (kind == 'param') {
      _params.add(name);
      return (env, value) => env.vars[name] = _Var(value);
    }
    if (kind == 'var') {
      _frame.vars.add(name);
      return (env, value) => env.find(name)!.value = value;
    }
    final lets = _scopes.last.lets;
    if (lets.containsKey(name)) {
      _wrongAt(
        tokens[_at - 1].line,
        "Identifier '$name' has already been declared",
      );
    }
    lets[name] = kind == 'const';
    return (env, value) => env.vars[name]!.start(value);
  }

  var _params = <String>{};

  Put _withInitial(Put put) {
    if (!_take('=')) return put;
    final initial = _assignment();
    return (env, value) => put(env, value ?? initial(env));
  }

  Run _for(Set<String> labels) {
    _at++;
    if (_is('await')) _noAsync();
    _want('(');
    final scope = _Scope(), before = _count;
    return _within(scope, () {
      final declared = _is('const') || _is('var') || _isLet;
      final from = _at;
      // Either „of“ and „in“, or the three parts.
      Put? put;
      if (declared || _is('[') || _is('{') || _now.type == _T.name) {
        final kind = declared ? tokens[_at++].text : null;
        final vars = {..._frame.vars};
        try {
          put = _pattern(kind);
        } on Halt {
          put = null;
        }
        if (put == null || !_is('of') && !_is('in')) {
          put = null;
          _at = from;
          scope.lets.clear();
          _frame.vars
            ..clear()
            ..addAll(vars);
        }
      }
      if (put != null) {
        final target = put, keys = tokens[_at++].text == 'in';
        final over = _expression();
        _want(')');
        final body = _statement();
        return (env) {
          final value = over(env);
          final items = keys
              ? (value == null || value == jsNull
                    ? const <Object?>[]
                    : _js.allKeys(value))
              : _js.iterate(value);
          for (final item in items) {
            final inner = scope.enter(env);
            target(inner, item);
            switch (_after(body(inner), labels)) {
              case (true, final signal):
                return signal;
              case _:
            }
          }
          return null;
        };
      }
      Run? start;
      if (declared) {
        start = _declaration();
      } else if (!_is(';')) {
        final value = _expression();
        start = (env) {
          value(env);
          return null;
        };
      }
      _want(';');
      final test = _is(';') ? null : _expression();
      _want(';');
      final next = _is(')') ? null : _expression();
      _want(')');
      final body = _statement();
      final copies = _count > before && scope.lets.isNotEmpty;
      return (env) {
        var inner = scope.enter(env);
        start?.call(inner);
        while (test == null || _js.truth(test(inner))) {
          switch (_after(body(inner), labels)) {
            case (true, final signal):
              return signal;
            case _:
          }
          if (copies) {
            // Functions made in a round keep the values of that round.
            final old = inner;
            inner = Env(env);
            for (final MapEntry(:key, :value) in old.vars.entries) {
              inner.vars[key] = _Var(value.value, constant: value.constant);
            }
          }
          next?.call(inner);
        }
        return null;
      };
    });
  }

  Run _switch(Set<String> labels) {
    _at++;
    final value = _condition();
    _want('{');
    final scope = _Scope(), body = <Run>[];
    final cases = <(Ev, int)>[];
    var initial = -1;
    _within(scope, () {
      while (!_take('}')) {
        if (_take('default')) {
          initial = body.length;
          _want(':');
        } else if (_take('case')) {
          cases.add((_expression(), body.length));
          _want(':');
        } else {
          if (_now.type == _T.end) {
            _wrong('Hier fehlt eine schließende Klammer }.');
          }
          body.add(_statement());
        }
      }
    });
    return (env) {
      final wanted = value(env), inner = scope.enter(env);
      var from = initial;
      for (final (test, at) in cases) {
        if (Js.same(wanted, test(inner))) {
          from = at;
          break;
        }
      }
      if (from < 0) return null;
      for (var i = from; i < body.length; i++) {
        final signal = body[i](inner);
        if (signal == null) continue;
        return signal is _Leave && signal.label == null && !signal.again
            ? null
            : signal;
      }
      return null;
    };
  }

  Run _try() {
    _at++;
    final body = _block();
    Run? handler, last;
    if (_take('catch')) {
      final scope = _Scope();
      _within(scope, () {
        Put? put;
        if (_take('(')) {
          put = _pattern('let');
          _want(')');
        }
        final inside = _block();
        handler = (env) {
          final inner = scope.enter(env);
          put?.call(inner, _js.caught);
          return inside(inner);
        };
      });
    }
    if (_take('finally')) last = _block();
    if (handler == null && last == null) _wrong('Hier wird „catch“ erwartet.');
    return (env) {
      _Signal? run() {
        if (handler == null) return body(env);
        final depth = _js.limits.depth;
        try {
          return body(env);
        } on JsError catch (error) {
          _js.limits.depth = depth;
          _js.caught = error.value;
          return handler!(env);
        } on StackOverflowError {
          _js.limits.depth = depth;
          _js.caught = _js.tooDeep().value;
          return handler!(env);
        }
      }

      if (last == null) return run();
      final _Signal? signal;
      try {
        signal = run();
      } on JsError {
        if (last(env) case final other?) return other;
        rethrow;
      }
      return last(env) ?? signal;
    };
  }

  Never _noAsync() => throw Halt(
    'async, await und Versprechen (Promise) gibt es hier nicht.',
    _line,
  );
  Never _noGenerator() =>
      throw Halt('Funktionen mit * gibt es hier nicht.', _line);

  // ------------------------------------------------------------- Functions

  /// Reads the brackets and the body, after the name.
  Ev _function(String name, {bool method = false}) {
    _count++;
    final code = _body(name, () {
      _want('(');
      return _paramList();
    }, method: method);
    return (env) => _js.function(code, env);
  }

  (List<(Put, Ev?)>, Put?) _paramList() {
    final params = <(Put, Ev?)>[];
    Put? rest;
    while (!_is(')')) {
      if (_take('...')) {
        rest = _pattern('param');
        break;
      }
      final put = _pattern('param');
      params.add((put, _take('=') ? _assignment() : null));
      if (!_is(')')) _want(',');
    }
    _want(')');
    return (params, rest);
  }

  _Code _body(
    String name,
    (List<(Put, Ev?)>, Put?) Function() head, {
    bool arrow = false,
    bool method = false,
    String? field,
  }) {
    final (frame, scopes, params) = (_frame, _scopes, _params);
    final own = _Frame();
    final scope = _Scope();
    _frame = own;
    _scopes = [scope];
    _params = {};
    final (list, rest) = head();
    final names = _params;
    final body = <Run>[];
    Ev? value;
    if (arrow) {
      if (_now.fresh) _wrong('Vor „=>“ darf keine neue Zeile beginnen.');
      _want('=>');
    }
    if (field != null) {
      value = _assignment(field);
    } else if (arrow && !_is('{')) {
      value = _assignment();
    } else {
      _want('{');
      while (!_is('}')) {
        if (_now.type == _T.end) {
          _wrong('Hier fehlt eine schließende Klammer }.');
        }
        body.add(_statement());
      }
      _want('}');
    }
    _frame = frame;
    _scopes = scopes;
    _params = params;
    if (arrow && own.arguments) frame.arguments = true;
    return _Code(
      name,
      list,
      rest,
      names,
      own,
      scope,
      body,
      value,
      arrow: arrow,
      method: method,
    );
  }

  Ev _class(String name) {
    _count++;
    final parent = _take('extends') ? _suffixes(_atom()).read : null;
    _want('{');
    _Code? constructor;
    final parts = <void Function(Env env, JsFunc type, JsObj proto)>[];
    final fields = <(Ev, _Code?)>[];
    while (!_take('}')) {
      if (_take(';')) continue;
      bool word(String text) {
        final next = tokens[_at + 1];
        if (!_is(text) ||
            next.type == _T.op &&
                const {'(', '=', ';', '}'}.contains(next.text)) {
          return false;
        }
        _at++;
        return true;
      }

      final fixed = word('static');
      if (fixed && _is('{')) {
        final code = _body('', () => (const [], null), method: true);
        parts.add((env, type, _) {
          _js.call(_js.function(code, env)..home = type, type, const []);
        });
        continue;
      }
      if (word('async')) _noAsync();
      if (_is('*')) _noGenerator();
      final getter = word('get'), setter = !getter && word('set');
      final shown = _now.type == _T.name || _now.type == _T.text
          ? (_now.value as String? ?? _now.text)
          : '';
      final key = _key();
      if (_is('(')) {
        _at++;
        final code = _body(
          shown == 'constructor' ? name : shown,
          _paramList,
          method: true,
        );
        if (shown == 'constructor' && !fixed) {
          constructor = code;
          continue;
        }
        parts.add((env, type, proto) {
          final home = fixed ? type : proto;
          final function = _js.function(code, env)..home = home;
          final at = _js.key(key(env));
          if (getter || setter) {
            final old = home.props[at];
            home.props[at] = _Accessor(
              getter ? function : (old is _Accessor ? old.getter : null),
              setter ? function : (old is _Accessor ? old.setter : null),
            );
          } else {
            home.props[at] = function;
          }
          (home.hidden ??= {}).add(at);
        });
        continue;
      }
      _Code? value;
      if (_take('=')) {
        value = _body(
          shown,
          () => (const [], null),
          method: true,
          field: shown,
        );
      }
      _end();
      if (fixed) {
        parts.add((env, type, _) {
          type.props[_js.key(key(env))] = value == null
              ? null
              : _js.call(_js.function(value, env)..home = type, type, const []);
        });
      } else {
        fields.add((key, value));
      }
    }
    return (env) {
      final inner = Env(env);
      final base = parent?.call(env);
      if (parent != null &&
          base != jsNull &&
          (base is! JsFunc || !base.makes)) {
        _js.fail(
          'TypeError',
          'Class extends value ${_js.inspect(base)} is not a constructor or '
              'null',
        );
      }
      final type = JsFunc(
        base is JsFunc ? base : _js.functionProto,
        name,
        constructor?.length ?? 0,
        null,
      );
      final proto = JsObj(
        base is JsFunc
            ? base.props['prototype'] as JsObj?
            : (base == jsNull ? null : _js.objectProto),
      );
      type
        ..isClass = true
        ..makes = true
        ..parent = parent != null
        ..code = constructor
        ..scope = inner
        ..home = proto
        ..props['prototype'] = proto;
      proto.props['constructor'] = type;
      proto.hidden = {'constructor'};
      type.hidden = {'prototype'};
      if (name.isNotEmpty) inner.vars[name] = _Var(type, constant: true);
      type.fields = [
        for (final (key, value) in fields)
          (
            _js.key(key(inner)),
            value == null ? null : (_js.function(value, inner)..home = proto),
          ),
      ];
      for (final part in parts) {
        part(inner, type, proto);
      }
      return type;
    };
  }

  // ----------------------------------------------------------- Expressions

  Ev _expression() {
    final first = _assignment();
    if (!_is(',')) return first;
    final all = [first];
    while (_take(',')) {
      all.add(_assignment());
    }
    return (env) {
      Object? result;
      for (final value in all) {
        result = value(env);
      }
      return result;
    };
  }

  int _closing(int at) {
    var depth = 0;
    for (; at < tokens.length; at++) {
      final token = tokens[at];
      if (token.type != _T.op) continue;
      if (const {'(', '[', '{'}.contains(token.text)) depth++;
      if (const {')', ']', '}'}.contains(token.text) && --depth == 0) return at;
    }
    return tokens.length - 1;
  }

  bool _arrowAfter(int at) {
    final end = _closing(at);
    return end + 1 < tokens.length &&
        tokens[end + 1].text == '=>' &&
        tokens[end + 1].type == _T.op;
  }

  /// [name] is what a function without one is called.
  Ev _assignment([String? name]) {
    if (_isAsync) _noAsync();
    if (_now.type == _T.name && _now.text == 'yield') _noGenerator();
    if (_is('(') && _arrowAfter(_at)) {
      _count++;
      final code = _body(name ?? '', () {
        _want('(');
        return _paramList();
      }, arrow: true);
      return (env) => _js.function(code, env);
    }
    if (_now.type == _T.name &&
        tokens[_at + 1].text == '=>' &&
        tokens[_at + 1].type == _T.op) {
      _count++;
      final code = _body(name ?? '', () {
        final put = _pattern('param');
        return ([(put, null)], null);
      }, arrow: true);
      return (env) => _js.function(code, env);
    }
    if (_is('[') || _is('{')) {
      final end = _closing(_at);
      if (end + 1 < tokens.length &&
          tokens[end + 1].text == '=' &&
          tokens[end + 1].type == _T.op) {
        final put = _pattern(null);
        _want('=');
        final value = _assignment();
        return (env) {
          final result = value(env);
          put(env, result);
          return result;
        };
      }
    }
    if (name != null && (_is('function') || _is('class'))) {
      final next = tokens[_at + 1];
      if (next.text == '(' || next.text == '{' || next.text == 'extends') {
        final isClass = tokens[_at++].text == 'class';
        final made = isClass ? _class(name) : _function(name);
        // It may be called at once.
        if (_is('(') || _is('.')) return _suffixes(_Node(made)).read;
        return made;
      }
    }
    final left = _choice();
    if (_now.type != _T.op) return left.read;
    final op = _now.text;
    if (op == '=') {
      final put = left.put ?? _wrong('Dem lässt sich nichts zuweisen.');
      _at++;
      final value = _assignment(left.name);
      if (left.object != null && !left.isSuper) {
        final object = left.object!.read, key = left.key!;
        return (env) {
          final target = object(env), at = key(env), result = value(env);
          _js.set(target, at, result);
          return result;
        };
      }
      return (env) {
        final result = value(env);
        put(env, result);
        return result;
      };
    }
    if (op.length < 2 ||
        !op.endsWith('=') ||
        const {'==', '===', '!=', '!==', '<=', '>=', '=>'}.contains(op)) {
      return left.read;
    }
    if (left.put == null) _wrong('Dem lässt sich nichts zuweisen.');
    _at++;
    final value = _assignment();
    final sign = op.substring(0, op.length - 1);
    return _change(left, (env, old) {
      switch (sign) {
        case '&&' when !_js.truth(old):
        case '||' when _js.truth(old):
        case '??' when old != null && old != jsNull:
          return (old, false);
        case '&&' || '||' || '??':
          return (value(env), true);
      }
      return (_js.binary(sign, old, value(env)), true);
    });
  }

  /// Reads a place, works something out and writes it back, looking at the
  /// object and the key only once.
  static Ev _change(
    _Node node,
    (Object?, bool) Function(Env env, Object? old) run, {
    bool before = false,
  }) {
    if (node.object != null && !node.isSuper) {
      final object = node.object!.read, key = node.key!;
      return (env) {
        final target = object(env);
        var at = key(env);
        if (at is! double) at = _js.key(at);
        final old = _js.get(target, at);
        final (result, write) = run(env, old);
        if (write) _js.set(target, at, result);
        return before ? _js.number(old) : result;
      };
    }
    final read = node.read, put = node.put!;
    return (env) {
      final old = read(env);
      final (result, write) = run(env, old);
      if (write) put(env, result);
      return before ? _js.number(old) : result;
    };
  }

  _Node _choice() {
    final test = _binary(0);
    if (!_take('?')) return test;
    final yes = _assignment();
    _want(':');
    final no = _assignment();
    final read = test.read;
    return _Node((env) => _js.truth(read(env)) ? yes(env) : no(env));
  }

  static const _levels = {
    '??': 1, '||': 2, '&&': 3, '|': 4, '^': 5, '&': 6, //
    '==': 7, '!=': 7, '===': 7, '!==': 7,
    '<': 8, '>': 8, '<=': 8, '>=': 8, 'instanceof': 8, 'in': 8,
    '<<': 9, '>>': 9, '>>>': 9, '+': 10, '-': 10, '*': 11, '/': 11, '%': 11,
    '**': 12,
  };

  _Node _binary(int least) {
    var left = _unary();
    while (true) {
      final op = _now.text;
      final level = _now.type == _T.op || op == 'instanceof' || op == 'in'
          ? _levels[op]
          : null;
      if (level == null || level < least || _now.type == _T.text) return left;
      _at++;
      final a = left.read, b = _binary(op == '**' ? level : level + 1).read;
      final text = left.text;
      left = _Node(switch (op) {
        '&&' => (env) {
          final value = a(env);
          return _js.truth(value) ? b(env) : value;
        },
        '||' => (env) {
          final value = a(env);
          return _js.truth(value) ? value : b(env);
        },
        '??' => (env) {
          final value = a(env);
          return value == null || value == jsNull ? b(env) : value;
        },
        '===' => (env) => Js.same(a(env), b(env)),
        '!==' => (env) => !Js.same(a(env), b(env)),
        '<' => (env) {
          final x = a(env), y = b(env);
          return x is double && y is double ? x < y : _js.less('<', x, y);
        },
        '+' => (env) {
          final x = a(env), y = b(env);
          return x is double && y is double ? x + y : _js.binary('+', x, y);
        },
        '-' => (env) {
          final x = a(env), y = b(env);
          return x is double && y is double ? x - y : _js.binary('-', x, y);
        },
        '*' => (env) {
          final x = a(env), y = b(env);
          return x is double && y is double ? x * y : _js.binary('*', x, y);
        },
        '>' || '<=' || '>=' => (env) => _js.less(op, a(env), b(env)),
        'instanceof' => (env) => _js.isInstance(a(env), b(env), text),
        'in' => (env) => _js.has(b(env), a(env)),
        '==' => (env) => _js.loose(a(env), b(env)),
        '!=' => (env) => !_js.loose(a(env), b(env)),
        _ => (env) => _js.binary(op, a(env), b(env)),
      });
    }
  }

  _Node _unary() {
    final op = _now.text;
    if (_now.type == _T.op) {
      switch (op) {
        case '!':
          _at++;
          final value = _unary().read;
          return _Node((env) => !_js.truth(value(env)));
        case '-' || '+' || '~':
          _at++;
          final value = _unary().read;
          return _Node((env) => _js.unary(op, value(env)));
        case '++' || '--':
          _at++;
          final node = _unary();
          if (node.put == null) _wrong('Dem lässt sich nichts zuweisen.');
          final by = op == '++' ? 1.0 : -1.0;
          return _Node(_change(node, (_, old) => (_js.step(old, by), true)));
      }
    } else if (_now.type == _T.name) {
      switch (op) {
        case 'typeof':
          _at++;
          final node = _unary();
          final name = node.name;
          if (name != null && node.object == null) {
            return _Node((env) {
              final found = env.find(name);
              return found == null && !_js.globals.containsKey(name)
                  ? 'undefined'
                  : Js.typeOf(node.read(env));
            });
          }
          return _Node((env) => Js.typeOf(node.read(env)));
        case 'void':
          _at++;
          final value = _unary().read;
          return _Node((env) {
            value(env);
            return null;
          });
        case 'delete':
          _at++;
          final node = _unary();
          if (node.object == null) _wrong('Das lässt sich nicht löschen.');
          final object = node.object!.read, key = node.key!;
          return _Node((env) => _js.remove(object(env), key(env)));
        case 'await':
          _noAsync();
      }
    }
    final node = _suffixes(_atom());
    if (_now.type == _T.op && !_now.fresh && (_is('++') || _is('--'))) {
      if (node.put == null) _wrong('Dem lässt sich nichts zuweisen.');
      final by = tokens[_at++].text == '++' ? 1.0 : -1.0;
      return _Node(
        _change(node, (_, old) => (_js.step(old, by), true), before: true),
      );
    }
    return node;
  }

  /// Stands for the value of a chain that ended early at `?.`.
  static const _broken = Object();

  _Node _suffixes(_Node node, {bool calls = true}) {
    while (true) {
      final wasOpen = node.open;
      if (_now.type == _T.template) {
        final line = _line;
        final (texts, values) = _pieces();
        final tag = _callee(node);
        node = _Node((env) {
          final (self, function) = tag(env);
          final strings = _js.array([...texts]);
          strings.props['raw'] = _js.array([...texts]);
          _js.line = line;
          return _js.call(function, self, [
            strings,
            for (final value in values) value(env),
          ]);
        });
        continue;
      }
      if (_now.type != _T.op) break;
      final maybe = _is('?.');
      if (maybe) {
        _at++;
        if (_now.type == _T.name) _at--;
      }
      if (_take('.') || maybe && _take('?.')) {
        if (_now.type != _T.name) {
          _wrong('Hier wird ein Name erwartet, da steht aber $_shown.');
        }
        final name = tokens[_at++].text;
        node = _member(node, (_) => name, name, maybe, wasOpen);
      } else if (_is('[')) {
        _at++;
        final key = _expression();
        _want(']');
        node = _member(node, key, null, maybe, wasOpen);
      } else if (_is('(') && calls) {
        final line = _line;
        _at++;
        final args = _arguments();
        final target = _callee(node), text = node.text;
        node = _Node(
          (env) {
            final (self, function) = target(env);
            if (identical(function, _broken)) return _broken;
            if (maybe && (function == null || function == jsNull)) {
              return _broken;
            }
            final values = args(env);
            _js.line = line;
            if (function is! JsFunc) {
              _js.fail('TypeError', '$text is not a function');
            }
            return _js.call(function, self, values);
          },
          open: wasOpen || maybe,
          text: '$text(...)',
        );
      } else {
        break;
      }
    }
    if (!node.open) return node;
    // Here a broken chain ends.
    final read = node.read;
    return _Node(
      (env) {
        final value = read(env);
        return identical(value, _broken) ? null : value;
      },
      object: node.object,
      key: node.key,
      text: node.text,
    );
  }

  /// The function and what `this` is in it.
  static (Object?, Object?) Function(Env env) _callee(_Node node) {
    final object = node.object, key = node.key;
    if (object == null || key == null) {
      final read = node.read;
      return (env) => (null, read(env));
    }
    if (node.isSuper) {
      final read = node.read;
      return (env) => (env.self, read(env));
    }
    final read = object.read, text = object.text;
    return (env) {
      final self = read(env);
      if (identical(self, _broken)) return const (null, _broken);
      if (node.maybe && (self == null || self == jsNull)) {
        return const (null, _broken);
      }
      return (self, _js.get(self, key(env), text));
    };
  }

  _Node _member(_Node object, Ev key, String? name, bool maybe, bool open) {
    final read = object.read, text = object.text;
    return _Node(
      (env) {
        final self = read(env);
        if (identical(self, _broken)) return _broken;
        if (maybe && (self == null || self == jsNull)) return _broken;
        return _js.get(self, key(env), text);
      },
      put: maybe || open
          ? null
          : (env, value) => _js.set(read(env), key(env), value),
      object: object,
      key: key,
      text: name == null ? '$text[...]' : '$text.$name',
      name: name,
      open: open || maybe,
      maybe: maybe,
    );
  }

  List<Object?> Function(Env env) _arguments([String end = ')']) {
    final items = <(Ev, bool)>[];
    while (!_is(end)) {
      final all = _take('...');
      items.add((_assignment(), all));
      if (!_is(end)) _want(',');
    }
    _want(end);
    if (items.every((e) => !e.$2)) {
      final plain = [for (final (e, _) in items) e];
      return (env) => [for (final value in plain) value(env)];
    }
    return (env) => [
      for (final (value, all) in items)
        if (all) ..._js.iterate(value(env)) else value(env),
    ];
  }

  /// The name of a part of an object or a class.
  Ev _key() {
    final token = _now;
    switch (token.type) {
      case _T.name:
        _at++;
        return (_) => token.text;
      case _T.text:
        _at++;
        return (_) => token.value;
      case _T.number:
        _at++;
        final name = _js.str(token.value);
        return (_) => name;
      case _ when _take('['):
        final value = _assignment();
        _want(']');
        return value;
      default:
        _wrong('Hier wird ein Name erwartet, da steht aber $_shown.');
    }
  }

  (List<String>, List<Ev>) _pieces() {
    final parts = tokens[_at++].value! as List<Object>;
    final texts = <String>[], values = <Ev>[];
    for (final part in parts) {
      if (part is String) {
        texts.add(part);
        continue;
      }
      final inner = _Parser(part as List<_Token>, _frame, _scopes)
        .._params = _params;
      values.add(inner._expression());
      if (inner._now.type != _T.end) {
        inner._wrong('Hier wird „}“ erwartet, da steht aber ${inner._shown}.');
      }
      _count += inner._count;
    }
    return (texts, values);
  }

  _Node _atom() {
    final token = _now;
    switch (token.type) {
      case _T.number || _T.text:
        _at++;
        final value = token.value;
        return _Node(
          (_) => value,
          text: value is String ? '"$value"' : token.text,
        );
      case _T.template:
        final (texts, values) = _pieces();
        return _Node((env) {
          final result = StringBuffer(texts.first);
          for (final (i, value) in values.indexed) {
            result
              ..write(_js.str(_js.primitive(value(env), 'string')))
              ..write(texts[i + 1]);
          }
          _js.limits.grow(result.length ~/ 64);
          return '$result';
        });
      case _T.regex:
        _at++;
        final (pattern, flags) = token.value! as (String, String);
        return _Node((_) => _js.regex(pattern, flags));
      case _T.op:
        if (_take('(')) {
          final value = _expression();
          _want(')');
          return _Node(value);
        }
        if (_take('[')) return _Node(_array());
        if (_take('{')) return _Node(_object());
      case _T.end:
      case _T.name:
        switch (token.text) {
          case 'true' || 'false':
            _at++;
            final value = token.text == 'true';
            return _Node((_) => value);
          case 'null':
            _at++;
            return _Node((_) => jsNull);
          case 'this':
            _at++;
            return _Node((env) => env.self, text: 'this');
          case 'function':
            _at++;
            if (_is('*')) _noGenerator();
            if (_is('(')) return _Node(_function(''));
            final name = _name();
            final make = _function(name);
            return _Node((env) {
              final inner = Env(env);
              final function = make(inner);
              inner.vars[name] = _Var(function);
              return function;
            });
          case 'class':
            _at++;
            return _Node(_class(_is('{') || _is('extends') ? '' : _name()));
          case 'new':
            return _new();
          case 'super':
            return _super();
        }
        final name = _name('ein Wert');
        if (name == 'arguments') _frame.arguments = true;
        if (name == 'require' || name == 'Promise') {
          if (name == 'Promise') _noAsync();
          throw Halt(
            'Module gibt es hier nicht, also auch kein require().',
            token.line,
          );
        }
        return _Node(
          (env) => env.read(name),
          put: (env, value) => env.write(name, value),
          text: name,
          name: name,
        );
    }
    _wrong('Hier wird ein Wert erwartet, da steht aber $_shown.');
  }

  _Node _new() {
    final line = _line;
    _at++;
    if (_take('.')) {
      _want('target');
      return _Node((env) => env.frame?.target);
    }
    final type = _is('new') ? _new() : _suffixes(_atom(), calls: false);
    final args = _take('(') ? _arguments() : (Env _) => const <Object?>[];
    return _Node((env) {
      final function = type.read(env), values = args(env);
      _js.line = line;
      if (function is! JsFunc || !function.makes) {
        _js.fail('TypeError', '${type.text} is not a constructor');
      }
      return _js.construct(function, values, function);
    });
  }

  _Node _super() {
    final line = _line;
    _at++;
    if (_take('(')) {
      final args = _arguments();
      return _Node((env) {
        final frame = env.frame!, own = frame.function!;
        final parent = own.isClass ? own.proto : own.home?.props['constructor'];
        final values = args(env);
        _js.line = line;
        if (parent is! JsFunc) {
          _js.fail('TypeError', 'Super constructor null is not a constructor');
        }
        if (frame.ready) {
          _js.fail(
            'ReferenceError',
            'Super constructor may only be called once',
          );
        }
        final made = _js.construct(parent, values, frame.target!);
        frame
          ..value = made
          ..ready = true;
        _js.fillFields(own, made);
        return made;
      }, text: 'super');
    }
    final Ev key;
    String? name;
    if (_take('.')) {
      name = tokens[_at++].text;
      final text = name;
      key = (_) => text;
    } else {
      _want('[');
      key = _expression();
      _want(']');
    }
    return _Node(
      (env) {
        final home = env.frame?.function?.home;
        return _js.find(home?.proto, _js.key(key(env)), env.self);
      },
      put: (env, value) => _js.set(env.self, key(env), value),
      object: _Node((env) => env.self),
      key: key,
      text: '(intermediate value).${name ?? ''}',
      isSuper: true,
    );
  }

  Ev _array() {
    final items = <(Ev?, bool)>[];
    while (!_is(']')) {
      if (_take(',')) {
        items.add((null, false));
        continue;
      }
      final all = _take('...');
      items.add((_assignment(), all));
      if (!_is(']')) _want(',');
    }
    _want(']');
    return (env) {
      final result = <Object?>[];
      for (final (value, all) in items) {
        if (value == null) {
          result.add(_hole);
        } else if (all) {
          result.addAll(_js.iterate(value(env)));
        } else {
          result.add(value(env));
        }
      }
      return _js.array(result);
    };
  }

  Ev _object() {
    final parts = <void Function(Env env, JsObj object)>[];
    while (!_is('}')) {
      if (_take('...')) {
        final from = _assignment();
        parts.add((env, object) {
          final value = from(env);
          if (value == null || value == jsNull) return;
          for (final key in _js.keys(value)) {
            object.props[key] = _js.get(value, key);
          }
        });
        if (!_is('}')) _want(',');
        continue;
      }
      bool word(String text) {
        final next = tokens[_at + 1];
        if (!_is(text) ||
            next.type == _T.op &&
                const {'(', ':', ',', '}', '='}.contains(next.text)) {
          return false;
        }
        _at++;
        return true;
      }

      if (word('async')) _noAsync();
      if (_is('*')) _noGenerator();
      final getter = word('get'), setter = !getter && word('set');
      final token = _now;
      final shown = token.type == _T.text ? token.value! as String : token.text;
      final key = _key();
      if (_take('(')) {
        _count++;
        final code = _body(shown, _paramList, method: true);
        parts.add((env, object) {
          final function = _js.function(code, env)..home = object;
          final at = _js.key(key(env));
          if (getter || setter) {
            final old = object.props[at];
            object.props[at] = _Accessor(
              getter ? function : (old is _Accessor ? old.getter : null),
              setter ? function : (old is _Accessor ? old.setter : null),
            );
          } else {
            object.props[at] = function;
          }
        });
      } else if (_take(':')) {
        final value = _assignment(shown);
        parts.add((env, object) {
          final at = _js.key(key(env));
          object.props[at] = value(env);
        });
      } else {
        if (token.type != _T.name || _keywords.contains(token.text)) {
          _wrong('Hier wird „:“ erwartet, da steht aber $_shown.');
        }
        if (token.text == 'arguments') _frame.arguments = true;
        parts.add((env, object) {
          object.props[token.text] = env.read(token.text);
        });
      }
      if (!_is('}')) _want(',');
    }
    _want('}');
    return (env) {
      final object = _js.object();
      _js.limits.grow(1);
      for (final part in parts) {
        part(env, object);
      }
      return object;
    };
  }
}

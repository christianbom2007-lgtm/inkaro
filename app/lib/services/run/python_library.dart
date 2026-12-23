part of 'python.dart';

final _notImplemented = PyModule('NotImplemented', const {});

typedef _Args = List<Object?>;
typedef _Named = Map<String, Object?>;

int _whole(Python py, Object? value) => switch (value) {
  final int value => value,
  true => 1,
  false => 0,
  BigInt() => throw const Halt('Diese Zahl ist zu groß.'),
  _ => py.fail(
    'TypeError',
    "'${py.typeName(value)}' object cannot be interpreted as an integer",
  ),
};

void _count(Python py, String name, _Args args, int least, [int? most]) {
  most ??= least;
  if (args.length < least || most >= 0 && args.length > most) {
    py.fail(
      'TypeError',
      '$name expected ${least == most ? '$least' : 'at ${args.length < least ? 'least $least' : 'most $most'}'} '
          'argument${(args.length < least ? least : most) == 1 ? '' : 's'}, '
          'got ${args.length}',
    );
  }
}

List<Object?> _sorted(
  Python py,
  Iterable<Object?> items, [
  _Named named = const {},
]) {
  final key = named['key'];
  final list = [
    for (final item in items) (key == null ? item : py.call(key, [item]), item),
  ];
  py.limits.grow(list.length);
  final reverse = py.truth(named['reverse'] ?? false);
  int order((Object?, Object?) a, (Object?, Object?) b) {
    final (x, y) = reverse ? (b.$1, a.$1) : (a.$1, b.$1);
    return py.less(x, y) ? -1 : (py.less(y, x) ? 1 : 0);
  }

  // Equal ones keep their order, also backwards.
  void sort(int from, int to) {
    if (to - from < 2) return;
    final middle = (from + to) ~/ 2;
    sort(from, middle);
    sort(middle, to);
    final left = list.sublist(from, middle);
    var i = 0, j = middle, at = from;
    while (i < left.length) {
      list[at++] = j < to && order(left[i], list[j]) > 0
          ? list[j++]
          : left[i++];
    }
  }

  sort(0, list.length);
  return [for (final (_, item) in list) item];
}

Object? _extreme(Python py, String name, _Args args, _Named named) {
  final items = args.length == 1 ? py.iterate(args.single) : args;
  final key = named['key'];
  Object? best, bestKey;
  var first = true;
  for (final item in items) {
    final value = key == null ? item : py.call(key, [item]);
    if (first ||
        (name == 'min' ? py.less(value, bestKey) : py.less(bestKey, value))) {
      best = item;
      bestKey = value;
      first = false;
    }
  }
  if (!first) return best;
  if (named.containsKey('default')) return named['default'];
  py.fail('ValueError', '$name() iterable argument is empty');
}

Object? _sum(Python py, Iterable<Object?> items, Object? start) {
  Object? total = start;
  // Python adds fractions more exactly than one after the other.
  double? sum;
  var lost = 0.0;
  for (final item in items) {
    if (sum == null && total is double && Python._isNumber(item)) sum = total;
    if (sum == null || !Python._isNumber(item)) {
      if (sum != null) {
        total = sum + lost;
        sum = null;
        lost = 0;
      }
      total = py.binary('+', total, item);
      continue;
    }
    final value = py._double(item), next = sum + value;
    lost += sum.abs() >= value.abs()
        ? (sum - next) + value
        : (value - next) + sum;
    sum = next;
  }
  return sum == null ? total : (lost.isFinite ? sum + lost : sum);
}

Object? _toInt(Python py, _Args args) {
  if (args.isEmpty) return 0;
  final value = args.first;
  if (args.length > 1) {
    final text = py.str(value).trim().toLowerCase().replaceAll('_', '');
    final base = _whole(py, args[1]);
    final result = BigInt.tryParse(
      text.replaceFirst(RegExp('^0[xbo]'), ''),
      radix: base,
    );
    if (result != null) return _norm(result);
    py.fail(
      'ValueError',
      'invalid literal for int() with base $base: ${py.repr(value)}',
    );
  }
  switch (value) {
    case int() || BigInt():
      return value;
    case bool():
      return value ? 1 : 0;
    case final double value:
      if (value.isNaN) {
        py.fail('ValueError', 'cannot convert float NaN to integer');
      }
      if (value.isInfinite) {
        py.fail('OverflowError', 'cannot convert float infinity to integer');
      }
      return _norm(BigInt.from(value));
    case final String text:
      final clean = text.trim();
      if (RegExp(r'^[+-]?\d+(_\d+)*$').hasMatch(clean)) {
        return _norm(BigInt.parse(clean.replaceAll('_', '')));
      }
      py.fail(
        'ValueError',
        'invalid literal for int() with base 10: ${py.repr(text)}',
      );
    case PyObj() when value.type.find('__int__') != null:
      return py.invoke(value, '__int__');
  }
  py.fail(
    'TypeError',
    'int() argument must be a string, a bytes-like object or a real number, '
        "not '${py.typeName(value)}'",
  );
}

double _toDouble(Python py, Object? value) {
  if (value is! String) {
    if (value is PyObj && value.type.find('__float__') != null) {
      return py._double(py.invoke(value, '__float__'));
    }
    if (Python._isNumber(value)) return py._double(value);
    py.fail(
      'TypeError',
      'float() argument must be a string or a real number, not '
          "'${py.typeName(value)}'",
    );
  }
  final text = value.trim().toLowerCase();
  final special = RegExp(r'^([+-]?)(inf|infinity|nan)$').firstMatch(text);
  if (special != null) {
    if (special[2] == 'nan') return double.nan;
    return special[1] == '-' ? double.negativeInfinity : double.infinity;
  }
  final result =
      RegExp(r'^[+-]?(\d[\d_]*\.?\d*|\.\d+)(e[+-]?\d+)?$').hasMatch(text)
      ? double.tryParse(
          text.replaceAll('_', '').replaceFirst(RegExp(r'\.(?=e|$)'), '.0'),
        )
      : null;
  return result ??
      py.fail(
        'ValueError',
        'could not convert string to float: ${py.repr(value)}',
      );
}

Object _round(Python py, _Args args) {
  final value = args.first;
  final digits = args.length > 1 && args[1] != null
      ? _whole(py, args[1])
      : null;
  if (value is PyObj) return py.invoke(value, '__round__', args.sublist(1))!;
  if (value is! double) {
    if (digits == null || digits >= 0) return _toInt(py, [value])!;
    final unit = BigInt.from(10).pow(-digits), whole = _big(value);
    final rest = whole % unit, twice = rest * BigInt.two;
    final down = whole - rest;
    final up = twice > unit || twice == unit && (down ~/ unit).isOdd;
    return _norm(up ? down + unit : down);
  }
  if (digits == null) {
    if (!value.isFinite) return _toInt(py, [value])!;
    return _norm(BigInt.parse(fixed(value, 0)));
  }
  if (!value.isFinite || digits > 300) return value;
  if (digits < 0) {
    return py._double(
      _round(py, [
        _toInt(py, [value]),
        digits,
      ]),
    );
  }
  return double.parse(fixed(value, digits));
}

/// [value] as [spec] says, like `format()`.
String formatted(Python py, Object? value, String spec) {
  if (value is PyObj && value.type.find('__format__') != null) {
    return py.str(py.invoke(value, '__format__', [spec]));
  }
  if (spec.isEmpty) return py.str(value);
  final match = RegExp(
    r'^(?:([\s\S])?([<>=^]))?([+\- ]?)(#?)(0?)(\d*)([,_]?)(?:\.(\d+))?([a-zA-Z%]?)$',
  ).firstMatch(spec);
  if (match == null) {
    py.fail(
      'ValueError',
      "Invalid format specifier '$spec' for object of type "
          "'${py.typeName(value)}'",
    );
  }
  final zero = match[5]!.isNotEmpty;
  final fill = match[1] ?? (zero && match[2] == null ? '0' : ' ');
  final width = int.tryParse(match[6]!) ?? 0;
  final comma = match[7]!;
  final digits = match[8] == null ? null : int.parse(match[8]!);
  if (width > 10000 || (digits ?? 0) > 400) {
    throw const Halt('So breit wird hier nichts ausgegeben.');
  }
  var kind = match[9]!;
  final number = Python._isNumber(value);
  var align = match[2] ?? (zero && number ? '=' : (number ? '>' : '<'));
  String sign = '', body;
  if (!number || value is bool && kind.isEmpty) {
    if (kind.isNotEmpty && kind != 's') {
      py.fail(
        'ValueError',
        "Unknown format code '$kind' for object of type "
            "'${py.typeName(value)}'",
      );
    }
    body = py.str(value);
    if (digits != null && body.length > digits) {
      body = body.substring(0, digits);
    }
    if (align == '=') align = '<';
  } else {
    String group(String text, [int size = 3]) {
      if (comma.isEmpty) return text;
      final end = text.indexOf(RegExp('[.e%]'));
      final whole = end < 0 ? text : text.substring(0, end);
      return whole.replaceAllMapped(
            RegExp('\\B(?=([0-9a-fA-F]{$size})+\$)'),
            (_) => comma,
          ) +
          (end < 0 ? '' : text.substring(end));
    }

    if ('dxXobcn'.contains(kind) && kind.isNotEmpty ||
        kind.isEmpty && value is! double) {
      if (value is double) {
        py.fail(
          'ValueError',
          "Unknown format code '$kind' for object of type 'float'",
        );
      }
      final whole = _big(value);
      if (whole.isNegative) sign = '-';
      final base = switch (kind) {
        'x' || 'X' => 16,
        'o' => 8,
        'b' => 2,
        _ => 10,
      };
      body = kind == 'c'
          ? String.fromCharCode(whole.toInt())
          : group(whole.abs().toRadixString(base), base == 10 ? 3 : 4);
      if (kind == 'X') body = body.toUpperCase();
      if (match[4]!.isNotEmpty && base != 10) sign += '0$kind';
    } else {
      final real = py._double(value);
      if (real.isNegative && !real.isNaN) sign = '-';
      final size = real.abs();
      if (!size.isFinite) {
        body = size.isNaN ? 'nan' : 'inf';
      } else {
        String power(int places) {
          final (text, exponent) = _rounded(size, places + 1);
          final mark = exponent < 0 ? '-' : '+';
          return '${text[0]}${places > 0 ? '.${text.substring(1)}' : ''}'
              'e$mark${exponent.abs().toString().padLeft(2, '0')}';
        }

        switch (kind) {
          case 'f' || 'F':
            body = group(fixed(size, digits ?? 6));
          case '%':
            body = '${group(fixed(size * 100, digits ?? 6))}%';
          case 'e' || 'E':
            body = power(digits ?? 6);
            if (kind == 'E') body = body.toUpperCase();
          case 'g' || 'G' || '':
            if (kind.isEmpty && digits == null) {
              body = group(Python._floatText(size));
            } else {
              final places = math.max(1, digits ?? 6);
              final (text, exponent) = size == 0
                  ? ('0', 0)
                  : _rounded(size, places);
              final most = kind.isEmpty ? places - 1 : places;
              if (exponent < -4 ||
                  exponent >= most && !(kind.isEmpty && size == 0)) {
                final short = text.replaceFirst(RegExp(r'0+$'), '');
                body =
                    '${text[0]}${short.length > 1 ? '.${short.substring(1)}' : ''}'
                    'e${exponent < 0 ? '-' : '+'}'
                    '${exponent.abs().toString().padLeft(2, '0')}';
              } else {
                body = fixed(size, math.max(0, places - 1 - exponent));
                if (body.contains('.')) {
                  body = body.replaceFirst(RegExp(r'\.?0+$'), '');
                }
                if (kind.isEmpty && !body.contains('.')) body = '$body.0';
                body = group(body);
              }
            }
          default:
            py.fail(
              'ValueError',
              "Unknown format code '$kind' for object of type "
                  "'${py.typeName(value)}'",
            );
        }
      }
    }
    if (sign.isEmpty || sign.startsWith('0')) {
      if (match[3] == '+' || match[3] == ' ') sign = '${match[3]}$sign';
    }
  }
  final room = width - sign.length - body.length;
  if (room <= 0) return '$sign$body';
  return switch (align) {
    '<' => '$sign$body${fill * room}',
    '^' => '${fill * (room ~/ 2)}$sign$body${fill * (room - room ~/ 2)}',
    '=' => '$sign${fill * room}$body',
    _ => '${fill * room}$sign$body',
  };
}

/// Rounded to a number of digits that count, and the exponent of the first.
(String, int) _rounded(double value, int digits) {
  if (value == 0) return ('0' * digits, 0);
  var exponent = shortest(value).$2;
  String cut() {
    final places = digits - 1 - exponent;
    if (places >= 0) return fixed(value, places).replaceAll('.', '');
    final unit = BigInt.from(10).pow(-places);
    final whole = BigInt.from(value);
    var top = whole ~/ unit;
    final twice = (whole - top * unit) * BigInt.two;
    if (twice > unit || twice == unit && top.isOdd) top += BigInt.one;
    return '$top';
  }

  var text = cut().replaceFirst(RegExp('^0+'), '');
  if (text.length > digits) {
    exponent++;
    text = text.substring(0, digits);
  }
  return (text.padRight(digits, '0'), exponent);
}

String _percent(Python py, String text, Object? value) {
  final items = value is PyTuple ? value.items : [value];
  var next = 0;
  final result = text.replaceAllMapped(
    RegExp(r'%(?:\((\w+)\))?([-+ 0#]*)(\d+)?(?:\.(\d+))?([a-zA-Z%])'),
    (match) {
      final kind = match[5]!;
      if (kind == '%') return '%';
      final Object? item;
      if (match[1] != null) {
        item = py.item(value, match[1]);
      } else {
        if (next >= items.length) {
          py.fail('TypeError', 'not enough arguments for format string');
        }
        item = items[next++];
      }
      final flags = match[2]!, width = match[3] ?? '';
      final digits = match[4] == null ? '' : '.${match[4]}';
      if (kind == 's' || kind == 'r') {
        final shown = kind == 'r' ? py.repr(item) : py.str(item);
        return formatted(
          py,
          shown,
          '${flags.contains('-') ? '<' : '>'}$width$digits',
        );
      }
      if (!Python._isNumber(item)) {
        py.fail(
          'TypeError',
          '%$kind format: a real number is required, not ${py.typeName(item)}',
        );
      }
      final whole = 'di'.contains(kind);
      return formatted(
        py,
        whole ? _toInt(py, [item]) : item,
        '${flags.contains('-') ? '<' : ''}${flags.contains('+') ? '+' : ''}'
        '${flags.contains('0') && !flags.contains('-') ? '0' : ''}$width'
        '${whole ? '' : digits}${whole ? 'd' : kind}',
      );
    },
  );
  if (next < items.length && value is! PyDict && next > 0 ||
      next == 0 &&
          value is! PyDict &&
          items.isNotEmpty &&
          !text.contains('%(')) {
    py.fail(
      'TypeError',
      'not all arguments converted during string formatting',
    );
  }
  return result;
}

String _formatText(Python py, String text, _Args args, _Named named) {
  var next = 0;
  String build(String text) => text.replaceAllMapped(
    RegExp(
      r'\{\{|\}\}|\{([^{}:!]*)(?:!([rsa]))?(?::((?:[^{}]|\{[^{}]*\})*))?\}',
    ),
    (match) {
      if (match[0] == '{{') return '{';
      if (match[0] == '}}') return '}';
      final path = RegExp(r'^[^.\[]*').stringMatch(match[1]!)!;
      final Object? start;
      final index = path.isEmpty ? next++ : int.tryParse(path);
      if (index != null) {
        if (index >= args.length) {
          py.fail(
            'IndexError',
            'Replacement index $index out of range for positional args tuple',
          );
        }
        start = args[index];
      } else {
        if (!named.containsKey(path)) {
          throw PyError(
            PyObj(py._errors['KeyError']!)..values['args'] = PyTuple([path]),
          );
        }
        start = named[path];
      }
      var value = start;
      for (final step in RegExp(
        r'\.(\w+)|\[([^\]]+)\]',
      ).allMatches(match[1]!.substring(path.length))) {
        value = step[1] != null
            ? py.attribute(value, step[1]!)
            : py.item(value, int.tryParse(step[2]!) ?? step[2]);
      }
      if (match[2] == 'r') value = py.repr(value);
      if (match[2] == 's') value = py.str(value);
      final spec = match[3] ?? '';
      return formatted(py, value, spec.contains('{') ? build(spec) : spec);
    },
  );
  return build(text);
}

PyDict _counter(Python py, [Object? items]) {
  final result = PyDict()
    ..counts = true
    ..missing = () => 0;
  if (items is PyDict) {
    result.map.addAll(items.map);
  } else if (items != null) {
    for (final item in py.iterate(items)) {
      result.map[item] = py.binary('+', result.map[item] ?? 0, 1);
    }
  }
  return result;
}

List<MapEntry<Object?, Object?>> _common(Python py, PyDict counter) =>
    _sorted(py, counter.map.entries, {
      'key': Builtin('', (args, _) => (args.single! as MapEntry).value),
      'reverse': true,
    }).cast();

/// A list that is also taken from the front.
class _Deque extends ListBase<Object?> {
  final List<Object?> _items;
  final int? most;
  _Deque(this._items, this.most);
  @override
  int get length => _items.length;
  @override
  set length(int value) => _items.length = value;
  @override
  Object? operator [](int index) => _items[index];
  @override
  void operator []=(int index, Object? value) => _items[index] = value;
  @override
  void add(Object? element) {
    _items.add(element);
    if (most != null && length > most!) _items.removeAt(0);
  }

  @override
  void addAll(Iterable<Object?> iterable) => iterable.toList().forEach(add);
}

Map<String, Object?> _builtins(Python py) {
  Builtin make(String name, Object? Function(_Args args, _Named named) run) =>
      Builtin(name, run);
  Iterable<Object?> optional(_Args args) =>
      args.isEmpty ? const [] : py.iterate(args.first);
  List<Object?> list(Iterable<Object?> items) {
    final result = <Object?>[];
    for (final item in items) {
      py.limits.grow(1);
      result.add(item);
    }
    return result;
  }

  final all = [
    make('print', (args, named) {
      final text = [for (final arg in args) py.str(arg)]
          .join(named['sep'] == null ? ' ' : py.str(named['sep']));
      py.limits.out(
        '$text${named['end'] == null ? '\n' : py.str(named['end'])}',
      );
      return null;
    }),
    make('len', (args, _) {
      _count(py, 'len()', args, 1);
      return py.length(args.single);
    }),
    make('range', (args, _) {
      _count(py, 'range', args, 1, 3);
      final [first, ...rest] = [for (final e in args) _whole(py, e)];
      final step = rest.length > 1 ? rest[1] : 1;
      if (step == 0) py.fail('ValueError', 'range() arg 3 must not be zero');
      return rest.isEmpty
          ? PyRange(0, first, 1)
          : PyRange(first, rest[0], step);
    }),
    make('int', (args, _) => _toInt(py, args)),
    make('float', (args, _) => args.isEmpty ? 0.0 : _toDouble(py, args.single)),
    make('str', (args, _) => args.isEmpty ? '' : py.str(args.first)),
    make('repr', (args, _) => py.repr(args.single)),
    make('ascii', (args, _) => py.repr(args.single)),
    make('bool', (args, _) => args.isNotEmpty && py.truth(args.single)),
    make('list', (args, _) => list(optional(args))),
    make('tuple', (args, _) => PyTuple(list(optional(args)))),
    make('set', (args, _) => _hashedSet(optional(args))),
    make('frozenset', (args, _) => _hashedSet(optional(args))),
    make('dict', (args, named) {
      final result = PyDict();
      if (args.isNotEmpty) result.map.addAll(py.toDict(args.first).map);
      return result..map.addAll(named);
    }),
    make(
      'sum',
      (args, named) => _sum(
        py,
        py.iterate(args.first),
        args.length > 1 ? args[1] : named['start'] ?? 0,
      ),
    ),
    make('min', (args, named) => _extreme(py, 'min', args, named)),
    make('max', (args, named) => _extreme(py, 'max', args, named)),
    make(
      'sorted',
      (args, named) => _sorted(py, py.iterate(args.single), named),
    ),
    make('reversed', (args, _) {
      final value = args.single;
      if (value is PyObj && value.type.find('__reversed__') != null) {
        return py.invoke(value, '__reversed__');
      }
      return PyIter(py.iterate(value).toList().reversed.iterator);
    }),
    make('enumerate', (args, named) {
      final start = _whole(py, args.length > 1 ? args[1] : named['start'] ?? 0);
      return PyIter(
        py
            .iterate(args.first)
            .indexed
            .map((e) => PyTuple([start + e.$1, e.$2]))
            .iterator,
      );
    }),
    make('zip', (args, _) {
      Iterable<Object?> pairs() sync* {
        final all = [for (final arg in args) py.iterate(arg).iterator];
        while (all.isNotEmpty) {
          final items = <Object?>[];
          for (final e in all) {
            if (!e.moveNext()) return;
            items.add(e.current);
          }
          yield PyTuple(items);
        }
      }

      return PyIter(pairs().iterator);
    }),
    make('map', (args, _) {
      Iterable<Object?> run() sync* {
        final all = [for (final arg in args.skip(1)) py.iterate(arg).iterator];
        while (true) {
          final items = <Object?>[];
          for (final e in all) {
            if (!e.moveNext()) return;
            items.add(e.current);
          }
          yield py.call(args.first, items);
        }
      }

      return PyIter(run().iterator);
    }),
    make(
      'filter',
      (args, _) => PyIter(
        py
            .iterate(args[1])
            .where((e) => py.truth(args[0] == null ? e : py.call(args[0], [e])))
            .iterator,
      ),
    ),
    make(
      'iter',
      (args, _) => switch (args.first) {
        final PyIter iter => iter,
        final PyObj value when value.type.find('__iter__') != null => py.invoke(
          value,
          '__iter__',
        ),
        final value => PyIter(py.iterate(value).iterator),
      },
    ),
    make('next', (args, _) {
      final value = args.first;
      if (value is PyObj) return py.invoke(value, '__next__');
      if (value is! PyIter) {
        py.fail(
          'TypeError',
          "'${py.typeName(value)}' object is not an iterator",
        );
      }
      if (value.iterator.moveNext()) return value.iterator.current;
      if (args.length > 1) return args[1];
      py.fail('StopIteration', '');
    }),
    make(
      'abs',
      (args, _) => switch (args.single) {
        final double value => value.abs(),
        final PyObj value => py.invoke(value, '__abs__'),
        final value when Python._isWhole(value) => _norm(_big(value).abs()),
        final value => py.fail(
          'TypeError',
          "bad operand type for abs(): '${py.typeName(value)}'",
        ),
      },
    ),
    make(
      'round',
      (args, named) => _round(py, [
        ...args,
        if (named.containsKey('ndigits')) named['ndigits'],
      ]),
    ),
    make('any', (args, _) => py.iterate(args.single).any(py.truth)),
    make('all', (args, _) => py.iterate(args.single).every(py.truth)),
    make('ord', (args, _) {
      final text = args.single;
      if (text is! String || text.runes.length != 1) {
        py.fail(
          'TypeError',
          text is String
              ? 'ord() expected a character, but string of length '
                    '${text.length} found'
              : 'ord() expected string of length 1, but '
                    '${py.typeName(text)} found',
        );
      }
      return text.runes.first;
    }),
    make('chr', (args, _) {
      final code = _whole(py, args.single);
      if (code < 0 || code > 0x10ffff) {
        py.fail('ValueError', 'chr() arg not in range(0x110000)');
      }
      return String.fromCharCode(code);
    }),
    make(
      'divmod',
      (args, _) => PyTuple([
        py.binary('//', args[0], args[1]),
        py.binary('%', args[0], args[1]),
      ]),
    ),
    make('pow', (args, _) {
      if (args.length < 3) return py.binary('**', args[0], args[1]);
      return _norm(_big(args[0]).modPow(_big(args[1]), _big(args[2])));
    }),
    for (final (name, base, mark) in [
      ('bin', 2, '0b'),
      ('oct', 8, '0o'),
      ('hex', 16, '0x'),
    ])
      make(name, (args, _) {
        _whole(py, args.single is BigInt ? 0 : args.single);
        final value = _big(args.single);
        return '${value.isNegative ? '-' : ''}$mark'
            '${value.abs().toRadixString(base)}';
      }),
    make(
      'format',
      (args, _) =>
          formatted(py, args.first, args.length > 1 ? py.str(args[1]) : ''),
    ),
    make(
      'type',
      (args, _) => switch (args.single) {
        PyObj(:final type) => type,
        final value =>
          py.builtins[py.typeName(value)] ??
              PyClass(py.typeName(value), const [], {}),
      },
    ),
    make('isinstance', (args, _) => _isInstance(py, args[0], args[1])),
    make('issubclass', (args, _) {
      final (a, b) = (args[0], args[1]);
      return identical(a, b) || a is PyClass && b is PyClass && a.isA(b);
    }),
    make(
      'callable',
      (args, _) => switch (args.single) {
        PyFunc() || Builtin() || Bound() || PyClass() => true,
        PyObj(:final type) => type.find('__call__') != null,
        _ => false,
      },
    ),
    make('id', (args, _) => identityHashCode(args.single)),
    make('hash', (args, _) => _hash(args.single)),
    make('getattr', (args, _) {
      try {
        return py.attribute(args[0], py.str(args[1]));
      } on PyError catch (error) {
        if (args.length > 2 && error.value.type.name == 'AttributeError') {
          return args[2];
        }
        rethrow;
      }
    }),
    make('hasattr', (args, _) {
      try {
        py.attribute(args[0], py.str(args[1]));
        return true;
      } on PyError catch (error) {
        if (error.value.type.name == 'AttributeError') return false;
        rethrow;
      }
    }),
    make('setattr', (args, _) {
      py.setAttribute(args[0], py.str(args[1]), args[2]);
      return null;
    }),
    make('vars', (args, _) => py.attribute(args.single, '__dict__')),
    make(
      'dir',
      (args, _) => [
        if (args.firstOrNull case PyObj(:final values, :final type)) ...{
          ...values.keys,
          for (final e in type.order) ...e.values.keys,
        },
      ]..sort(),
    ),
    make('locals', (_, _) => PyDict()),
    make('globals', (_, _) => PyDict()),
    make(
      'super',
      (args, _) => switch (args) {
        [final PyClass after, final PyObj self] => PySuper(
          self,
          self.type,
          after,
        ),
        _ => py.fail('RuntimeError', 'super(): no arguments'),
      },
    ),
    make(
      'property',
      (args, _) => PyProperty(args.first, args.length > 1 ? args[1] : null),
    ),
    make('staticmethod', (args, _) => PyStatic(args.single, false)),
    make('classmethod', (args, _) => PyStatic(args.single, true)),
  ];
  return {
    for (final e in all) e.name: e,
    'NotImplemented': _notImplemented,
    'Ellipsis': null,
  };
}

bool _isInstance(Python py, Object? value, Object? type) => switch (type) {
  PyTuple(:final items) => items.any((e) => _isInstance(py, value, e)),
  final PyClass type when identical(type, py.object) => true,
  final PyClass type => value is PyObj && value.type.isA(type),
  Builtin(name: 'int') => Python._isWhole(value),
  Builtin(name: 'dict') => value is PyDict,
  Builtin(name: 'list') => value is List && value is! _Deque,
  Builtin(name: 'type') => value is PyClass || py.typeName(value) == 'type',
  Builtin(:final name) => py.typeName(value) == name,
  null => value == null,
  _ => py.fail(
    'TypeError',
    'isinstance() arg 2 must be a type, a tuple of types, or a union',
  ),
};

/// What hangs on a type itself, such as `str.upper` or `dict.fromkeys`.
Object? _ofType(Python py, String type, String name) {
  if (type == 'dict' && name == 'fromkeys') {
    return Builtin(name, (args, _) {
      final result = PyDict();
      for (final key in py.iterate(args.first)) {
        result.map[key] = args.length > 1 ? args[1] : null;
      }
      return result;
    });
  }
  if (type == 'str' && name == 'maketrans') {
    return Builtin(name, (args, _) {
      final result = PyDict();
      if (args.length == 1) return py.toDict(args.single);
      final [from, to, ...rest] = [for (final e in args) py.str(e)];
      for (var i = 0; i < from.length; i++) {
        result.map[from[i]] = to[i];
      }
      for (final char in rest.firstOrNull?.split('') ?? const <String>[]) {
        result.map[char] = null;
      }
      return result;
    });
  }
  if (type == 'chain' && name == 'from_iterable') {
    return Builtin(
      name,
      (args, _) => PyIter(py.iterate(args.single).expand(py.iterate).iterator),
    );
  }
  if (!Python._types.contains(type) || type == 'type') return null;
  final sample = switch (type) {
    'str' => '',
    'list' => <Object?>[],
    'dict' => PyDict(),
    'set' => _hashedSet(),
    'int' => 0,
    'float' => 0.0,
    _ => null,
  };
  if (sample == null || _method(py, sample, name) == null) return null;
  return Builtin(
    name,
    (args, named) =>
        py.call(py.attribute(args.first, name), args.sublist(1), named),
  );
}

Object? _method(Python py, Object? self, String name) {
  Object? Function(_Args args, _Named named)? run = switch (self) {
    final String text => _textMethod(py, text, name),
    final List<Object?> list => _listMethod(py, list, name),
    final PyDict dict => _dictMethod(py, dict, name),
    final Set<Object?> set => _setMethod(py, set, name),
    PyTuple(:final items) when name == 'count' || name == 'index' =>
      _listMethod(py, items, name),
    final PyProperty property when name == 'setter' => (args, _) => PyProperty(
      property.getter,
      args.single,
    ),
    final PyProperty property when name == 'getter' => (args, _) => PyProperty(
      args.single,
      property.setter,
    ),
    final double value when name == 'is_integer' => (
      _,
      _,
    ) => value.isFinite && value == value.truncateToDouble(),
    final value
        when name == 'bit_length' && (value is int || value is BigInt) =>
      (_, _) => _big(value).abs().bitLength,
    final PyIter iter when name == '__next__' => (_, _) {
      if (iter.iterator.moveNext()) return iter.iterator.current;
      py.fail('StopIteration', '');
    },
    _ => null,
  };
  if (run == null && name == '__len__') run = (_, _) => py.length(self);
  if (run == null && name == '__str__') run = (_, _) => py.str(self);
  if (run == null && name == '__iter__') {
    run = (_, _) => PyIter(py.iterate(self).iterator);
  }
  return run == null ? null : Builtin(name, run);
}

final _letter = RegExp(r'^\p{L}+$', unicode: true),
    _digit = RegExp(r'^\p{Nd}+$', unicode: true),
    _letterOrDigit = RegExp(r'^[\p{L}\p{N}]+$', unicode: true);

Object? Function(_Args, _Named)? _textMethod(
  Python py,
  String text,
  String name,
) {
  String arg(_Args args, int i, [String? initial]) {
    if (i >= args.length || args[i] == null) {
      if (initial != null) return initial;
      py.fail('TypeError', '$name() takes at least ${i + 1} argument');
    }
    final value = args[i];
    return value is String
        ? value
        : py.fail(
            'TypeError',
            '$name() argument ${i + 1} must be str, not ${py.typeName(value)}',
          );
  }

  (int, int) bounds(_Args args) {
    int at(int i, int initial) {
      if (i >= args.length || args[i] == null) return initial;
      final value = _whole(py, args[i]);
      return (value < 0 ? value + text.length : value).clamp(0, text.length);
    }

    final from = at(1, 0);
    return (from, math.max(from, at(2, text.length)));
  }

  String strip(_Args args, bool left, bool right) {
    final signs = args.isEmpty || args.single == null
        ? null
        : arg(args, 0).split('').toSet();
    bool goes(String char) => signs?.contains(char) ?? char.trim().isEmpty;
    var from = 0, to = text.length;
    while (left && from < to && goes(text[from])) {
      from++;
    }
    while (right && to > from && goes(text[to - 1])) {
      to--;
    }
    return text.substring(from, to);
  }

  List<Object?> split(_Args args, _Named named, bool back) {
    final by = args.isNotEmpty ? args[0] : named['sep'];
    var most = _whole(py, args.length > 1 ? args[1] : named['maxsplit'] ?? -1);
    final result = <Object?>[];
    if (by == null) {
      final words = RegExp(r'\S+').allMatches(text).toList();
      if (most < 0 || words.length <= most + 1) {
        return [for (final word in words) word[0]];
      }
      if (back) {
        final first = words.length - most;
        return [
          text.substring(0, words[first - 1].end).trimLeft(),
          for (final word in words.skip(first)) word[0],
        ];
      }
      return [
        for (final word in words.take(most)) word[0],
        text.substring(words[most].start).trimRight(),
      ];
    }
    final mark = py.str(by);
    if (mark.isEmpty) py.fail('ValueError', 'empty separator');
    var rest = text;
    while (most != 0) {
      final at = back ? rest.lastIndexOf(mark) : rest.indexOf(mark);
      if (at < 0) break;
      if (back) {
        result.insert(0, rest.substring(at + mark.length));
        rest = rest.substring(0, at);
      } else {
        result.add(rest.substring(0, at));
        rest = rest.substring(at + mark.length);
      }
      most--;
    }
    back ? result.insert(0, rest) : result.add(rest);
    return result;
  }

  int find(_Args args, bool last) {
    final (from, to) = bounds(args);
    final part = text.substring(from, to);
    final at = last
        ? part.lastIndexOf(arg(args, 0))
        : part.indexOf(arg(args, 0));
    return at < 0 ? -1 : at + from;
  }

  String pad(_Args args, int Function(int room) left) {
    final room = _whole(py, args[0]) - text.length;
    if (room <= 0) return text;
    py.limits.grow(room);
    final sign = arg(args, 1, ' ');
    return '${sign * left(room)}$text${sign * (room - left(room))}';
  }

  String words(String text) => text.toLowerCase().replaceAllMapped(
    RegExp(r'\p{L}+', unicode: true),
    (e) => e[0]![0].toUpperCase() + e[0]!.substring(1),
  );

  bool ends(_Args args, bool Function(String) test) => switch (args[0]) {
    PyTuple(:final items) => items.any((e) => test(py.str(e))),
    _ => test(arg(args, 0)),
  };

  final upper = text.toUpperCase(), lower = text.toLowerCase();
  return switch (name) {
    'upper' => (_, _) => upper,
    'lower' || 'casefold' => (_, _) => lower,
    'strip' => (args, _) => strip(args, true, true),
    'lstrip' => (args, _) => strip(args, true, false),
    'rstrip' => (args, _) => strip(args, false, true),
    'split' => (args, named) => split(args, named, false),
    'rsplit' => (args, named) => split(args, named, true),
    'splitlines' => (_, _) => [
      ...(text.endsWith('\n') ? text.substring(0, text.length - 1) : text)
          .split(RegExp(r'\r\n|\n|\r')),
    ].where((_) => text.isNotEmpty).toList(),
    'join' => (args, _) {
      final parts = <String>[];
      for (final (i, item) in py.iterate(args.single).indexed) {
        if (item is! String) {
          py.fail(
            'TypeError',
            'sequence item $i: expected str instance, ${py.typeName(item)} '
                'found',
          );
        }
        parts.add(item);
      }
      final result = parts.join(text);
      py.limits.grow(result.length ~/ 8);
      return result;
    },
    'replace' => (args, _) {
      final from = arg(args, 0), to = arg(args, 1);
      var most = args.length > 2 ? _whole(py, args[2]) : -1;
      if (most < 0) {
        py.limits.grow((from.allMatches(text).length * to.length) ~/ 8);
        return text.replaceAll(from, to);
      }
      final result = StringBuffer();
      var at = 0;
      for (final match in from.allMatches(text)) {
        if (most-- == 0) break;
        result.write(text.substring(at, match.start) + to);
        at = match.end;
      }
      return '$result${text.substring(at)}';
    },
    'startswith' => (args, _) => ends(args, text.startsWith),
    'endswith' => (args, _) => ends(args, text.endsWith),
    'find' => (args, _) => find(args, false),
    'rfind' => (args, _) => find(args, true),
    'index' || 'rindex' => (args, _) {
      final at = find(args, name == 'rindex');
      return at >= 0 ? at : py.fail('ValueError', 'substring not found');
    },
    'count' => (args, _) {
      final (from, to) = bounds(args);
      final part = arg(args, 0);
      return part.isEmpty
          ? to - from + 1
          : part.allMatches(text.substring(from, to)).length;
    },
    'isdigit' || 'isnumeric' || 'isdecimal' => (_, _) => _digit.hasMatch(text),
    'isalpha' => (_, _) => _letter.hasMatch(text),
    'isalnum' => (_, _) => _letterOrDigit.hasMatch(text),
    'isspace' => (_, _) => text.isNotEmpty && text.trim().isEmpty,
    'isupper' => (_, _) => text == upper && text != lower,
    'islower' => (_, _) => text == lower && text != upper,
    'istitle' => (_, _) => text == words(text) && upper != lower,
    'isidentifier' => (_, _) => RegExp(
      r'^[\p{L}_][\p{L}\p{N}_]*$',
      unicode: true,
    ).hasMatch(text),
    'title' => (_, _) => words(text),
    'capitalize' => (_, _) => text.isEmpty ? '' : upper[0] + lower.substring(1),
    'swapcase' => (_, _) => [
      for (final char in text.split(''))
        char == char.toUpperCase() ? char.toLowerCase() : char.toUpperCase(),
    ].join(),
    'center' => (args, _) => pad(
      args,
      (room) => room ~/ 2 + (room & _whole(py, args[0]) & 1),
    ),
    'ljust' => (args, _) => pad(args, (_) => 0),
    'rjust' => (args, _) => pad(args, (room) => room),
    'zfill' => (args, _) {
      final sign = text.startsWith(RegExp('[+-]')) ? text[0] : '';
      return sign +
          text
              .substring(sign.length)
              .padLeft(
                math.min(_whole(py, args[0]), 100000) - sign.length,
                '0',
              );
    },
    'format' => (args, named) => _formatText(py, text, args, named),
    'partition' || 'rpartition' => (args, _) {
      final mark = arg(args, 0);
      final at = name == 'partition'
          ? text.indexOf(mark)
          : text.lastIndexOf(mark);
      if (at < 0) {
        return PyTuple(name == 'partition' ? [text, '', ''] : ['', '', text]);
      }
      return PyTuple([
        text.substring(0, at),
        mark,
        text.substring(at + mark.length),
      ]);
    },
    'removeprefix' =>
      (args, _) => text.startsWith(arg(args, 0))
          ? text.substring(arg(args, 0).length)
          : text,
    'removesuffix' =>
      (args, _) => text.endsWith(arg(args, 0))
          ? text.substring(0, text.length - arg(args, 0).length)
          : text,
    'translate' => (args, _) {
      final map = (args.single! as PyDict).map;
      return [
        for (final rune in text.runes)
          switch (String.fromCharCode(rune)) {
            final char when map.containsKey(char) => switch (map[char]) {
              null => '',
              final value => py.str(value),
            },
            _ when map.containsKey(rune) => switch (map[rune]) {
              null => '',
              final int code => String.fromCharCode(code),
              final value => py.str(value),
            },
            final char => char,
          },
      ].join();
    },
    'encode' => (_, _) => throw const Halt('Bytes gibt es hier nicht.'),
    _ => null,
  };
}

Object? Function(_Args, _Named)? _listMethod(
  Python py,
  List<Object?> list,
  String name,
) {
  int find(_Args args) {
    final from = args.length > 1 ? _whole(py, args[1]) : 0;
    for (var i = math.max(0, from); i < list.length; i++) {
      if (py.equal(list[i], args[0])) return i;
    }
    return -1;
  }

  if (list is _Deque) {
    switch (name) {
      case 'appendleft':
        return (args, _) {
          list._items.insert(0, args.single);
          if (list.most != null && list.length > list.most!) {
            list._items.removeLast();
          }
          return null;
        };
      case 'extendleft':
        return (args, _) {
          for (final item in [...py.iterate(args.single)]) {
            list._items.insert(0, item);
          }
          return null;
        };
      case 'popleft':
        return (_, _) => list.isEmpty
            ? py.fail('IndexError', 'pop from an empty deque')
            : list._items.removeAt(0);
      case 'rotate':
        return (args, _) {
          if (list.isEmpty) return null;
          final by = (args.isEmpty ? 1 : _whole(py, args[0])) % list.length;
          final cut = list.length - by;
          final turned = [
            ...list._items.sublist(cut),
            ...list._items.take(cut),
          ];
          list._items.setAll(0, turned);
          return null;
        };
      case 'pop':
        return (_, _) => list.isEmpty
            ? py.fail('IndexError', 'pop from an empty deque')
            : list._items.removeLast();
    }
  }
  return switch (name) {
    'append' => (args, _) {
      _count(py, 'append()', args, 1);
      py.limits.grow(4);
      list.add(args.single);
      return null;
    },
    'extend' => (args, _) {
      final items = [...py.iterate(args.single)];
      py.limits.grow(items.length);
      list.addAll(items);
      return null;
    },
    'insert' => (args, _) {
      var at = _whole(py, args[0]);
      if (at < 0) at += list.length;
      list.insert(at.clamp(0, list.length), args[1]);
      return null;
    },
    'remove' => (args, _) {
      final at = find([args.single]);
      if (at < 0) py.fail('ValueError', 'list.remove(x): x not in list');
      list.removeAt(at);
      return null;
    },
    'pop' => (args, _) {
      if (list.isEmpty) py.fail('IndexError', 'pop from empty list');
      if (args.isEmpty) return list.removeLast();
      final at = _whole(py, args.single);
      final from = at < 0 ? at + list.length : at;
      if (from < 0 || from >= list.length) {
        py.fail('IndexError', 'pop index out of range');
      }
      return list.removeAt(from);
    },
    'clear' => (_, _) {
      list.clear();
      return null;
    },
    'index' => (args, _) {
      final at = find(args);
      return at >= 0
          ? at
          : py.fail('ValueError', '${py.repr(args.first)} is not in list');
    },
    'count' => (args, _) => list.where((e) => py.equal(e, args.single)).length,
    'sort' => (_, named) {
      final sorted = _sorted(py, [...list], named);
      list
        ..clear()
        ..addAll(sorted);
      return null;
    },
    'reverse' => (_, _) {
      final turned = [...list.reversed];
      list
        ..clear()
        ..addAll(turned);
      return null;
    },
    'copy' => (_, _) {
      py.limits.grow(list.length);
      return [...list];
    },
    _ => null,
  };
}

Object? Function(_Args, _Named)? _dictMethod(
  Python py,
  PyDict dict,
  String name,
) {
  final map = dict.map;
  if (dict.counts) {
    switch (name) {
      case 'most_common':
        return (args, _) => [
          for (final e in _common(py, dict).take(
            args.isEmpty || args.single == null
                ? map.length
                : _whole(py, args.single),
          ))
            PyTuple([e.key, e.value]),
        ];
      case 'elements':
        return (_, _) => PyIter(
          map.entries
              .expand(
                (e) => Iterable.generate(_whole(py, e.value), (_) => e.key),
              )
              .iterator,
        );
      case 'total':
        return (_, _) => _sum(py, map.values, 0);
      case 'update' || 'subtract':
        return (args, _) {
          for (final MapEntry(:key, :value) in _counter(
            py,
            args.single,
          ).map.entries) {
            map[key] = py.binary(
              name == 'update' ? '+' : '-',
              map[key] ?? 0,
              value,
            );
          }
          return null;
        };
    }
  }
  return switch (name) {
    'keys' => (_, _) => PyView('dict_keys', () => py._guard(map, map.keys)),
    'values' => (_, _) => PyView(
      'dict_values',
      () => py._guard(map, map.values),
    ),
    'items' => (_, _) => PyView(
      'dict_items',
      () => py._guard(map, map.entries.map((e) => PyTuple([e.key, e.value]))),
    ),
    'get' =>
      (args, _) => map.containsKey(args[0])
          ? map[args[0]]
          : (args.length > 1 ? args[1] : null),
    'pop' => (args, _) {
      if (map.containsKey(args[0])) return map.remove(args[0]);
      if (args.length > 1) return args[1];
      throw PyError(
        PyObj(py._errors['KeyError']!)..values['args'] = PyTuple([args[0]]),
      );
    },
    'popitem' => (_, _) {
      if (map.isEmpty) {
        py.fail('KeyError', 'popitem(): dictionary is empty');
      }
      final last = map.keys.last;
      return PyTuple([last, map.remove(last)]);
    },
    'setdefault' => (args, _) => map.putIfAbsent(
      args[0],
      () => args.length > 1 ? args[1] : null,
    ),
    'update' => (args, named) {
      if (args.isNotEmpty) map.addAll({...py.toDict(args.single).map});
      map.addAll(named);
      py.limits.grow(map.length);
      return null;
    },
    'clear' => (_, _) {
      map.clear();
      return null;
    },
    'copy' =>
      (_, _) => PyDict()
        ..map.addAll(map)
        ..missing = dict.missing
        ..counts = dict.counts,
    _ => null,
  };
}

Object? Function(_Args, _Named)? _setMethod(
  Python py,
  Set<Object?> set,
  String name,
) {
  Set<Object?> other(_Args args) => _hashedSet(args.expand(py.iterate));
  void fresh(Iterable<Object?> items) {
    final all = [...items];
    set
      ..clear()
      ..addAll(all);
  }

  return switch (name) {
    'add' => (args, _) {
      py.limits.grow(1);
      set.add(args.single);
      return null;
    },
    'remove' => (args, _) {
      if (!set.remove(args.single)) {
        throw PyError(
          PyObj(py._errors['KeyError']!)
            ..values['args'] = PyTuple([args.single]),
        );
      }
      return null;
    },
    'discard' => (args, _) {
      set.remove(args.single);
      return null;
    },
    'pop' => (_, _) {
      if (set.isEmpty) py.fail('KeyError', 'pop from an empty set');
      final first = set.first;
      set.remove(first);
      return first;
    },
    'clear' => (_, _) {
      set.clear();
      return null;
    },
    'copy' => (_, _) {
      py.limits.grow(4 * set.length);
      return _hashedSet(set);
    },
    'update' => (args, _) {
      set.addAll(other(args));
      return null;
    },
    'union' => (args, _) => _hashedSet(set)..addAll(other(args)),
    'intersection' => (args, _) => _hashedSet(
      set.where((e) => args.every((a) => py.contains(a, e))),
    ),
    'difference' => (args, _) {
      final gone = other(args);
      return _hashedSet(set.where((e) => !gone.contains(e)));
    },
    'symmetric_difference' => (args, _) => py.binary('^', set, other(args)),
    'intersection_update' => (args, _) {
      final kept = other(args);
      fresh(set.where(kept.contains));
      return null;
    },
    'difference_update' => (args, _) {
      final gone = other(args);
      fresh(set.where((e) => !gone.contains(e)));
      return null;
    },
    'issubset' => (args, _) => set.every(other(args).contains),
    'issuperset' => (args, _) => other(args).every(set.contains),
    'isdisjoint' => (args, _) => !other(args).any(set.contains),
    _ => null,
  };
}

// ---------------------------------------------------------------- Modules

typedef _Module = Map<String, Object?> Function(Python py);

Map<String, Object?> _named(
  Map<String, Object? Function(_Args args, _Named named)> all,
) => {
  for (final MapEntry(:key, :value) in all.entries) key: Builtin(key, value),
};

final Map<String, _Module> _modules = {
  'math': _math,
  'random': _random,
  'collections': _collections,
  'itertools': _itertools,
  'functools': _functools,
  'dataclasses': _dataclasses,
  'statistics': _statistics,
  'string': (_) => const {
    'ascii_lowercase': 'abcdefghijklmnopqrstuvwxyz',
    'ascii_uppercase': 'ABCDEFGHIJKLMNOPQRSTUVWXYZ',
    'ascii_letters': 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ',
    'digits': '0123456789',
    'hexdigits': '0123456789abcdefABCDEF',
    'punctuation': r'''!"#$%&'()*+,-./:;<=>?@[\]^_`{|}~''',
  },
  'time': (_) {
    final clock = Stopwatch()..start();
    double now() => clock.elapsedMicroseconds / 1e6;
    return _named({
      'time': (_, _) => DateTime.now().microsecondsSinceEpoch / 1e6,
      'perf_counter': (_, _) => now(),
      'monotonic': (_, _) => now(),
      'process_time': (_, _) => now(),
      'sleep': (_, _) => null,
    });
  },
  'typing': (py) => {
    for (final name in [
      'List', 'Dict', 'Set', 'Tuple', 'Optional', 'Union', 'Any', //
      'Callable', 'Iterable', 'Iterator', 'Generator', 'Sequence',
      'Mapping', 'Self', 'Literal', 'Final', 'ClassVar',
    ])
      name: py.object,
    'NamedTuple': py.object,
    'TypeVar': Builtin('TypeVar', (_, _) => py.object),
  },
  'abc': (py) => {
    'ABC': py.object,
    'abstractmethod': Builtin('abstractmethod', (args, _) => args.single),
  },
  'operator': (py) => {
    for (final (name, op) in [
      ('add', '+'), ('sub', '-'), ('mul', '*'), ('truediv', '/'), //
      ('floordiv', '//'), ('mod', '%'), ('pow', '**'), ('xor', '^'),
      ('and_', '&'), ('or_', '|'),
    ])
      name: Builtin(name, (args, _) => py.binary(op, args[0], args[1])),
    'itemgetter': Builtin(
      'itemgetter',
      (keys, _) => Builtin(
        'itemgetter',
        (args, _) => keys.length == 1
            ? py.item(args.single, keys.single)
            : PyTuple([for (final key in keys) py.item(args.single, key)]),
      ),
    ),
    'attrgetter': Builtin(
      'attrgetter',
      (names, _) => Builtin(
        'attrgetter',
        (args, _) => py.attribute(args.single, py.str(names.single)),
      ),
    ),
  },
};

Map<String, Object?> _math(Python py) {
  double Function(_Args) one(double Function(double x) run) => (args) {
    _count(py, 'function', args, 1);
    final x = py._double(args.single), result = run(x);
    if (result.isNaN && !x.isNaN) py.fail('ValueError', 'math domain error');
    if (result.isInfinite && x.isFinite) {
      py.fail('OverflowError', 'math range error');
    }
    return result;
  };
  BigInt whole(Object? value) => Python._isWhole(value)
      ? _big(value)
      : py.fail(
          'TypeError',
          "'${py.typeName(value)}' object cannot be interpreted as an integer",
        );
  BigInt factorial(int n) {
    if (n < 0) {
      py.fail('ValueError', 'factorial() not defined for negative values');
    }
    if (n > 5000) throw const Halt('Diese Zahl ist zu groß.');
    var result = BigInt.one;
    for (var i = 2; i <= n; i++) {
      result *= BigInt.from(i);
    }
    return result;
  }

  Object? toWhole(_Args args, double Function(double) run) =>
      args.single is double
      ? _toInt(py, [run(args.single! as double)])
      : _norm(whole(args.single));
  double log(_Args args, double base) {
    final value = args.single;
    if (value is BigInt && value > BigInt.zero) {
      // Too large for a fraction, but its logarithm is not.
      final shift = value.bitLength - 60;
      return (math.log((value >> shift).toDouble()) + shift * math.ln2) /
          (base == 0 ? 1 : math.log(base));
    }
    final x = py._double(value);
    if (x <= 0) py.fail('ValueError', 'math domain error');
    if (base == 0) return math.log(x);
    final result = math.log(x) / math.log(base), near = result.roundToDouble();
    // 1000 is exactly 10 to the power of 3.
    return (result - near).abs() < 1e-9 && math.pow(base, near) == x
        ? near
        : result;
  }

  final simple = <String, double Function(double)>{
    'sqrt': math.sqrt,
    'sin': math.sin,
    'cos': math.cos,
    'tan': math.tan,
    'asin': math.asin,
    'acos': math.acos,
    'atan': math.atan,
    'exp': math.exp,
    'sinh': (x) => (math.exp(x) - math.exp(-x)) / 2,
    'cosh': (x) => (math.exp(x) + math.exp(-x)) / 2,
    'tanh': (x) => x > 20
        ? 1
        : x < -20
        ? -1
        : (math.exp(2 * x) - 1) / (math.exp(2 * x) + 1),
    'degrees': (x) => x * (180 / math.pi),
    'radians': (x) => x * (math.pi / 180),
    'fabs': (x) => x.abs(),
    'cbrt': (x) =>
        x < 0 ? -math.pow(-x, 1 / 3).toDouble() : math.pow(x, 1 / 3).toDouble(),
  };
  return {
    'pi': math.pi,
    'e': math.e,
    'tau': 2 * math.pi,
    'inf': double.infinity,
    'nan': double.nan,
    ..._named({
      for (final MapEntry(:key, :value) in simple.entries)
        key: (args, _) => one(value)(args),
      'floor': (args, _) => toWhole(args, (x) => x.floorToDouble()),
      'ceil': (args, _) => toWhole(args, (x) => x.ceilToDouble()),
      'trunc': (args, _) => toWhole(args, (x) => x.truncateToDouble()),
      'log': (args, _) {
        if (args.length < 2) return log(args, 0);
        return log([args[0]], 0) / log([args[1]], 0);
      },
      'log2': (args, _) => log(args, 2),
      'log10': (args, _) => log(args, 10),
      'pow': (args, _) =>
          py.binary('**', py._double(args[0]), py._double(args[1])),
      'atan2': (args, _) =>
          math.atan2(py._double(args[0]), py._double(args[1])),
      'hypot': (args, _) => math.sqrt(
        args.fold(0.0, (sum, e) => sum + py._double(e) * py._double(e)),
      ),
      'dist': (args, _) {
        final a = [...py.iterate(args[0])], b = [...py.iterate(args[1])];
        var sum = 0.0;
        for (var i = 0; i < a.length; i++) {
          final off = py._double(a[i]) - py._double(b[i]);
          sum += off * off;
        }
        return math.sqrt(sum);
      },
      'fmod': (args, _) => py._double(args[0]).remainder(py._double(args[1])),
      'copysign': (args, _) {
        final size = py._double(args[0]).abs();
        return py._double(args[1]).isNegative ? -size : size;
      },
      'gcd': (args, _) =>
          _norm(args.fold(BigInt.zero, (a, b) => a.gcd(whole(b)))),
      'lcm': (args, _) => _norm(
        args.fold(BigInt.one, (a, b) {
          final other = whole(b);
          if (a == BigInt.zero || other == BigInt.zero) return BigInt.zero;
          return (a * other).abs() ~/ a.gcd(other);
        }),
      ),
      'isqrt': (args, _) {
        final n = whole(args.single);
        if (n.isNegative) {
          py.fail('ValueError', 'isqrt() argument must be nonnegative');
        }
        if (n == BigInt.zero) return 0;
        var x = BigInt.one << ((n.bitLength + 1) ~/ 2);
        while (true) {
          final y = (x + n ~/ x) >> 1;
          if (y >= x) return _norm(x);
          x = y;
        }
      },
      'factorial': (args, _) => _norm(factorial(_whole(py, args.single))),
      'comb': (args, _) {
        final n = _whole(py, args[0]), k = _whole(py, args[1]);
        if (k > n) return 0;
        return _norm(factorial(n) ~/ (factorial(k) * factorial(n - k)));
      },
      'perm': (args, _) {
        final n = _whole(py, args[0]);
        final k = args.length > 1 ? _whole(py, args[1]) : n;
        return k > n ? 0 : _norm(factorial(n) ~/ factorial(n - k));
      },
      'prod': (args, named) => py
          .iterate(args.single)
          .fold(named['start'] ?? 1, (a, b) => py.binary('*', a, b)),
      'fsum': (args, _) => _sum(py, py.iterate(args.single), 0.0),
      'isnan': (args, _) => py._double(args.single).isNaN,
      'isinf': (args, _) => py._double(args.single).isInfinite,
      'isfinite': (args, _) => py._double(args.single).isFinite,
      'isclose': (args, named) {
        final a = py._double(args[0]), b = py._double(args[1]);
        final near = py._double(named['rel_tol'] ?? 1e-9);
        return a == b ||
            (a - b).abs() <=
                math.max(
                  near * math.max(a.abs(), b.abs()),
                  py._double(named['abs_tol'] ?? 0.0),
                );
      },
    }),
  };
}

Map<String, Object?> _random(Python py) {
  int below(int count) {
    if (count <= 0) py.fail('ValueError', 'empty range for randrange()');
    return count <= 1 << 32
        ? py.dice.nextInt(count)
        : (py.dice.nextDouble() * count).floor();
  }

  Object? choice(List<Object?> items) => items.isEmpty
      ? py.fail('IndexError', 'Cannot choose from an empty sequence')
      : items[below(items.length)];
  return _named({
    'random': (_, _) => py.dice.nextDouble(),
    'randint': (args, _) {
      final from = _whole(py, args[0]), to = _whole(py, args[1]);
      return from + below(to - from + 1);
    },
    'randrange': (args, _) {
      final range = py.call(py.builtins['range'], args)! as PyRange;
      return range.start + below(range.length) * range.step;
    },
    'uniform': (args, _) {
      final from = py._double(args[0]), to = py._double(args[1]);
      return from + (to - from) * py.dice.nextDouble();
    },
    'gauss': (args, _) {
      final mean = args.isEmpty ? 0.0 : py._double(args[0]);
      final spread = args.length < 2 ? 1.0 : py._double(args[1]);
      return mean +
          spread *
              math.sqrt(-2 * math.log(1 - py.dice.nextDouble())) *
              math.cos(2 * math.pi * py.dice.nextDouble());
    },
    'choice': (args, _) => choice([...py.iterate(args.single)]),
    'choices': (args, named) {
      final items = [...py.iterate(args.first)];
      return [
        for (var i = 0; i < math.min(100000, _whole(py, named['k'] ?? 1)); i++)
          choice(items),
      ];
    },
    'sample': (args, named) {
      final items = [...py.iterate(args.first)]..shuffle(py.dice);
      final count = _whole(py, args.length > 1 ? args[1] : named['k']);
      if (count > items.length || count < 0) {
        py.fail('ValueError', 'Sample larger than population or is negative');
      }
      return items.sublist(0, count);
    },
    'shuffle': (args, _) {
      (args.single! as List<Object?>).shuffle(py.dice);
      return null;
    },
    'seed': (args, _) {
      py.dice = args.isEmpty || args.single == null
          ? py.random
          : math.Random(_hash(args.single));
      return null;
    },
  });
}

Map<String, Object?> _collections(Python py) => _named({
  'Counter': (args, _) => _counter(py, args.firstOrNull),
  'defaultdict': (args, _) {
    final make = args.firstOrNull;
    final result = PyDict()
      ..missing = make == null ? null : () => py.call(make, const []);
    if (args.length > 1) result.map.addAll(py.toDict(args[1]).map);
    return result;
  },
  'OrderedDict': (args, _) {
    final result = PyDict();
    if (args.isNotEmpty) result.map.addAll(py.toDict(args.first).map);
    return result;
  },
  'deque': (args, named) {
    final most = args.length > 1 ? args[1] : named['maxlen'];
    final result = _Deque([], most == null ? null : _whole(py, most));
    if (args.isNotEmpty) result.addAll(py.iterate(args.first));
    return result;
  },
  'namedtuple': (args, _) {
    final name = py.str(args[0]);
    final fields = switch (args[1]) {
      final String text => text.split(RegExp(r'[\s,]+')),
      final value => [for (final e in py.iterate(value)) py.str(e)],
    }.where((e) => e.isNotEmpty).toList();
    return _record(py, PyClass(name, [py.object], {}), fields, const {}, true);
  },
});

/// Gives [type] what `dataclass` and `namedtuple` give.
PyClass _record(
  Python py,
  PyClass type,
  List<String> fields,
  _Named options, [
  bool tuple = false,
]) {
  List<Object?> all(Object? self) => [
    for (final field in fields) (self! as PyObj).values[field],
  ];
  // A plain function would be bound by its class, this has to be done here.
  PyFunc own(String name, Object? Function(_Args args, _Named named) run) =>
      PyFunc(
        name,
        [
          _Param('self', null, 0),
          _Param('args', null, 1),
          _Param('named', null, 2),
        ],
        const [null, null, null],
        (env) => run([
          env.vars['self'],
          ...(env.vars['args']! as PyTuple).items,
        ], (env.vars['named']! as PyDict).map.map((k, v) => MapEntry('$k', v))),
        Env(py, null),
        const {},
      );
  final initial = {for (final field in fields) field: ?type.find(field)};
  void add(String name, Object? value) {
    if (!type.values.containsKey(name)) type.values[name] = value;
  }

  add(
    '__init__',
    own('__init__', (args, named) {
      final self = args.first! as PyObj;
      if (args.length - 1 > fields.length) {
        py.fail(
          'TypeError',
          '${type.name}.__init__() takes ${fields.length + 1} positional '
              'arguments but ${args.length} were given',
        );
      }
      final missing = <String>[];
      for (final (i, field) in fields.indexed) {
        if (i + 1 < args.length) {
          self.values[field] = args[i + 1];
        } else if (named.containsKey(field)) {
          self.values[field] = named[field];
        } else if (initial.containsKey(field)) {
          final value = initial[field];
          self.values[field] = value is _Factory
              ? py.call(value.make, const [])
              : identical(value, _none)
              ? null
              : value;
        } else {
          missing.add("'$field'");
        }
      }
      if (missing.isNotEmpty) {
        py.fail(
          'TypeError',
          '${type.name}.__init__() missing ${missing.length} required '
              'positional argument${missing.length == 1 ? '' : 's'}: '
              '${missing.join(' and ')}',
        );
      }
      for (final name in named.keys) {
        if (!fields.contains(name)) {
          py.fail(
            'TypeError',
            '${type.name}.__init__() got an unexpected keyword argument '
                "'$name'",
          );
        }
      }
      if (type.find('__post_init__') != null) py.invoke(self, '__post_init__');
      return null;
    }),
  );
  add(
    '__repr__',
    own('__repr__', (args, _) {
      final values = all(args.single);
      return '${type.name}(${[for (final (i, field) in fields.indexed) '$field=${py.repr(values[i])}'].join(', ')})';
    }),
  );
  bool same(Object? other) => other is PyObj && identical(other.type, type);
  add(
    '__eq__',
    own(
      '__eq__',
      (args, _) =>
          same(args[1]) &&
          py.equal(PyTuple(all(args[0])), PyTuple(all(args[1]))),
    ),
  );
  if (tuple || py.truth(options['frozen'] ?? false)) {
    add('__frozen__', true);
    add(
      '__hash__',
      own('__hash__', (args, _) => _hash(PyTuple(all(args.single)))),
    );
  }
  if (tuple || py.truth(options['order'] ?? false)) {
    for (final MapEntry(key: op, value: name) in Python._names.entries) {
      add(
        name,
        own(
          name,
          (args, _) =>
              py.compare(op, PyTuple(all(args[0])), PyTuple(all(args[1]))),
        ),
      );
    }
  }
  if (tuple) {
    add(
      '__iter__',
      own('__iter__', (args, _) => PyIter(all(args.single).iterator)),
    );
    add('__len__', own('__len__', (_, _) => fields.length));
    add(
      '__getitem__',
      own('__getitem__', (args, _) => py.item(PyTuple(all(args[0])), args[1])),
    );
    add(
      '_asdict',
      own('_asdict', (args, _) {
        final values = all(args.single);
        return PyDict()
          ..map.addAll({
            for (final (i, field) in fields.indexed) field: values[i],
          });
      }),
    );
    add('_fields', PyTuple([...fields]));
    add(
      '_replace',
      own('_replace', (args, named) {
        final copy = PyObj(type)
          ..values.addAll((args.first! as PyObj).values)
          ..values.addAll(named);
        return copy;
      }),
    );
  }
  return type;
}

class _Factory(final Object? make);

Map<String, Object?> _dataclasses(Python py) => _named({
  'dataclass': (args, named) {
    Object? build(Object? value) {
      final type = value! as PyClass;
      final fields = <String>[];
      for (final part in type.order.reversed) {
        if (part.values['__fields__'] case PyTuple(:final items)) {
          fields.addAll(items.cast<String>().where((e) => !fields.contains(e)));
        }
      }
      return _record(py, type, fields, named);
    }

    return args.isEmpty
        ? Builtin('dataclass', (args, _) => build(args.single))
        : build(args.single);
  },
  'field': (_, named) => named.containsKey('default_factory')
      ? _Factory(named['default_factory'])
      : named['default'],
});

Map<String, Object?> _statistics(Python py) {
  List<double> read(_Args args) {
    final values = [for (final e in py.iterate(args.first)) py._double(e)];
    if (values.isEmpty) {
      throw const Halt('Statistik braucht mindestens einen Wert.');
    }
    return values;
  }

  Object? mean(_Args args) {
    final items = [...py.iterate(args.first)];
    if (items.isEmpty) {
      throw const Halt('Statistik braucht mindestens einen Wert.');
    }
    final sum = _sum(py, items, 0);
    final result = py.binary('/', sum, items.length);
    // Whole numbers with a whole mean stay whole.
    return items.every(Python._isWhole) &&
            result is double &&
            result == result.truncateToDouble()
        ? _toInt(py, [result])
        : result;
  }

  double spread(_Args args, int less) {
    final values = read(args);
    if (values.length <= less) {
      throw const Halt('Die Streuung braucht mindestens zwei Werte.');
    }
    final middle = values.reduce((a, b) => a + b) / values.length;
    return values.fold(0.0, (sum, e) => sum + (e - middle) * (e - middle)) /
        (values.length - less);
  }

  return _named({
    'mean': (args, _) => mean(args),
    'fmean': (args, _) => py._double(mean(args)),
    'median': (args, _) {
      final items = _sorted(py, py.iterate(args.first));
      final half = items.length ~/ 2;
      if (items.isEmpty) {
        throw const Halt('Statistik braucht mindestens einen Wert.');
      }
      return items.length.isOdd
          ? items[half]
          : py.binary('/', py.binary('+', items[half - 1], items[half]), 2);
    },
    'mode': (args, _) => _common(py, _counter(py, args.first)).first.key,
    'stdev': (args, _) => math.sqrt(spread(args, 1)),
    'pstdev': (args, _) => math.sqrt(spread(args, 0)),
    'variance': (args, _) => spread(args, 1),
    'pvariance': (args, _) => spread(args, 0),
  });
}

Map<String, Object?> _itertools(Python py) {
  Iterable<List<Object?>> choose(
    List<Object?> items,
    int count,
    bool Function(List<int> used, int next) allowed, [
    List<int> used = const [],
  ]) sync* {
    if (used.length == count) {
      yield [for (final i in used) items[i]];
      return;
    }
    for (var i = 0; i < items.length; i++) {
      if (allowed(used, i)) yield* choose(items, count, allowed, [...used, i]);
    }
  }

  PyIter tuples(Iterable<List<Object?>> all) =>
      PyIter(all.map(PyTuple.new).iterator);
  Iterable<List<Object?>> product(List<List<Object?>> all) sync* {
    if (all.isEmpty) {
      yield const [];
      return;
    }
    for (final item in all.first) {
      for (final rest in product(all.sublist(1))) {
        yield [item, ...rest];
      }
    }
  }

  return {
    ..._named({
      'product': (args, named) {
        final all = [
          for (final arg in args) [...py.iterate(arg)],
        ];
        final times = _whole(py, named['repeat'] ?? 1);
        return tuples(product([for (var i = 0; i < times; i++) ...all]));
      },
      'permutations': (args, _) {
        final items = [...py.iterate(args.first)];
        final count = args.length > 1 ? _whole(py, args[1]) : items.length;
        return tuples(choose(items, count, (used, i) => !used.contains(i)));
      },
      'combinations': (args, _) => tuples(
        choose(
          [...py.iterate(args.first)],
          _whole(py, args[1]),
          (used, i) => used.isEmpty || i > used.last,
        ),
      ),
      'combinations_with_replacement': (args, _) => tuples(
        choose(
          [...py.iterate(args.first)],
          _whole(py, args[1]),
          (used, i) => used.isEmpty || i >= used.last,
        ),
      ),
      'chain': (args, _) => PyIter(args.expand(py.iterate).iterator),
      'count': (args, named) {
        Iterable<Object?> run() sync* {
          Object? at = args.isEmpty ? named['start'] ?? 0 : args[0];
          final step = args.length > 1 ? args[1] : named['step'] ?? 1;
          while (true) {
            yield at;
            at = py.binary('+', at, step);
          }
        }

        return PyIter(run().iterator);
      },
      'cycle': (args, _) {
        Iterable<Object?> run() sync* {
          final items = [...py.iterate(args.single)];
          while (items.isNotEmpty) {
            yield* items;
          }
        }

        return PyIter(run().iterator);
      },
      'repeat': (args, _) {
        Iterable<Object?> run() sync* {
          final most = args.length > 1 ? _whole(py, args[1]) : null;
          for (var i = 0; most == null || i < most; i++) {
            yield args.first;
          }
        }

        return PyIter(run().iterator);
      },
      'accumulate': (args, _) {
        Iterable<Object?> run() sync* {
          Object? total;
          var first = true;
          for (final item in py.iterate(args.first)) {
            total = first
                ? item
                : args.length > 1
                ? py.call(args[1], [total, item])
                : py.binary('+', total, item);
            first = false;
            yield total;
          }
        }

        return PyIter(run().iterator);
      },
      'islice': (args, _) {
        final (start, stop) = args.length == 2
            ? (0, args[1])
            : (_whole(py, args[1] ?? 0), args[2]);
        final step = args.length > 3 ? _whole(py, args[3] ?? 1) : 1;
        Iterable<Object?> run() sync* {
          final most = stop == null ? null : _whole(py, stop);
          if (most != null && most <= start) return;
          final from = args[0];
          final iterator = from is PyIter
              ? from.iterator
              : py.iterate(from).iterator;
          for (var i = 0; most == null || i < most; i++) {
            if (!iterator.moveNext()) return;
            if (i >= start && (i - start) % step == 0) yield iterator.current;
          }
        }

        return PyIter(run().iterator);
      },
      'takewhile': (args, _) => PyIter(
        py
            .iterate(args[1])
            .takeWhile((e) => py.truth(py.call(args[0], [e])))
            .iterator,
      ),
      'dropwhile': (args, _) => PyIter(
        py
            .iterate(args[1])
            .skipWhile((e) => py.truth(py.call(args[0], [e])))
            .iterator,
      ),
      'groupby': (args, named) {
        final key = args.length > 1 ? args[1] : named['key'];
        Iterable<Object?> run() sync* {
          Object? at;
          List<Object?>? group;
          for (final item in py.iterate(args.first)) {
            final now = key == null ? item : py.call(key, [item]);
            if (group != null && py.equal(at, now)) {
              group.add(item);
              continue;
            }
            if (group != null) yield PyTuple([at, group]);
            at = now;
            group = [item];
          }
          if (group != null) yield PyTuple([at, group]);
        }

        return PyIter(run().iterator);
      },
      'pairwise': (args, _) {
        final items = [...py.iterate(args.single)];
        return tuples([
          for (var i = 1; i < items.length; i++) [items[i - 1], items[i]],
        ]);
      },
      'zip_longest': (args, named) {
        final all = [
          for (final arg in args) [...py.iterate(arg)],
        ];
        final most = all.fold(0, (a, b) => math.max(a, b.length));
        return tuples([
          for (var i = 0; i < most; i++)
            [
              for (final items in all)
                i < items.length ? items[i] : named['fillvalue'],
            ],
        ]);
      },
    }),
  };
}

Map<String, Object?> _functools(Python py) {
  Object? cached(Object? function) {
    final known = _hashed();
    return Builtin('cache', (args, named) {
      final key = PyTuple([
        ...args,
        for (final e in named.entries) PyTuple([e.key, e.value]),
      ]);
      if (known.containsKey(key)) return known[key];
      py.limits.grow(1);
      return known[key] = py.call(function, args, named);
    });
  }

  return _named({
    'reduce': (args, _) {
      final items = py.iterate(args[1]).toList();
      if (items.isEmpty && args.length < 3) {
        py.fail(
          'TypeError',
          'reduce() of empty iterable with no initial value',
        );
      }
      return args.length > 2
          ? items.fold(args[2], (a, b) => py.call(args[0], [a, b]))
          : items.reduce((a, b) => py.call(args[0], [a, b]));
    },
    'cache': (args, _) => cached(args.single),
    'lru_cache': (args, _) => args.firstOrNull is PyFunc
        ? cached(args.first)
        : Builtin('lru_cache', (args, _) => cached(args.single)),
    'partial': (args, named) => Builtin(
      'partial',
      (more, others) => py.call(
        args.first,
        [...args.skip(1), ...more],
        {...named, ...others},
      ),
    ),
    'wraps': (_, _) => Builtin('wraps', (args, _) => args.single),
    'total_ordering': (args, _) => args.single,
  });
}

part of 'javascript.dart';

Object? _at(List<Object?> args, int index) =>
    index < args.length ? args[index] : null;

void _library(Js js) {
  JsFunc native(String name, int length, Native run) =>
      JsFunc(js.functionProto, name, length, run);
  void add(JsObj object, Map<Object, (int, Native)> methods) {
    for (final MapEntry(:key, value: (length, run)) in methods.entries) {
      final name = key is JsSymbol ? '[${key.name}]' : key as String;
      object.props[key] = native(name, length, run);
      (object.hidden ??= {}).add(key);
    }
  }

  /// A built-in type. [make] runs with `new`, [run] without it.
  JsFunc type(
    String name,
    JsObj proto, {
    Object? Function(List<Object?> args, JsFunc target)? make,
    Native? run,
    int length = 1,
  }) {
    final result =
        JsFunc(
            js.functionProto,
            name,
            length,
            run ??
                (_, _) =>
                    js.fail('TypeError', "Constructor $name requires 'new'"),
          )
          ..make = make
          ..makes = make != null
          ..props['prototype'] = proto
          ..hidden = {'prototype'};
    proto.props['constructor'] = result;
    (proto.hidden ??= {}).add('constructor');
    return js.globals[name] = result;
  }

  JsObj protoOf(JsFunc target, JsObj initial) =>
      switch (js.get(target, 'prototype')) {
        final JsObj proto => proto,
        _ => initial,
      };
  JsIter iter(Iterable<Object?> items) => JsIter(js.iterProto, items.iterator);
  JsArray pair(Object? a, Object? b) => js.array([a, b]);

  add(js.iterProto, {
    'next': (
      0,
      (self, _) {
        final iterator = (self! as JsIter).iterator;
        final more = iterator.moveNext();
        return js.object()
          ..props['value'] = more ? iterator.current : null
          ..props['done'] = !more;
      },
    ),
    Js.iterator: (0, (self, _) => self),
    'toArray': (0, (self, _) => js.array([...js.iterate(self)])),
  });

  // ---------------------------------------------------------------- Object

  final object = type(
    'Object',
    js.objectProto,
    make: (args, target) => switch (_at(args, 0)) {
      final JsObj value => value,
      _ => JsObj(protoOf(target, js.objectProto)),
    },
    run: (_, args) => _at(args, 0) is JsObj ? args[0] : js.object(),
  );
  JsObj needed(Object? value) => value is JsObj
      ? value
      : js.fail('TypeError', 'Cannot convert undefined or null to object');
  void lock(Object? value, int how) {
    if (value is JsObj && value.locked < how) value.locked = how;
  }

  void define(JsObj object, Object? at, Object? how) {
    final key = js.key(at);
    if (how is! JsObj) {
      js.fail(
        'TypeError',
        'Property description must be an object: ${js.str(how)}',
      );
    }
    final getter = js.get(how, 'get'), setter = js.get(how, 'set');
    object.props[key] = getter is JsFunc || setter is JsFunc
        ? _Accessor(getter as JsFunc?, setter as JsFunc?)
        : js.get(how, 'value');
    if (!js.truth(js.get(how, 'enumerable'))) (object.hidden ??= {}).add(key);
  }

  Object? some(Object? value) => value == null || value == jsNull
      ? js.fail('TypeError', 'Cannot convert undefined or null to object')
      : value;
  add(object, {
    'keys': (1, (_, args) => js.array([...js.keys(some(_at(args, 0)))])),
    'values': (
      1,
      (_, args) => js.array([
        for (final key in js.keys(some(_at(args, 0)))) js.get(args[0], key),
      ]),
    ),
    'entries': (
      1,
      (_, args) => js.array([
        for (final key in js.keys(some(_at(args, 0))))
          pair(key, js.get(args[0], key)),
      ]),
    ),
    'assign': (
      2,
      (_, args) {
        for (final from in args.skip(1)) {
          for (final key in js.keys(from)) {
            js.set(args[0], key, js.get(from, key));
          }
        }
        return args[0];
      },
    ),
    'fromEntries': (
      1,
      (_, args) {
        final result = js.object();
        for (final entry in js.iterate(_at(args, 0))) {
          result.props[js.key(js.get(entry, 0.0))] = js.get(entry, 1.0);
        }
        return result;
      },
    ),
    'freeze': (
      1,
      (_, args) {
        lock(_at(args, 0), 3);
        return _at(args, 0);
      },
    ),
    'seal': (
      1,
      (_, args) {
        lock(_at(args, 0), 2);
        return _at(args, 0);
      },
    ),
    'preventExtensions': (
      1,
      (_, args) {
        lock(_at(args, 0), 1);
        return _at(args, 0);
      },
    ),
    'isFrozen': (
      1,
      (_, args) => switch (_at(args, 0)) {
        JsObj(:final locked) => locked == 3,
        _ => true,
      },
    ),
    'isSealed': (
      1,
      (_, args) => switch (_at(args, 0)) {
        JsObj(:final locked) => locked >= 2,
        _ => true,
      },
    ),
    'create': (
      2,
      (_, args) {
        final result = JsObj(args[0] is JsObj ? args[0]! as JsObj : null);
        if (_at(args, 1) case final JsObj parts) {
          for (final key in js.keys(parts)) {
            define(result, key, js.get(parts, key));
          }
        }
        return result;
      },
    ),
    'getPrototypeOf': (1, (_, args) => js._protoOf(_at(args, 0)) ?? jsNull),
    'setPrototypeOf': (
      2,
      (_, args) {
        needed(args[0]).proto = switch (args[1]) {
          final JsObj proto => proto,
          _ => null,
        };
        return args[0];
      },
    ),
    'getOwnPropertyNames': (
      1,
      (_, args) {
        final value = needed(_at(args, 0));
        return js.array([
          ...js.keys(value),
          for (final key in value.props.keys)
            if (key is String && value.hidden?.contains(key) == true) key,
          if (value is JsArray) 'length',
        ]);
      },
    ),
    'defineProperty': (
      3,
      (_, args) {
        define(needed(args[0]), args[1], args[2]);
        return args[0];
      },
    ),
    'is': (
      2,
      (_, args) {
        final a = _at(args, 0), b = _at(args, 1);
        if (a is double && b is double) {
          return a.isNaN && b.isNaN || a == b && a.isNegative == b.isNegative;
        }
        return Js.same(a, b);
      },
    ),
    'hasOwn': (2, (_, args) => js.hasOwn(args[0], js.key(args[1]))),
    'groupBy': (
      2,
      (_, args) {
        final result = JsObj(null);
        for (final (i, item) in js.iterate(args[0]).indexed) {
          final key = js.key(js.call(args[1], null, [item, i.toDouble()]));
          (result.props[key] ??= js.array([]) as Object?);
          (result.props[key]! as JsArray).items.add(item);
        }
        return result;
      },
    ),
  });
  add(js.objectProto, {
    'hasOwnProperty': (1, (self, args) => js.hasOwn(self, js.key(args[0]))),
    'isPrototypeOf': (
      1,
      (self, args) {
        for (var at = js._protoOf(args[0]); at != null; at = at.proto) {
          if (identical(at, self)) return true;
        }
        return false;
      },
    ),
    'propertyIsEnumerable': (
      1,
      (self, args) => js.keys(self).contains(js.str(args[0])),
    ),
    'valueOf': (0, (self, _) => self),
    'toLocaleString': (0, (self, _) => js.str(self)),
    'toString': (
      0,
      (self, _) {
        final own = self is JsObj ? js.find(self, Js.tag, self) : null;
        return '[object ${own is String ? own : switch (self) {
                null => 'Undefined',
                _Null() => 'Null',
                JsArray() => 'Array',
                JsFunc() => 'Function',
                JsDate() => 'Date',
                JsRegex() => 'RegExp',
                final JsObj value when js.isError(value) => 'Error',
                double() => 'Number',
                String() => 'String',
                bool() => 'Boolean',
                _ => 'Object',
              }}]';
      },
    ),
  });

  // -------------------------------------------------------------- Function

  js.functionProto.hidden = {'constructor'};
  add(js.functionProto, {
    'call': (
      1,
      (self, args) =>
          js.call(self, _at(args, 0), args.isEmpty ? args : args.sublist(1)),
    ),
    'apply': (
      2,
      (self, args) => js.call(self, _at(args, 0), [
        if (_at(args, 1) case final list? when list != jsNull)
          ...js.iterate(list),
      ]),
    ),
    'bind': (
      1,
      (self, args) {
        final function = self! as JsFunc;
        final own = _at(args, 0), first = args.skip(1).toList();
        return native(
            'bound ${function.name}',
            math.max(0, function.length - first.length),
            (_, more) => js.call(function, own, [...first, ...more]),
          )
          ..makes = function.makes
          ..make = function.makes
              ? (more, _) =>
                    js.construct(function, [...first, ...more], function)
              : null
          ..props['prototype'] = function.props['prototype']
          ..hidden = {'prototype'};
      },
    ),
    'toString': (0, (self, _) => 'function ${(self! as JsFunc).name}() { … }'),
  });

  // ---------------------------------------------------------------- Errors

  add(js.errorProto, {
    'toString': (0, (self, _) => js.errorText(self! as JsObj)),
  });
  for (final name in [
    'Error', 'TypeError', 'RangeError', 'SyntaxError', 'ReferenceError', //
    'EvalError', 'URIError',
  ]) {
    final proto = name == 'Error' ? js.errorProto : JsObj(js.errorProto);
    proto
      ..props['name'] = name
      ..props['message'] = '';
    (proto.hidden ??= {}).addAll(const ['name', 'message']);
    JsObj make(List<Object?> args, JsFunc target) {
      final result = JsObj(protoOf(target, proto))
        ..hidden = {'message', 'stack', 'cause'};
      if (_at(args, 0) case final message?) {
        result.props['message'] = js.str(message);
      }
      if (_at(args, 1) case final JsObj more when js.hasOwn(more, 'cause')) {
        result.props['cause'] = js.get(more, 'cause');
      }
      result.props['stack'] =
          '${js.errorText(result)}\n    at Zeile ${js.line}';
      return result;
    }

    late final JsFunc made;
    made = type(name, proto, make: make, run: (_, args) => make(args, made));
    js.errors[name] = made;
    if (name != 'Error') made.proto = js.errors['Error'];
  }
  add(js.errors['Error']!, {'captureStackTrace': (1, (_, _) => null)});

  // --------------------------------------------------------------- Symbols

  final symbols = type(
    'Symbol',
    js.symbolProto,
    run: (_, args) =>
        JsSymbol(_at(args, 0) == null ? null : js.str(args.first)),
  );
  symbols.props
    ..['iterator'] = Js.iterator
    ..['toPrimitive'] = Js.toPrimitive
    ..['toStringTag'] = Js.tag;
  final known = <String, JsSymbol>{};
  add(symbols, {
    'for': (
      1,
      (_, args) {
        final name = js.str(_at(args, 0));
        return known[name] ??= JsSymbol(name);
      },
    ),
  });
  add(js.symbolProto, {
    'toString': (0, (self, _) => 'Symbol(${(self! as JsSymbol).name ?? ''})'),
  });
  js.symbolProto.props['description'] = _Accessor(
    native('description', 0, (self, _) => (self! as JsSymbol).name),
    null,
  );

  // ------------------------------------------------------- Numbers, truths

  Object? plain(Object? self) => self is JsBox ? self.value : self;
  double numberOf(List<Object?> args) {
    if (args.isEmpty) return 0;
    final value = js.primitive(args[0], 'number');
    return value is BigInt ? value.toDouble() : js.number(value);
  }

  final numbers = type(
    'Number',
    js.numberProto,
    make: (args, target) =>
        JsBox(protoOf(target, js.numberProto), numberOf(args)),
    run: (_, args) => numberOf(args),
  );
  type(
    'Boolean',
    js.booleanProto,
    make: (args, target) =>
        JsBox(protoOf(target, js.booleanProto), js.truth(_at(args, 0))),
    run: (_, args) => js.truth(_at(args, 0)),
  );
  add(js.booleanProto, {
    'toString': (0, (self, _) => '${plain(self)}'),
    'valueOf': (0, (self, _) => plain(self)),
  });
  bool isWhole(Object? value) =>
      value is double && value.isFinite && value == value.truncateToDouble();
  numbers.props.addAll({
    'MAX_SAFE_INTEGER': 9007199254740991.0,
    'MIN_SAFE_INTEGER': -9007199254740991.0,
    'MAX_VALUE': double.maxFinite,
    'MIN_VALUE': double.minPositive,
    'EPSILON': math.pow(2.0, -52).toDouble(),
    'POSITIVE_INFINITY': double.infinity,
    'NEGATIVE_INFINITY': double.negativeInfinity,
    'NaN': double.nan,
  });
  double parseFloating(List<Object?> args) {
    final match = RegExp(
      r'^\s*([+-]?(?:Infinity|(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?))',
    ).firstMatch(js.str(_at(args, 0)));
    return match == null ? double.nan : js.number(match[1]);
  }

  double parseWhole(List<Object?> args) {
    var text = js.str(_at(args, 0)).trim().toLowerCase();
    var base = js.whole(_at(args, 1));
    final negative = text.startsWith('-');
    text = text.replaceFirst(RegExp('^[+-]'), '');
    if ((base == 0 || base == 16) && text.startsWith('0x')) {
      text = text.substring(2);
      base = 16;
    }
    if (base == 0) base = 10;
    if (base < 2 || base > 36) return double.nan;
    var end = 0;
    while (end < text.length &&
        (int.tryParse(text[end], radix: 36) ?? 99) < base) {
      end++;
    }
    if (end == 0) return double.nan;
    final value = BigInt.parse(text.substring(0, end), radix: base).toDouble();
    return negative ? -value : value;
  }

  add(numbers, {
    'isInteger': (1, (_, args) => isWhole(_at(args, 0))),
    'isSafeInteger': (
      1,
      (_, args) =>
          isWhole(_at(args, 0)) &&
          (args[0]! as double).abs() < 9007199254740992,
    ),
    'isFinite': (
      1,
      (_, args) => switch (_at(args, 0)) {
        final double value => value.isFinite,
        _ => false,
      },
    ),
    'isNaN': (
      1,
      (_, args) => switch (_at(args, 0)) {
        final double value => value.isNaN,
        _ => false,
      },
    ),
    'parseFloat': (1, (_, args) => parseFloating(args)),
    'parseInt': (2, (_, args) => parseWhole(args)),
  });
  double own(Object? self) => switch (plain(self)) {
    final double value => value,
    _ => js.fail(
      'TypeError',
      'Number.prototype method called on something else',
    ),
  };
  int digits(
    List<Object?> args,
    String name,
    int least,
    int most, [
    int? none,
  ]) {
    final count = _at(args, 0) == null && none != null
        ? none
        : js.whole(_at(args, 0));
    if (count < least || count > most) {
      js.fail(
        'RangeError',
        '$name() ${name == 'toString' ? 'radix' : 'digits'} argument must be '
            'between $least and $most',
      );
    }
    return count;
  }

  add(js.numberProto, {
    'toString': (
      1,
      (self, args) {
        final value = own(self);
        final base = digits(args, 'toString', 2, 36, 10);
        if (base == 10 || !value.isFinite) return js.str(value);
        final size = value.abs(), whole = size.truncateToDouble();
        final text = StringBuffer(value < 0 ? '-' : '')
          ..write(BigInt.from(whole).toRadixString(base));
        var rest = size - whole;
        if (rest > 0) {
          text.write('.');
          // As many digits as tell it from its neighbours.
          var room = math.max(
            size * 1.1102230246251565e-16,
            double.minPositive,
          );
          do {
            rest *= base;
            room *= base;
            final digit = rest.toInt();
            rest -= digit;
            if (rest > .5 && rest + room > 1) {
              text.write((digit + 1).toRadixString(base));
              break;
            }
            text.write(digit.toRadixString(base));
          } while (rest >= room);
        }
        return '$text';
      },
    ),
    'toFixed': (
      1,
      (self, args) {
        final value = own(self), count = digits(args, 'toFixed', 0, 100);
        if (!value.isFinite || value.abs() >= 1e21) return js.str(value);
        final text = fixed(value.abs(), count, even: false);
        return value < 0 && text.contains(RegExp('[1-9]')) || value < 0
            ? '-$text'
            : text;
      },
    ),
    'toPrecision': (
      1,
      (self, args) {
        final value = own(self);
        if (_at(args, 0) == null || !value.isFinite) return js.str(value);
        final count = digits(args, 'toPrecision', 1, 100);
        return value.toStringAsPrecision(math.min(21, count));
      },
    ),
    'toExponential': (
      1,
      (self, args) {
        final value = own(self);
        if (_at(args, 0) == null) return value.toStringAsExponential();
        return value.toStringAsExponential(
          math.min(20, digits(args, 'toExponential', 0, 100)),
        );
      },
    ),
    'valueOf': (0, (self, _) => plain(self)),
    'toLocaleString': (
      0,
      (self, args) => _local(js, own(self), _at(args, 0), _at(args, 1)),
    ),
  });
  final bigs = type(
    'BigInt',
    js.bigProto,
    run: (_, args) {
      switch (js.primitive(_at(args, 0), 'number')) {
        case final BigInt value:
          return value;
        case final double value when isWhole(value):
          return BigInt.from(value);
        case final double value:
          js.fail(
            'RangeError',
            'The number ${js.str(value)} cannot be converted to a BigInt '
                'because it is not an integer',
          );
        case final bool value:
          return value ? BigInt.one : BigInt.zero;
        case final value:
          return BigInt.tryParse(js.str(value).trim()) ??
              js.fail(
                'SyntaxError',
                'Cannot convert ${js.str(value)} to a BigInt',
              );
      }
    },
  );
  assert(bigs.name == 'BigInt');
  add(js.bigProto, {
    'toString': (
      1,
      (self, args) =>
          (self! as BigInt).toRadixString(digits(args, 'toString', 2, 36, 10)),
    ),
    'toLocaleString': (
      0,
      (self, args) =>
          _grouped('$self', js.str(_at(args, 0)).startsWith('de') ? '.' : ','),
    ),
  });

  js.globals.addAll({
    'undefined': null,
    'NaN': double.nan,
    'Infinity': double.infinity,
    'globalThis': js.object(),
    'parseInt': native('parseInt', 2, (_, args) => parseWhole(args)),
    'parseFloat': native('parseFloat', 1, (_, args) => parseFloating(args)),
    'isNaN': native('isNaN', 1, (_, args) => js.number(_at(args, 0)).isNaN),
    'isFinite': native(
      'isFinite',
      1,
      (_, args) => js.number(_at(args, 0)).isFinite,
    ),
    'alert': native('alert', 1, (_, args) {
      js._print(js.str(_at(args, 0) ?? ''));
      return null;
    }),
    'structuredClone': native(
      'structuredClone',
      1,
      (_, args) => _clone(js, _at(args, 0), {}),
    ),
    'encodeURIComponent': native(
      'encodeURIComponent',
      1,
      (_, args) => Uri.encodeComponent(js.str(_at(args, 0))),
    ),
    'decodeURIComponent': native('decodeURIComponent', 1, (_, args) {
      try {
        return Uri.decodeComponent(js.str(_at(args, 0)));
      } on ArgumentError {
        js.fail('URIError', 'URI malformed');
      }
    }),
    for (final (name, repeat) in [('setTimeout', false), ('setInterval', true)])
      name: native(name, 2, (_, args) {
        final run = _at(args, 0);
        if (run is! JsFunc) {
          js.fail(
            'TypeError',
            'The "callback" argument must be of type function.',
          );
        }
        final wait = math.max(1.0, js.number(_at(args, 1) ?? 0.0));
        final id = ++js._ids;
        js._later.add((
          at: js._clock + (wait.isNaN ? 1 : wait),
          id: id,
          run: run,
          args: args.length > 2 ? args.sublist(2) : const [],
          every: repeat ? (wait.isNaN ? 1 : wait) : null,
        ));
        return id.toDouble();
      }),
    for (final name in ['clearTimeout', 'clearInterval'])
      name: native(name, 1, (_, args) {
        js._later.removeWhere((e) => e.id == _at(args, 0));
        return null;
      }),
  });

  _addText(js, type, add, iter);
  _addArray(js, type, add, iter);
  _addMaps(js, type, add, iter, protoOf);
  _addMath(js, add);
  _addJson(js, add);
  _addDate(js, type, add, protoOf);
  _addConsole(js, add);
}

String _grouped(String whole, String mark) =>
    whole.replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => mark);

String _local(Js js, double value, Object? place, Object? how) {
  if (value.isNaN) return 'NaN';
  final german = place is String && place.startsWith('de');
  Object? option(String name) => how is JsObj ? js.get(how, name) : null;
  final style = option('style');
  final percent = style == 'percent', money = style == 'currency';
  final least = option('minimumFractionDigits') == null
      ? (money ? 2 : 0)
      : js.whole(option('minimumFractionDigits')).clamp(0, 20);
  final most = math.max(
    least,
    option('maximumFractionDigits') == null
        ? (percent ? 0 : (money ? 2 : 3))
        : js.whole(option('maximumFractionDigits')).clamp(0, 20),
  );
  if (value.isInfinite) return value < 0 ? '-∞' : '∞';
  final parts = fixed(
    value.abs() * (percent ? 100 : 1),
    most,
    even: false,
  ).split('.');
  var rest = parts.length > 1 ? parts[1] : '';
  while (rest.length > least && rest.endsWith('0')) {
    rest = rest.substring(0, rest.length - 1);
  }
  final whole = option('useGrouping') == false
      ? parts[0]
      : _grouped(parts[0], german ? '.' : ',');
  final sign = value.isNegative ? '-' : '';
  final text = '$whole${rest.isEmpty ? '' : '${german ? ',' : '.'}$rest'}';
  if (percent) return '$sign$text${german ? '\u00a0' : ''}%';
  if (!money) return '$sign$text';
  final code = js.str(option('currency'));
  final mark = switch (code) {
    'EUR' => '€',
    'USD' => r'$',
    'GBP' => '£',
    _ => code,
  };
  return german ? '$sign$text\u00a0$mark' : '$sign$mark$text';
}

Object? _clone(Js js, Object? value, Map<Object, Object?> done) {
  if (value is! JsObj) return value;
  if (value is JsFunc) js.fail('TypeError', 'function could not be cloned.');
  if (done.containsKey(value)) return done[value];
  js.limits.grow(1);
  final copy = switch (value) {
    JsArray() => js.array([]),
    JsSet() => JsSet(js.setProto),
    JsMap() => JsMap(js.mapProto),
    JsDate(:final time) => JsDate(js.dateProto, time),
    _ => js.isError(value) ? JsObj(js.errorProto) : js.object(),
  };
  done[value] = copy;
  if (value is JsArray) {
    (copy as JsArray).items.addAll([
      for (final item in value.items) _clone(js, item, done),
    ]);
  }
  if (value is JsMap) {
    for (final MapEntry(:key, value: item) in value.map.entries) {
      (copy as JsMap).map[_clone(js, key, done)] = _clone(js, item, done);
    }
  }
  for (final key in value.props.keys) {
    if (key is String) copy.props[key] = _clone(js, js.get(value, key), done);
  }
  copy.hidden = value.hidden == null ? null : {...value.hidden!};
  return copy;
}

typedef _Type = JsFunc Function(
  String name,
  JsObj proto, {
  Object? Function(List<Object?> args, JsFunc target)? make,
  Native? run,
  int length,
});
typedef _Add = void Function(JsObj object, Map<Object, (int, Native)> methods);
typedef _Iter = JsIter Function(Iterable<Object?> items);

// ------------------------------------------------------------------- Text

void _addText(Js js, _Type type, _Add add, _Iter iter) {
  String text(List<Object?> args) => args.isEmpty
      ? ''
      : args[0] is JsSymbol
      ? 'Symbol(${(args[0]! as JsSymbol).name ?? ''})'
      : js.str(args[0]);
  final strings = type(
    'String',
    js.stringProto,
    make: (args, _) => JsBox(js.stringProto, text(args)),
    run: (_, args) => text(args),
  );
  String of(Object? self) => switch (self) {
    final String text => text,
    JsBox(:final value) => js.str(value),
    _ => js.str(self),
  };
  add(strings, {
    'fromCharCode': (
      1,
      (_, args) => String.fromCharCodes([
        for (final arg in args) js.whole(arg) & 0xffff,
      ]),
    ),
    'fromCodePoint': (
      1,
      (_, args) => String.fromCharCodes([
        for (final arg in args)
          if (js.whole(arg) case final code when code >= 0 && code <= 0x10ffff)
            code
          else
            js.fail('RangeError', 'Invalid code point ${js.str(arg)}'),
      ]),
    ),
    'raw': (
      1,
      (_, args) {
        final parts = [...js.iterate(js.get(args[0], 'raw'))];
        return [
          for (final (i, part) in parts.indexed) ...[
            js.str(part),
            if (i + 1 < parts.length && i + 1 < args.length)
              js.str(args[i + 1]),
          ],
        ].join();
      },
    ),
  });
  int from(Object? value, int length, int none) {
    if (value == null) return none;
    final at = js.whole(value);
    return at < 0 ? math.max(0, length + at) : math.min(at, length);
  }

  int clamp(Object? value, int length, int none) =>
      value == null ? none : js.whole(value).clamp(0, length);
  String pad(Object? self, List<Object?> args, bool left) {
    final text = of(self), room = js.whole(_at(args, 0)) - text.length;
    final sign = _at(args, 1) == null ? ' ' : js.str(args[1]);
    if (room <= 0 || sign.isEmpty) return text;
    js.limits.grow(room);
    final fill = (sign * (room ~/ sign.length + 1)).substring(0, room);
    return left ? '$fill$text' : '$text$fill';
  }

  JsArray found(Match match) {
    final result =
        js.array([for (var i = 0; i <= match.groupCount; i++) match[i]])
          ..props['index'] = match.start.toDouble()
          ..props['input'] = match.input;
    if (match is RegExpMatch && match.groupNames.isNotEmpty) {
      final groups = JsObj(null);
      for (final name in match.groupNames) {
        groups.props[name] = match.namedGroup(name);
      }
      result.props['groups'] = groups;
    } else {
      result.props['groups'] = null;
    }
    return result;
  }

  JsRegex pattern(Object? value, String flags) => value is JsRegex
      ? value
      : js.regex(value == null ? '(?:)' : js.str(value), flags);
  String put(String how, Match match) => how.replaceAllMapped(
    RegExp(
      r'\$(\$|&|`|'
      "'"
      r'|\d{1,2}|<[^>]*>)',
    ),
    (e) {
      final what = e[1]!;
      if (what == r'$') return r'$';
      if (what == '&') return match[0]!;
      if (what == '`') return match.input.substring(0, match.start);
      if (what == "'") return match.input.substring(match.end);
      if (what.startsWith('<')) {
        final name = what.substring(1, what.length - 1);
        return match is RegExpMatch && match.groupNames.contains(name)
            ? match.namedGroup(name) ?? ''
            : '';
      }
      final group = int.parse(what);
      return group >= 1 && group <= match.groupCount
          ? match[group] ?? ''
          : e[0]!;
    },
  );
  String replace(Object? self, List<Object?> args, bool all) {
    final text = of(self), what = _at(args, 0), by = _at(args, 1);
    final Iterable<Match> matches;
    if (what is JsRegex) {
      if (all && !what.flags.contains('g')) {
        js.fail('TypeError', 'replaceAll must be called with a global RegExp');
      }
      final found = what.pattern.allMatches(text);
      matches = what.flags.contains('g') ? found : found.take(1);
    } else {
      final found = js.str(what).allMatches(text);
      matches = all ? found : found.take(1);
    }
    final result = StringBuffer();
    var last = 0;
    for (final match in matches) {
      result
        ..write(text.substring(last, match.start))
        ..write(
          by is JsFunc
              ? js.str(
                  js.call(by, null, [
                    for (var i = 0; i <= match.groupCount; i++) match[i],
                    match.start.toDouble(),
                    text,
                  ]),
                )
              : put(js.str(by), match),
        );
      last = match.end;
      js.limits.grow(1);
      if (result.length > Limits.mostLength) js.limits.grow(result.length);
    }
    result.write(text.substring(last));
    return '$result';
  }

  bool none(Object? value, String name) => value is JsRegex
      ? js.fail(
          'TypeError',
          'First argument to String.prototype.$name must not be a regular '
              'expression',
        )
      : true;
  add(js.stringProto, {
    'toString': (0, (self, _) => of(self)),
    'valueOf': (0, (self, _) => of(self)),
    'toUpperCase': (
      0,
      (self, _) => of(self).toUpperCase().replaceAll('ß', 'SS'),
    ),
    'toLowerCase': (0, (self, _) => of(self).toLowerCase()),
    'toLocaleUpperCase': (0, (self, _) => of(self).toUpperCase()),
    'toLocaleLowerCase': (0, (self, _) => of(self).toLowerCase()),
    'trim': (0, (self, _) => of(self).trim()),
    'trimStart': (0, (self, _) => of(self).trimLeft()),
    'trimEnd': (0, (self, _) => of(self).trimRight()),
    'charAt': (
      1,
      (self, args) {
        final text = of(self), at = js.whole(_at(args, 0));
        return at >= 0 && at < text.length ? text[at] : '';
      },
    ),
    'at': (
      1,
      (self, args) {
        final text = of(self);
        var at = js.whole(_at(args, 0));
        if (at < 0) at += text.length;
        return at >= 0 && at < text.length ? text[at] : null;
      },
    ),
    'charCodeAt': (
      1,
      (self, args) {
        final text = of(self), at = js.whole(_at(args, 0));
        return at >= 0 && at < text.length
            ? text.codeUnitAt(at).toDouble()
            : double.nan;
      },
    ),
    'codePointAt': (
      1,
      (self, args) {
        final text = of(self), at = js.whole(_at(args, 0));
        return at >= 0 && at < text.length
            ? text.substring(at).runes.first.toDouble()
            : null;
      },
    ),
    'slice': (
      2,
      (self, args) {
        final text = of(self);
        final start = from(_at(args, 0), text.length, 0);
        final end = from(_at(args, 1), text.length, text.length);
        return start < end ? text.substring(start, end) : '';
      },
    ),
    'substring': (
      2,
      (self, args) {
        final text = of(self);
        final a = clamp(_at(args, 0), text.length, 0);
        final b = clamp(_at(args, 1), text.length, text.length);
        return text.substring(math.min(a, b), math.max(a, b));
      },
    ),
    'substr': (
      2,
      (self, args) {
        final text = of(self), start = from(_at(args, 0), text.length, 0);
        return text.substring(
          start,
          start + clamp(_at(args, 1), text.length - start, text.length - start),
        );
      },
    ),
    'indexOf': (
      1,
      (self, args) {
        final text = of(self);
        return text
            .indexOf(js.str(_at(args, 0)), clamp(_at(args, 1), text.length, 0))
            .toDouble();
      },
    ),
    'lastIndexOf': (
      1,
      (self, args) => of(self).lastIndexOf(js.str(_at(args, 0))).toDouble(),
    ),
    'includes': (
      1,
      (self, args) {
        none(_at(args, 0), 'includes');
        final text = of(self);
        return text.contains(
          js.str(_at(args, 0)),
          clamp(_at(args, 1), text.length, 0),
        );
      },
    ),
    'startsWith': (
      1,
      (self, args) {
        none(_at(args, 0), 'startsWith');
        final text = of(self);
        return text.startsWith(
          js.str(_at(args, 0)),
          clamp(_at(args, 1), text.length, 0),
        );
      },
    ),
    'endsWith': (
      1,
      (self, args) {
        none(_at(args, 0), 'endsWith');
        final text = of(self);
        return text
            .substring(0, clamp(_at(args, 1), text.length, text.length))
            .endsWith(js.str(_at(args, 0)));
      },
    ),
    'repeat': (
      1,
      (self, args) {
        final count = js.number(_at(args, 0)), text = of(self);
        if (count < 0 || count.isInfinite) {
          js.fail('RangeError', 'Invalid count value: ${js.str(args[0])}');
        }
        if (text.isEmpty) return '';
        js.limits.grow((math.min(count, 1e9) * text.length) ~/ 4);
        return text * js.whole(count);
      },
    ),
    'padStart': (2, (self, args) => pad(self, args, true)),
    'padEnd': (2, (self, args) => pad(self, args, false)),
    'concat': (1, (self, args) => of(self) + args.map(js.str).join()),
    'split': (
      2,
      (self, args) {
        final text = of(self), by = _at(args, 0);
        final most = _at(args, 1) == null ? null : js.whole(args[1]);
        List<Object?> parts;
        if (by == null) {
          parts = [text];
        } else if (by is JsRegex) {
          parts = [];
          var last = 0;
          for (final match in by.pattern.allMatches(text)) {
            if (match.end == match.start &&
                (match.start == last || match.start >= text.length)) {
              if (match.start == 0 || match.start >= text.length) continue;
            }
            parts.add(text.substring(last, match.start));
            for (var i = 1; i <= match.groupCount; i++) {
              parts.add(match[i]);
            }
            last = match.end;
          }
          parts.add(text.substring(last));
        } else {
          parts = [...text.split(js.str(by))];
        }
        return js.array(most == null ? parts : parts.take(most).toList());
      },
    ),
    'replace': (2, (self, args) => replace(self, args, false)),
    'replaceAll': (2, (self, args) => replace(self, args, true)),
    'match': (
      1,
      (self, args) {
        final regex = pattern(_at(args, 0), ''), text = of(self);
        if (!regex.flags.contains('g')) {
          final match = regex.pattern.firstMatch(text);
          return match == null ? jsNull : found(match);
        }
        final all = [for (final e in regex.pattern.allMatches(text)) e[0]];
        return all.isEmpty ? jsNull : js.array(all);
      },
    ),
    'matchAll': (
      1,
      (self, args) => iter(
        pattern(_at(args, 0), 'g').pattern.allMatches(of(self)).map(found),
      ),
    ),
    'search': (
      1,
      (self, args) =>
          (pattern(_at(args, 0), '').pattern.firstMatch(of(self))?.start ?? -1)
              .toDouble(),
    ),
    'localeCompare': (
      1,
      (self, args) {
        // Close to a dictionary: first without case and dots, then with them.
        String base(String text) => text
            .toLowerCase()
            .replaceAll('ä', 'a')
            .replaceAll('ö', 'o')
            .replaceAll('ü', 'u')
            .replaceAll('ß', 'ss');
        final a = of(self), b = js.str(_at(args, 0));
        var order = base(a).compareTo(base(b));
        if (order == 0) order = a.toLowerCase().compareTo(b.toLowerCase());
        if (order == 0) order = b.compareTo(a);
        return order.sign.toDouble();
      },
    ),
    'normalize': (0, (self, _) => of(self)),
    Js.iterator: (0, (self, _) => iter(js.iterate(of(self)))),
  });

  type(
    'RegExp',
    js.regexProto,
    make: (args, _) => js.regex(switch (_at(args, 0)) {
      final JsRegex regex => regex.pattern.pattern,
      final value => js.str(value ?? '(?:)'),
    }, _at(args, 1) == null ? '' : js.str(args[1])),
    run: (_, args) => js.regex(
      js.str(_at(args, 0)),
      _at(args, 1) == null ? '' : js.str(args[1]),
    ),
  );
  Match? next(Object? self, List<Object?> args) {
    final regex = self! as JsRegex, text = js.str(_at(args, 0));
    final sticky = regex.flags.contains('y');
    final moves = sticky || regex.flags.contains('g');
    final start = moves ? regex.last.toInt() : 0;
    Match? match;
    if (start <= text.length) {
      match = sticky
          ? regex.pattern.matchAsPrefix(text, start)
          : regex.pattern.allMatches(text, start).firstOrNull;
    }
    if (moves) regex.last = match == null ? 0 : match.end.toDouble();
    return match;
  }

  add(js.regexProto, {
    'test': (1, (self, args) => next(self, args) != null),
    'exec': (
      1,
      (self, args) => switch (next(self, args)) {
        null => jsNull,
        final match => found(match),
      },
    ),
    'toString': (0, (self, _) => js.inspect(self)),
  });
  for (final (name, read) in [
    ('source', (JsRegex e) => e.pattern.pattern as Object),
    ('flags', (JsRegex e) => e.flags),
    ('global', (JsRegex e) => e.flags.contains('g')),
  ]) {
    js.regexProto.props[name] = _Accessor(
      JsFunc(js.functionProto, name, 0, (self, _) => read(self! as JsRegex)),
      null,
    );
  }
}

// ------------------------------------------------------------------ Arrays

void _addArray(Js js, _Type type, _Add add, _Iter iter) {
  Object? make(List<Object?> args) {
    if (args.length == 1 && args[0] is double) {
      final length = args[0]! as double;
      if (length < 0 || length != length.truncateToDouble()) {
        js.fail('RangeError', 'Invalid array length');
      }
      js.limits.grow(math.min(length, 1e12).toInt());
      return js.array(List.filled(length.toInt(), _hole, growable: true));
    }
    return js.array([...args]);
  }

  final arrays = type(
    'Array',
    js.arrayProto,
    make: (args, target) =>
        (make(args)! as JsArray)..proto = js.get(target, 'prototype') as JsObj?,
    run: (_, args) => make(args),
  );
  JsArray of(Object? self) {
    if (self is! JsArray) {
      js.fail('TypeError', 'This method only works on arrays');
    }
    return self;
  }

  JsArray open(Object? self) {
    final array = of(self);
    if (array.locked > 0) {
      js.fail(
        'TypeError',
        'Cannot add property ${array.items.length}, object is not extensible',
      );
    }
    return array;
  }

  add(arrays, {
    'isArray': (1, (_, args) => _at(args, 0) is JsArray),
    'of': (0, (_, args) => js.array([...args])),
    'from': (
      1,
      (_, args) {
        final from = _at(args, 0), change = _at(args, 1);
        final result = js.array([]);
        final Iterable<Object?> items;
        if (from is String ||
            from is JsArray ||
            from is JsMap ||
            from is JsIter ||
            from is JsObj && js.find(from, Js.iterator, from) != null) {
          items = js.iterate(from);
        } else if (from is JsObj) {
          final length = math.max(0, js.whole(js.get(from, 'length')));
          js.limits.grow(length);
          items = Iterable.generate(length, (i) => js.get(from, i.toDouble()));
        } else {
          js.fail('TypeError', '${js.str(from)} is not iterable');
        }
        for (final (i, item) in items.indexed) {
          js.limits.grow(1);
          result.items.add(
            change == null
                ? item
                : js.call(change, _at(args, 2), [item, i.toDouble()]),
          );
        }
        return result;
      },
    ),
  });
  int start(Object? value, int length, int none) {
    if (value == null) return none;
    final at = js.whole(value);
    return at < 0 ? math.max(0, length + at) : math.min(at, length);
  }

  /// Goes through the items and gives each to the function.
  void each(
    Object? self,
    List<Object?> args,
    bool Function(int i, Object? item, Object? result) run, {
    bool back = false,
    bool gaps = false,
  }) {
    final array = of(self), function = _at(args, 0);
    if (function is! JsFunc) {
      js.fail('TypeError', '${js.inspect(function)} is not a function');
    }
    final length = array.items.length;
    for (var n = 0; n < length; n++) {
      final i = back ? length - 1 - n : n;
      if (i >= array.items.length) continue;
      var item = array.items[i];
      if (identical(item, _hole)) {
        if (!gaps) continue;
        item = null;
      }
      final result = js.call(function, _at(args, 1), [
        item,
        i.toDouble(),
        array,
      ]);
      if (!run(i, item, result)) return;
    }
  }

  Object? fold(Object? self, List<Object?> args, bool back) {
    final array = of(self), function = _at(args, 0);
    final order = [
      for (final (i, item) in array.items.indexed)
        if (!identical(item, _hole)) (i, item),
    ];
    final items = back ? order.reversed.toList() : order;
    if (items.isEmpty && args.length < 2) {
      js.fail('TypeError', 'Reduce of empty array with no initial value');
    }
    var result = args.length > 1 ? args[1] : items.first.$2;
    for (final (i, item) in items.skip(args.length > 1 ? 0 : 1)) {
      result = js.call(function, null, [result, item, i.toDouble(), array]);
    }
    return result;
  }

  List<Object?> sorted(List<Object?> items, Object? order) {
    if (order != null && order is! JsFunc) {
      js.fail(
        'TypeError',
        'The comparison function must be either a function or undefined',
      );
    }
    final texts = order == null
        ? {for (final item in items) item: js.str(item)}
        : const <Object?, String>{};
    bool after(Object? a, Object? b) => order == null
        ? texts[a]!.compareTo(texts[b]!) > 0
        : js.number(js.call(order, null, [a, b])) > 0;
    // undefined goes to the end without being asked about.
    final list = [
      for (final item in items)
        if (item != null && !identical(item, _hole)) item,
    ];
    final none = items.where((e) => e == null).length;
    final gaps = items.length - list.length - none;
    void sort(int from, int to) {
      if (to - from < 2) return;
      final middle = (from + to) ~/ 2;
      sort(from, middle);
      sort(middle, to);
      final left = list.sublist(from, middle);
      var i = 0, j = middle, at = from;
      while (i < left.length) {
        list[at++] = j < to && after(left[i], list[j]) ? list[j++] : left[i++];
      }
    }

    sort(0, list.length);
    return [...list, ...List.filled(none, null), ...List.filled(gaps, _hole)];
  }

  List<Object?> flat(List<Object?> items, int depth) => [
    for (final item in items)
      if (item is JsArray && depth > 0)
        ...flat(item.items, depth - 1)
      else if (!identical(item, _hole))
        item,
  ];
  int find(Object? self, List<Object?> args, bool back) {
    var result = -1;
    each(self, args, back: back, gaps: true, (i, _, hit) {
      if (js.truth(hit)) result = i;
      return result < 0;
    });
    return result;
  }

  Object? item(Object? self, int at) => at < 0 ? null : of(self).items[at];
  List<Object?> cut(JsArray array, List<Object?> args) {
    final items = array.items;
    final from = start(_at(args, 0), items.length, 0);
    final count = args.length < 2
        ? items.length - from
        : js.whole(args[1]).clamp(0, items.length - from);
    final gone = items.sublist(from, from + (args.isEmpty ? 0 : count));
    items.replaceRange(from, from + gone.length, args.skip(2));
    return gone;
  }

  final writing = <JsArray>[];
  add(js.arrayProto, {
    'push': (
      1,
      (self, args) {
        js.limits.grow(args.length * 4);
        return (open(self).items..addAll(args)).length.toDouble();
      },
    ),
    'pop': (
      0,
      (self, _) {
        final items = open(self).items;
        return items.isEmpty ? null : items.removeLast();
      },
    ),
    'shift': (
      0,
      (self, _) {
        final items = open(self).items;
        return items.isEmpty ? null : items.removeAt(0);
      },
    ),
    'unshift': (
      1,
      (self, args) {
        js.limits.grow(args.length);
        return (open(self).items..insertAll(0, args)).length.toDouble();
      },
    ),
    'splice': (2, (self, args) => js.array(cut(open(self), args))),
    'toSpliced': (
      2,
      (self, args) {
        final copy = js.array([...of(self).items]);
        cut(copy, args);
        return copy;
      },
    ),
    'slice': (
      2,
      (self, args) {
        final items = of(self).items;
        final from = start(_at(args, 0), items.length, 0);
        final to = start(_at(args, 1), items.length, items.length);
        return js.array(from < to ? items.sublist(from, to) : []);
      },
    ),
    'concat': (
      1,
      (self, args) => js.array([
        ...of(self).items,
        for (final arg in args)
          if (arg is JsArray) ...arg.items else arg,
      ]),
    ),
    'join': (
      1,
      (self, args) {
        final array = of(self);
        if (writing.contains(array)) return '';
        writing.add(array);
        try {
          final text = [
            for (final item in js.iterate(array))
              item == null || item == jsNull ? '' : js.str(item),
          ].join(_at(args, 0) == null ? ',' : js.str(args[0]));
          js.limits.grow(text.length ~/ 8);
          return text;
        } finally {
          writing.removeLast();
        }
      },
    ),
    'toString': (0, (self, _) => js.call(js.get(self, 'join'), self, const [])),
    'reverse': (
      0,
      (self, _) {
        final items = open(self).items;
        items.setAll(0, items.reversed.toList());
        return self;
      },
    ),
    'toReversed': (0, (self, _) => js.array([...of(self).items.reversed])),
    'sort': (
      1,
      (self, args) {
        final items = open(self).items;
        final list = sorted([...items], _at(args, 0));
        items
          ..clear()
          ..addAll(list);
        return self;
      },
    ),
    'toSorted': (
      1,
      (self, args) => js.array(sorted([...of(self).items], _at(args, 0))),
    ),
    'with': (
      2,
      (self, args) {
        final items = [...of(self).items];
        final at = js.whole(args[0]);
        final index = at < 0 ? at + items.length : at;
        if (index < 0 || index >= items.length) {
          js.fail('RangeError', 'Invalid index : $at');
        }
        items[index] = args[1];
        return js.array(items);
      },
    ),
    'indexOf': (
      1,
      (self, args) {
        final items = of(self).items;
        for (
          var i = start(_at(args, 1), items.length, 0);
          i < items.length;
          i++
        ) {
          if (Js.same(items[i], _at(args, 0)) ||
              items[i] == null && _at(args, 0) == null) {
            return i.toDouble();
          }
        }
        return -1.0;
      },
    ),
    'lastIndexOf': (
      1,
      (self, args) =>
          of(self).items
              .lastIndexWhere((e) => Js.same(e, _at(args, 0)))
              .toDouble(),
    ),
    'includes': (
      1,
      (self, args) =>
          js.iterate(of(self)).any((e) => _sameKey(e, _at(args, 0))),
    ),
    'at': (
      1,
      (self, args) {
        final items = of(self).items;
        var at = js.whole(_at(args, 0));
        if (at < 0) at += items.length;
        return js.get(self, at < 0 ? '-1' : at.toDouble());
      },
    ),
    'fill': (
      1,
      (self, args) {
        final items = open(self).items;
        final from = start(_at(args, 1), items.length, 0);
        final to = start(_at(args, 2), items.length, items.length);
        for (var i = from; i < to; i++) {
          items[i] = _at(args, 0);
        }
        return self;
      },
    ),
    'forEach': (
      1,
      (self, args) {
        each(self, args, (_, _, _) => true);
        return null;
      },
    ),
    'map': (
      1,
      (self, args) {
        final result = js.array(
          List.filled(of(self).items.length, _hole, growable: true),
        );
        each(self, args, (i, _, value) {
          result.items[i] = value;
          return true;
        });
        return result;
      },
    ),
    'filter': (
      1,
      (self, args) {
        final result = <Object?>[];
        each(self, args, (_, item, hit) {
          if (js.truth(hit)) result.add(item);
          return true;
        });
        return js.array(result);
      },
    ),
    'some': (
      1,
      (self, args) {
        var result = false;
        each(self, args, (_, _, hit) => !(result = js.truth(hit)));
        return result;
      },
    ),
    'every': (
      1,
      (self, args) {
        var result = true;
        each(self, args, (_, _, hit) => result = js.truth(hit));
        return result;
      },
    ),
    'find': (1, (self, args) => item(self, find(self, args, false))),
    'findIndex': (1, (self, args) => find(self, args, false).toDouble()),
    'findLast': (1, (self, args) => item(self, find(self, args, true))),
    'findLastIndex': (1, (self, args) => find(self, args, true).toDouble()),
    'reduce': (1, (self, args) => fold(self, args, false)),
    'reduceRight': (1, (self, args) => fold(self, args, true)),
    'flat': (
      0,
      (self, args) => js.array(
        flat(
          of(self).items,
          _at(args, 0) == null ? 1 : math.min(100, js.whole(args[0])),
        ),
      ),
    ),
    'flatMap': (
      1,
      (self, args) {
        final result = <Object?>[];
        each(self, args, (_, _, value) {
          result.add(value);
          return true;
        });
        return js.array(flat(result, 1));
      },
    ),
    'keys': (
      0,
      (self, _) =>
          iter(Iterable.generate(of(self).items.length, (i) => i.toDouble())),
    ),
    'values': (0, (self, _) => iter(js.iterate(of(self)))),
    'entries': (
      0,
      (self, _) => iter(
        js
            .iterate(of(self))
            .indexed
            .map((e) => js.array([e.$1.toDouble(), e.$2])),
      ),
    ),
    Js.iterator: (0, (self, _) => iter(js.iterate(of(self)))),
  });
}

// ------------------------------------------------------------- Map and Set

void _addMaps(
  Js js,
  _Type type,
  _Add add,
  _Iter iter,
  JsObj Function(JsFunc, JsObj) protoOf,
) {
  final maps = type(
    'Map',
    js.mapProto,
    length: 0,
    make: (args, target) {
      final result = JsMap(protoOf(target, js.mapProto));
      if (_at(args, 0) case final items? when items != jsNull) {
        for (final entry in js.iterate(items)) {
          if (entry is! JsObj) {
            js.fail(
              'TypeError',
              'Iterator value ${js.str(entry)} is not an entry object',
            );
          }
          result.map[js.get(entry, 0.0)] = js.get(entry, 1.0);
        }
      }
      return result;
    },
  );
  Object? makeSet(List<Object?> args, JsFunc target) {
    final result = JsSet(protoOf(target, js.setProto));
    if (_at(args, 0) case final items? when items != jsNull) {
      for (final item in js.iterate(items)) {
        js.limits.grow(1);
        result.map[item] = item;
      }
    }
    return result;
  }

  type('Set', js.setProto, length: 0, make: makeSet);
  js.globals['WeakMap'] = maps;
  js.globals['WeakSet'] = js.globals['Set'];
  JsMap of(Object? self) => self is JsMap
      ? self
      : js.fail(
          'TypeError',
          'Method called on incompatible receiver ${js.inspect(self)}',
        );
  for (final (proto, isSet) in [(js.mapProto, false), (js.setProto, true)]) {
    add(proto, {
      'has': (1, (self, args) => of(self).map.containsKey(_at(args, 0))),
      'delete': (
        1,
        (self, args) {
          final map = of(self).map;
          if (!map.containsKey(_at(args, 0))) return false;
          map.remove(_at(args, 0));
          return true;
        },
      ),
      'clear': (
        0,
        (self, _) {
          of(self).map.clear();
          return null;
        },
      ),
      'forEach': (
        1,
        (self, args) {
          for (final e in Js._entries(of(self).map)) {
            js.call(_at(args, 0), _at(args, 1), [e.value, e.key, self]);
          }
          return null;
        },
      ),
      'keys': (
        0,
        (self, _) => iter(Js._entries(of(self).map).map((e) => e.key)),
      ),
      'values': (
        0,
        (self, _) => iter(Js._entries(of(self).map).map((e) => e.value)),
      ),
      'entries': (
        0,
        (self, _) => iter(
          Js._entries(of(self).map).map((e) => js.array([e.key, e.value])),
        ),
      ),
      Js.iterator: (0, (self, _) => iter(js.iterate(self))),
      if (isSet)
        'add': (
          1,
          (self, args) {
            js.limits.grow(1);
            of(self).map[_at(args, 0)] = _at(args, 0);
            return self;
          },
        )
      else ...{
        'get': (1, (self, args) => of(self).map[_at(args, 0)]),
        'set': (
          2,
          (self, args) {
            js.limits.grow(1);
            of(self).map[_at(args, 0)] = _at(args, 1);
            return self;
          },
        ),
      },
      if (isSet)
        for (final (name, keep) in [
          ('intersection', (bool a, bool b) => a && b),
          ('difference', (bool a, bool b) => a && !b),
          ('union', (bool a, bool b) => a || b),
          ('symmetricDifference', (bool a, bool b) => a != b),
        ])
          name: (
            1,
            (self, args) {
              final a = of(self).map, b = of(_at(args, 0)).map;
              return makeSet([
                js.array([
                  for (final key in {...a.keys, ...b.keys})
                    if (keep(a.containsKey(key), b.containsKey(key))) key,
                ]),
              ], js.globals['Set']! as JsFunc);
            },
          ),
      if (isSet)
        'isSubsetOf': (
          1,
          (self, args) =>
              of(self).map.keys.every(of(_at(args, 0)).map.containsKey),
        ),
      if (isSet)
        'isSupersetOf': (
          1,
          (self, args) =>
              of(_at(args, 0)).map.keys.every(of(self).map.containsKey),
        ),
    });
    proto.props['size'] = _Accessor(
      JsFunc(
        js.functionProto,
        'size',
        0,
        (self, _) => of(self).map.length.toDouble(),
      ),
      null,
    );
  }
}

// -------------------------------------------------------------------- Math

void _addMath(Js js, _Add add) {
  final object = js.object();
  js.globals['Math'] = object;
  object.props.addAll({
    'PI': math.pi,
    'E': math.e,
    'LN2': math.ln2,
    'LN10': math.ln10,
    'LOG2E': math.log2e,
    'LOG10E': math.log10e,
    'SQRT2': math.sqrt2,
    'SQRT1_2': math.sqrt1_2,
    Js.tag: 'Math',
  });
  object.hidden = {...object.props.keys};
  final random = math.Random();
  double near(double x, double base) {
    final result = math.log(x) / math.log(base);
    final whole = result.roundToDouble();
    return (result - whole).abs() < 1e-9 && math.pow(base, whole) == x
        ? whole
        : result;
  }

  final simple = <String, double Function(double x)>{
    'abs': (x) => x.abs(),
    'floor': (x) => x.isFinite ? x.floorToDouble() : x,
    'ceil': (x) => x.isFinite ? x.ceilToDouble() : x,
    'trunc': (x) => x.isFinite ? x.truncateToDouble() : x,
    // Halves go up, also below zero.
    'round': (x) => !x.isFinite || x == x.truncateToDouble()
        ? x
        : (x - x.floorToDouble() >= .5 ? x.ceilToDouble() : x.floorToDouble()),
    'sign': (x) => x.sign,
    'sqrt': math.sqrt,
    'cbrt': (x) {
      final root = math.pow(x.abs(), 1 / 3).toDouble();
      final whole = root.roundToDouble();
      final result = whole * whole * whole == x.abs() ? whole : root;
      return x < 0 ? -result : result;
    },
    'sin': math.sin,
    'cos': math.cos,
    'tan': math.tan,
    'asin': math.asin,
    'acos': math.acos,
    'atan': math.atan,
    'exp': math.exp,
    'expm1': (x) => math.exp(x) - 1,
    'log': math.log,
    'log1p': (x) => math.log(1 + x),
    'log2': (x) => near(x, 2),
    'log10': (x) => near(x, 10),
    'sinh': (x) => (math.exp(x) - math.exp(-x)) / 2,
    'cosh': (x) => (math.exp(x) + math.exp(-x)) / 2,
    'tanh': (x) =>
        x.abs() > 20 ? x.sign : (math.exp(2 * x) - 1) / (math.exp(2 * x) + 1),
  };
  double extreme(List<Object?> args, bool most) {
    var result = most ? double.negativeInfinity : double.infinity;
    for (final arg in args) {
      final value = js.number(arg);
      result = most ? math.max(result, value) : math.min(result, value);
    }
    return result;
  }

  add(object, {
    for (final MapEntry(:key, :value) in simple.entries)
      key: (1, (_, args) => value(js.number(_at(args, 0)))),
    'max': (2, (_, args) => extreme(args, true)),
    'min': (2, (_, args) => extreme(args, false)),
    'pow': (
      2,
      (_, args) => Js.power(js.number(_at(args, 0)), js.number(_at(args, 1))),
    ),
    'atan2': (
      2,
      (_, args) => math.atan2(js.number(_at(args, 0)), js.number(_at(args, 1))),
    ),
    'hypot': (
      2,
      (_, args) => math.sqrt(
        args.fold(0.0, (sum, e) => sum + js.number(e) * js.number(e)),
      ),
    ),
    'random': (0, (_, _) => random.nextDouble()),
  });
}

// -------------------------------------------------------------------- JSON

void _addJson(Js js, _Add add) {
  final object = js.object();
  js.globals['JSON'] = object;
  object
    ..props[Js.tag] = 'JSON'
    ..hidden = {Js.tag};
  add(object, {
    'stringify': (
      3,
      (_, args) {
        final change = _at(args, 1);
        final space = switch (_at(args, 2)) {
          final double value => ' ' * value.clamp(0, 10).toInt(),
          final String text => text.substring(0, math.min(10, text.length)),
          _ => '',
        };
        final only = change is JsArray
            ? [for (final item in change.items) js.str(item)]
            : null;
        final open = <JsObj>[];
        String? write(
          Object? holder,
          String key,
          Object? value,
          String indent,
        ) {
          if (value is JsObj) {
            final own = js.get(value, 'toJSON');
            if (own is JsFunc) value = js.call(own, value, [key]);
          }
          if (change is JsFunc) value = js.call(change, holder, [key, value]);
          if (value is JsBox) value = value.value;
          switch (value) {
            case _Null():
              return 'null';
            case final double value:
              return value.isFinite ? js.str(value) : 'null';
            case final bool value:
              return '$value';
            case final String text:
              return jsonEncode(text);
            case BigInt():
              js.fail('TypeError', 'Do not know how to serialize a BigInt');
            case null || JsSymbol() || JsFunc():
              return null;
          }
          final object = value as JsObj;
          if (open.contains(object)) {
            js.fail('TypeError', 'Converting circular structure to JSON');
          }
          open.add(object);
          js.limits.grow(1);
          final inner = '$indent$space';
          final isArray = object is JsArray;
          final parts = <String>[
            if (isArray)
              for (var i = 0; i < object.items.length; i++)
                write(object, '$i', js.get(object, i.toDouble()), inner) ??
                    'null'
            else
              for (final key in only ?? js.keys(object))
                if (write(object, key, js.get(object, key), inner)
                    case final text?)
                  '${jsonEncode(key)}:${space.isEmpty ? '' : ' '}$text',
          ];
          open.removeLast();
          final (from, to) = isArray ? ('[', ']') : ('{', '}');
          if (parts.isEmpty) return '$from$to';
          return space.isEmpty
              ? '$from${parts.join(',')}$to'
              : '$from\n$inner${parts.join(',\n$inner')}\n$indent$to';
        }

        return write(js.object(), '', _at(args, 0), '');
      },
    ),
    'parse': (
      2,
      (_, args) {
        final text = js.str(_at(args, 0));
        final Object? json;
        try {
          json = jsonDecode(text);
        } on FormatException catch (error) {
          final at = error.offset ?? 0;
          js.fail(
            'SyntaxError',
            at >= text.length
                ? 'Unexpected end of JSON input'
                : "Unexpected token '${text[at]}', "
                      '${text.length > 40 ? '..."${text.substring(math.max(0, at - 10), math.min(text.length, at + 10))}"...' : '"$text"'} is not '
                      'valid JSON',
          );
        }
        final change = _at(args, 1);
        Object? read(Object? value) => switch (value) {
          null => jsNull,
          final num value => value.toDouble(),
          final List<Object?> list => js.array([for (final e in list) read(e)]),
          final Map<String, Object?> map => () {
            final result = js.object();
            for (final MapEntry(:key, :value) in map.entries) {
              js.limits.grow(1);
              result.props[key] = read(value);
            }
            return result;
          }(),
          _ => value,
        };
        Object? pass(Object? holder, String key) {
          final value = js.get(holder, key);
          if (value is JsObj) {
            for (final name in js.keys(value)) {
              final next = pass(value, name);
              next == null ? js.remove(value, name) : js.set(value, name, next);
            }
          }
          return js.call(change, holder, [key, value]);
        }

        final result = read(json);
        return change is JsFunc
            ? pass(js.object()..props[''] = result, '')
            : result;
      },
    ),
  });
}

// -------------------------------------------------------------------- Date

void _addDate(
  Js js,
  _Type type,
  _Add add,
  JsObj Function(JsFunc, JsObj) protoOf,
) {
  DateTime? make(List<Object?> args, {bool utc = false}) {
    if (args.isEmpty) return DateTime.now();
    if (args.length == 1) {
      final value = args[0] is JsDate
          ? (args[0]! as JsDate).time?.millisecondsSinceEpoch.toDouble() ??
                double.nan
          : js.primitive(args[0]);
      if (value is String) {
        // A day alone is meant in world time, like in browsers.
        final day = RegExp(r'^\d{4}(-\d\d){0,2}$').hasMatch(value);
        return DateTime.tryParse(
          day ? '${'$value-01-01'.substring(0, 10)}T00:00:00Z' : value,
        )?.toLocal();
      }
      final time = js.number(value);
      return time.abs() <= 8.64e15
          ? DateTime.fromMillisecondsSinceEpoch(time.toInt())
          : null;
    }
    final parts = [for (final arg in args) js.number(arg)];
    if (parts.any((e) => !e.isFinite || e.abs() > 1e8)) return null;
    int part(int i, [int none = 0]) =>
        i < parts.length ? parts[i].toInt() : none;
    final year = part(0) >= 0 && part(0) < 100 ? 1900 + part(0) : part(0);
    return (utc ? DateTime.utc : DateTime.new)(
      year,
      part(1) + 1,
      part(2, 1),
      part(3),
      part(4),
      part(5),
      part(6),
    );
  }

  final dates = type(
    'Date',
    js.dateProto,
    length: 7,
    make: (args, target) => JsDate(protoOf(target, js.dateProto), make(args)),
    run: (_, _) => js.str(JsDate(js.dateProto, DateTime.now())),
  );
  double millis(DateTime? time) =>
      time?.millisecondsSinceEpoch.toDouble() ?? double.nan;
  add(dates, {
    'now': (0, (_, _) => millis(DateTime.now())),
    'parse': (1, (_, args) => millis(make([js.str(_at(args, 0))]))),
    'UTC': (7, (_, args) => millis(make([...args, 0.0], utc: true))),
  });
  final clock = Stopwatch()..start();
  final performance = js.globals['performance'] = js.object();
  add(performance, {'now': (0, (_, _) => clock.elapsedMicroseconds / 1000)});
  const days = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', //
    'Nov', 'Dec',
  ];
  const germanDays = [
    'Sonntag', 'Montag', 'Dienstag', 'Mittwoch', 'Donnerstag', 'Freitag', //
    'Samstag',
  ];
  const germanMonths = [
    'Januar', 'Februar', 'März', 'April', 'Mai', 'Juni', 'Juli', 'August', //
    'September', 'Oktober', 'November', 'Dezember',
  ];
  String two(int value) => '$value'.padLeft(2, '0');
  DateTime? of(Object? self) => self is JsDate
      ? self.time
      : js.fail('TypeError', 'this is not a Date object.');
  String day(DateTime t) =>
      '${days[t.weekday % 7]} ${months[t.month - 1]} ${two(t.day)} ${t.year}';
  String hour(DateTime t) => '${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
  String text(DateTime t) {
    final off = t.timeZoneOffset, size = off.abs();
    return '${day(t)} ${hour(t)} GMT${off.isNegative ? '-' : '+'}'
        '${two(size.inHours)}${two(size.inMinutes % 60)}';
  }

  (int, Native) show(String Function(DateTime t, List<Object?> args) run) => (
    0,
    (self, args) {
      final time = of(self);
      return time == null ? 'Invalid Date' : run(time, args);
    },
  );
  bool german(List<Object?> args) =>
      js.str(_at(args, 0) ?? '').startsWith('de');
  String localDay(DateTime t, List<Object?> args) {
    if (!german(args)) return '${t.month}/${t.day}/${t.year}';
    final how = _at(args, 1);
    Object? option(String name) => how is JsObj ? js.get(how, name) : null;
    final month = option('month');
    if (how is! JsObj || js.keys(how).isEmpty) {
      return '${t.day}.${t.month}.${t.year}';
    }
    String number(Object? how, int value) =>
        how == '2-digit' ? two(value) : '$value';
    final named = month == 'long' || month == 'short';
    final parts = [
      if (option('weekday') case final kind?)
        kind == 'long'
            ? '${germanDays[t.weekday % 7]}, '
            : '${germanDays[t.weekday % 7].substring(0, 2)}, ',
      if (option('day') case final kind?) number(kind, t.day),
      if (option('day') != null) named ? '. ' : '.',
      if (month != null)
        named ? germanMonths[t.month - 1] : number(month, t.month),
      if (month != null && option('year') != null) named ? ' ' : '.',
      if (option('year') case final kind?)
        kind == '2-digit' ? two(t.year % 100) : '${t.year}',
    ].join();
    return parts.replaceFirst(RegExp(r', $'), '');
  }

  String localHour(DateTime t, List<Object?> args) => german(args)
      ? hour(t)
      : '${(t.hour + 11) % 12 + 1}:${two(t.minute)}:${two(t.second)} '
            '${t.hour < 12 ? 'AM' : 'PM'}';
  add(js.dateProto, {
    'getTime': (0, (self, _) => millis(of(self))),
    'valueOf': (0, (self, _) => millis(of(self))),
    for (final utc in [false, true])
      for (final (name, read) in [
        ('FullYear', (DateTime t) => t.year),
        ('Month', (DateTime t) => t.month - 1),
        ('Date', (DateTime t) => t.day),
        ('Day', (DateTime t) => t.weekday % 7),
        ('Hours', (DateTime t) => t.hour),
        ('Minutes', (DateTime t) => t.minute),
        ('Seconds', (DateTime t) => t.second),
        ('Milliseconds', (DateTime t) => t.millisecond),
      ])
        'get${utc ? 'UTC' : ''}$name': (
          0,
          (self, _) {
            final time = of(self);
            return time == null
                ? double.nan
                : read(utc ? time.toUtc() : time.toLocal()).toDouble();
          },
        ),
    for (final (name, at) in [
      ('FullYear', 0),
      ('Month', 1),
      ('Date', 2),
      ('Hours', 3),
      ('Minutes', 4),
      ('Seconds', 5),
      ('Milliseconds', 6),
    ])
      'set$name': (
        1,
        (self, args) {
          final t = (of(self) ?? DateTime(1970)).toLocal();
          final parts = [
            t.year, t.month - 1, t.day, t.hour, t.minute, t.second, //
            t.millisecond,
          ];
          for (final (i, arg) in args.indexed) {
            if (at + i < 7) parts[at + i] = js.whole(arg);
          }
          final [year, month, date, hours, minutes, seconds, rest] = parts;
          return millis(
            (self! as JsDate).time = DateTime(
              year,
              month + 1,
              date,
              hours,
              minutes,
              seconds,
              rest,
            ),
          );
        },
      ),
    'setTime': (
      1,
      (self, args) =>
          millis((self! as JsDate).time = make([js.number(_at(args, 0))])),
    ),
    'getTimezoneOffset': (
      0,
      (self, _) =>
          -(of(self)?.toLocal().timeZoneOffset.inMinutes ?? 0).toDouble(),
    ),
    'toISOString': (
      0,
      (self, _) {
        final time = of(self);
        return time == null
            ? js.fail('RangeError', 'Invalid time value')
            : _Inspector._iso(time);
      },
    ),
    'toJSON': (
      1,
      (self, _) => switch (of(self)) {
        null => jsNull,
        final time => _Inspector._iso(time),
      },
    ),
    'toString': show((t, _) => text(t.toLocal())),
    'toDateString': show((t, _) => day(t.toLocal())),
    'toTimeString': show((t, _) => text(t.toLocal()).substring(16)),
    'toLocaleDateString': show((t, args) => localDay(t.toLocal(), args)),
    'toLocaleTimeString': show((t, args) => localHour(t.toLocal(), args)),
    'toLocaleString': show(
      (t, args) =>
          '${localDay(t.toLocal(), args)}, ${localHour(t.toLocal(), args)}',
    ),
  });
}

// ----------------------------------------------------------------- Console

extension on Js {
  void _print(String text) {
    final space = ' ' * _indent;
    limits.out(
      _indent == 0 ? '$text\n' : '$space${text.replaceAll('\n', '\n$space')}\n',
    );
  }

  String _line(List<Object?> args) {
    var rest = args;
    final parts = <String>[];
    if (args.length > 1 && args[0] is String) {
      var next = 1;
      final text = (args[0]! as String).replaceAllMapped(
        RegExp('%[sdifoOjc%]'),
        (match) {
          final kind = match[0]![1];
          if (kind == '%') return '%';
          if (next >= args.length) return match[0]!;
          final value = args[next++];
          return switch (kind) {
            's' =>
              value is JsObj && value is! JsFunc && !isError(value)
                  ? inspect(value, depth: 0)
                  : (value is JsFunc ? inspect(value) : str(value)),
            'd' => value is JsObj ? 'NaN' : inspect(number(value)),
            'i' =>
              value is JsObj
                  ? 'NaN'
                  : inspect(number(value).truncateToDouble()),
            'f' => value is JsObj ? 'NaN' : inspect(number(value)),
            'c' => '',
            _ => inspect(value),
          };
        },
      );
      parts.add(text);
      rest = args.sublist(next);
    }
    parts.addAll([for (final arg in rest) arg is String ? arg : inspect(arg)]);
    return parts.join(' ');
  }
}

void _addConsole(Js js, _Add add) {
  final console = js.object();
  js.globals['console'] = console;
  final counts = <String, int>{}, clocks = <String, Stopwatch>{};
  String label(List<Object?> args) =>
      _at(args, 0) == null ? 'default' : js.str(args[0]);
  Object? log(Object? _, List<Object?> args) {
    js._print(js._line(args));
    return null;
  }

  String time(Stopwatch clock) =>
      '${Js.numberText((clock.elapsedMicroseconds / 10).round() / 100)}ms';
  add(console, {
    for (final name in ['log', 'info', 'warn', 'error', 'debug', 'trace'])
      name: (0, log),
    'dir': (
      0,
      (_, args) {
        js._print(js.inspect(_at(args, 0)));
        return null;
      },
    ),
    for (final name in ['group', 'groupCollapsed'])
      name: (
        0,
        (_, args) {
          if (args.isNotEmpty) js._print(js._line(args));
          if (js._indent < 200) js._indent += 2;
          return null;
        },
      ),
    'groupEnd': (
      0,
      (_, _) {
        if (js._indent > 0) js._indent -= 2;
        return null;
      },
    ),
    'assert': (
      0,
      (_, args) {
        if (js.truth(_at(args, 0))) return null;
        js._print(
          'Assertion failed${args.length > 1 ? ': ${js._line(args.sublist(1))}' : ''}',
        );
        return null;
      },
    ),
    'count': (
      0,
      (_, args) {
        final name = label(args);
        js._print('$name: ${counts[name] = (counts[name] ?? 0) + 1}');
        return null;
      },
    ),
    'time': (
      0,
      (_, args) {
        clocks[label(args)] = Stopwatch()..start();
        return null;
      },
    ),
    for (final name in ['timeEnd', 'timeLog'])
      name: (
        0,
        (_, args) {
          if (clocks[label(args)] case final clock?) {
            js._print('${label(args)}: ${time(clock)}');
          }
          return null;
        },
      ),
    'clear': (0, (_, _) => null),
    'table': (
      1,
      (_, args) {
        final data = _at(args, 0);
        if (data is! JsObj) return log(null, args);
        final rows = <(String, Object?)>[
          if (data is JsMap)
            for (final (i, e) in data.map.values.indexed) ('$i', e)
          else
            for (final key in js.keys(data)) (key, js.get(data, key)),
        ];
        final columns = <String>{
          for (final (_, row) in rows)
            if (row is JsObj && row is! JsFunc) ...js.keys(row),
        };
        final plain = rows.any((e) => e.$2 is! JsObj || e.$2 is JsFunc);
        String cell(Object? value) => js.inspect(value, depth: 0);
        final lines = [
          ['(index)', ...columns, if (plain) 'Values'],
          for (final (key, row) in rows)
            [
              key,
              for (final column in columns)
                row is JsObj && js.hasOwn(row, column)
                    ? cell(js.get(row, column))
                    : '',
              if (plain) row is JsObj ? '' : cell(row),
            ],
        ];
        final widths = [
          for (var i = 0; i < lines.first.length; i++)
            lines.fold(0, (most, line) => math.max(most, line[i].length)) + 2,
        ];
        String border(String a, String b, String c) =>
            '$a${[for (final width in widths) '─' * width].join(b)}$c';
        String line(List<String> cells) =>
            '│${[for (final (i, e) in cells.indexed) ' ${e.padRight(widths[i] - 1)}'].join('│')}│';
        js._print(
          [
            border('┌', '┬', '┐'),
            line(lines.first),
            border('├', '┼', '┤'),
            for (final cells in lines.skip(1)) line(cells),
            border('└', '┴', '┘'),
          ].join('\n'),
        );
        return null;
      },
    ),
  });
}

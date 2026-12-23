import 'dart:collection';
import 'dart:math' as math;

import 'package:butterfly/services/run/limits.dart';

part 'python_parser.dart';
part 'python_values.dart';
part 'python_library.dart';

final _small = BigInt.from(2).pow(63);

/// Whole numbers stay small as long as they fit.
Object _norm(BigInt value) =>
    value < _small && value >= -_small ? value.toInt() : value;

BigInt _big(Object? value) => switch (value) {
  final BigInt big => big,
  final int small => BigInt.from(small),
  true => BigInt.one,
  _ => BigInt.zero,
};

/// Runs small programs in Python. This is a language of its own that follows
/// Python as far as lessons need it, written so that nothing outside can be
/// reached.
class Python {
  final Limits limits;
  PyError? handling;
  final math.Random random = math.Random();
  late math.Random dice = random;

  late final object = PyClass('object', const [], {});
  final _errors = <String, PyClass>{};
  late final Map<String, Object?> builtins;

  /// What is left out on purpose, and what to say about it.
  final gone = <String, String>{
    'input': 'input() gibt es hier nicht. Schreib den Wert fest ins Programm.',
    'open': 'Programme kommen hier nicht an Dateien.',
    'eval': 'eval() gibt es hier nicht.',
    'exec': 'exec() gibt es hier nicht.',
    '__import__': '__import__() gibt es hier nicht.',
  };

  Python(this.limits) {
    _py = this;
    for (final MapEntry(:key, :value) in _errorTree.entries) {
      _errors[key] = PyClass(key, [
        value.isEmpty ? object : _errors[value]!,
      ], {});
    }
    builtins = {..._builtins(this), ..._errors, 'object': object};
  }

  static const _errorTree = {
    'BaseException': '',
    'Exception': 'BaseException',
    'ArithmeticError': 'Exception',
    'ZeroDivisionError': 'ArithmeticError',
    'OverflowError': 'ArithmeticError',
    'AssertionError': 'Exception',
    'AttributeError': 'Exception',
    'ImportError': 'Exception',
    'ModuleNotFoundError': 'ImportError',
    'LookupError': 'Exception',
    'IndexError': 'LookupError',
    'KeyError': 'LookupError',
    'NameError': 'Exception',
    'UnboundLocalError': 'NameError',
    'RuntimeError': 'Exception',
    'RecursionError': 'RuntimeError',
    'NotImplementedError': 'RuntimeError',
    'StopIteration': 'Exception',
    'TypeError': 'Exception',
    'ValueError': 'Exception',
    'KeyboardInterrupt': 'BaseException',
    'SystemExit': 'BaseException',
    'OSError': 'Exception',
    'FileNotFoundError': 'OSError',
    'PermissionError': 'OSError',
    'TimeoutError': 'OSError',
  };

  /// Runs [source]. Mistakes in it come as [Halt] with the line.
  void run(String source) {
    final program = _Parser(source.replaceAll('\r\n', '\n')).program();
    final env = Env(this, null)..vars['__name__'] = '__main__';
    try {
      program.exec(env);
    } on PyError catch (error) {
      final value = error.value;
      if (value.type.name == 'SystemExit') return;
      final text = str(value);
      throw Halt(
        text.isEmpty ? value.type.name : '${value.type.name}: $text',
        error.line,
      );
    }
  }

  PyError error(String type, [String message = '']) => PyError(
    PyObj(_errors[type]!)
      ..values['args'] = PyTuple([if (message.isNotEmpty) message]),
  );

  Never fail(String type, String message) => throw error(type, message);

  PyError toError(Object? value) {
    if (value is PyClass && value.isA(_errors['BaseException']!)) {
      value = call(value, []);
    }
    if (value is PyObj && value.type.isA(_errors['BaseException']!)) {
      return PyError(value);
    }
    fail('TypeError', 'exceptions must derive from BaseException');
  }

  bool catches(Object? type, PyError error, Ev? asked) => asked == null
      ? true
      : switch (type) {
          final PyClass type => error.value.type.isA(type),
          PyTuple(:final items) => items.any((e) => catches(e, error, asked)),
          _ => fail(
            'TypeError',
            'catching classes that do not inherit from BaseException is not '
                'allowed',
          ),
        };

  String typeName(Object? value) => switch (value) {
    null => 'NoneType',
    bool() => 'bool',
    int() || BigInt() => 'int',
    double() => 'float',
    String() => 'str',
    List<Object?>() => 'list',
    PyTuple() => 'tuple',
    PyDict(counts: true) => 'Counter',
    PyDict(missing: != null) => 'defaultdict',
    PyDict() => 'dict',
    Set<Object?>() => 'set',
    PyRange() => 'range',
    PyView(:final name) => name,
    PyIter() => 'generator',
    PyFunc() => 'function',
    Bound() => 'method',
    Builtin(:final name) when _types.contains(name) => 'type',
    Builtin() => 'builtin_function_or_method',
    PyClass() => 'type',
    PyModule() => 'module',
    PyObj(:final type) => type.name,
    _ => 'object',
  };

  static const _ownTypes = {'NoneType', 'function', 'generator', 'object'};
  static const _types = {
    'int', 'float', 'str', 'bool', 'list', 'tuple', 'dict', 'set', //
    'range', 'type', 'frozenset', 'deque', 'Counter', 'defaultdict',
  };

  // ---------------------------------------------------------------- Calls

  Object? call(
    Object? function,
    List<Object?> args, [
    Map<String, Object?> named = const {},
    Env? from,
  ]) {
    switch (function) {
      case PyFunc():
        return _run(function, args, named);
      case Bound(:final self, function: final inner):
        return call(inner, [self, ...args], named);
      case Builtin(:final name, call: final run):
        // The way to the class above, without saying which one.
        if (name == 'super' && args.isEmpty && from != null) {
          return _super(from);
        }
        if (name == 'locals' || name == 'globals' || name == 'vars') {
          if (args.isEmpty && from != null) {
            final env = name == 'globals' ? from.root : from;
            return PyDict()..map.addAll(env.vars);
          }
        }
        return run(args, named);
      case PyClass():
        return _make(function, args, named);
      case PyObj() when function.type.find('__call__') != null:
        return invoke(function, '__call__', args, named);
      case PyStatic(:final function):
        return call(function, args, named);
      default:
        fail('TypeError', "'${typeName(function)}' object is not callable");
    }
  }

  Object? _super(Env from) {
    for (Env? env = from; env != null; env = env.parent) {
      if (env.owner case final owner?) {
        final self = env.vars[_firstOf[env] ?? ''];
        return PySuper(self, self is PyObj ? self.type : owner, owner);
      }
    }
    fail('RuntimeError', 'super(): no arguments');
  }

  /// The name of the first parameter of a running method.
  static final _firstOf = Expando<String>();

  Object? _make(PyClass type, List<Object?> args, Map<String, Object?> named) {
    if (type.make case final make?) return make(args, named);
    limits.grow(16);
    final object = PyObj(type);
    final isError = type.isA(_errors['BaseException']!);
    if (isError) object.values['args'] = PyTuple(args);
    if (type.find('__init__') case final init? when init != _none) {
      call(init, [object, ...args], named);
    } else if (!isError && (args.isNotEmpty || named.isNotEmpty)) {
      fail('TypeError', '${type.name}() takes no arguments');
    }
    return object;
  }

  /// Calls a method of an object by its name.
  Object? invoke(
    Object? object,
    String name, [
    List<Object?> args = const [],
    Map<String, Object?> named = const {},
  ]) {
    if (object is PyObj) {
      final method = object.type.find(name);
      if (method != null && method != _none) {
        return call(_bind(method, object, object.type), args, named);
      }
    }
    return call(attribute(object, name), args, named);
  }

  Object? _run(PyFunc f, List<Object?> args, Map<String, Object?> named) {
    if (++limits.depth > Limits.deepest) {
      limits.depth = 0;
      fail('RecursionError', 'maximum recursion depth exceeded');
    }
    final depth = limits.depth;
    try {
      var home = f.home;
      while (home is _ClassEnv) {
        home = home.parent!;
      }
      final env = Env(this, home, f.locals, f.owner);
      _fill(f, args, named, env.vars);
      if (f.owner != null) {
        _firstOf[env] = f.params.firstOrNull?.name;
      }
      return f.body(env);
    } finally {
      limits.depth = depth - 1;
    }
  }

  void _fill(
    PyFunc f,
    List<Object?> args,
    Map<String, Object?> named,
    Map<String, Object?> vars,
  ) {
    var next = 0, onlyNamed = false;
    var used = 0;
    final missing = <String>[];
    for (final (i, param) in f.params.indexed) {
      if (param.stars == 1) {
        onlyNamed = true;
        if (param.name.isNotEmpty) {
          vars[param.name] = PyTuple(args.sublist(math.min(next, args.length)));
          next = args.length;
        }
        continue;
      }
      if (param.stars == 2) {
        final known = {
          for (final e in f.params)
            if (e.stars == 0) e.name,
        };
        final rest = PyDict();
        for (final MapEntry(:key, :value) in named.entries) {
          if (known.contains(key)) continue;
          rest.map[key] = value;
          used++;
        }
        vars[param.name] = rest;
        continue;
      }
      if (!onlyNamed && next < args.length) {
        if (named.containsKey(param.name)) {
          fail(
            'TypeError',
            "${f.name}() got multiple values for argument '${param.name}'",
          );
        }
        vars[param.name] = args[next++];
      } else if (named.containsKey(param.name)) {
        vars[param.name] = named[param.name];
        used++;
      } else if (param.initial != null) {
        vars[param.name] = f.defaults[i];
      } else {
        missing.add(param.name);
      }
    }
    if (missing.isNotEmpty) {
      final names = [for (final name in missing) "'$name'"];
      fail(
        'TypeError',
        '${f.name}() missing ${names.length} required positional '
            'argument${names.length == 1 ? '' : 's'}: '
            '${names.length < 3 ? names.join(' and ') : '${names.sublist(0, names.length - 1).join(', ')}, and ${names.last}'}',
      );
    }
    if (next < args.length) {
      final count = f.params.where((e) => e.stars == 0).length;
      fail(
        'TypeError',
        '${f.name}() takes $count positional '
            'argument${count == 1 ? '' : 's'} but ${args.length} '
            '${args.length == 1 ? 'was' : 'were'} given',
      );
    }
    if (used < named.length) {
      final known = {for (final e in f.params) e.name};
      final extra = named.keys.firstWhere((e) => !known.contains(e));
      fail(
        'TypeError',
        "${f.name}() got an unexpected keyword argument '$extra'",
      );
    }
  }

  // ----------------------------------------------------------- Attributes

  Object? _bind(Object? value, Object? self, PyClass type) => switch (value) {
    _ when identical(value, _none) => null,
    PyFunc() => Bound(self, value),
    PyStatic(ofClass: true, :final function) => Bound(type, function),
    PyStatic(:final function) => function,
    PyProperty(:final getter) => call(getter, [self]),
    _ => value,
  };

  Object? attribute(Object? object, String name) {
    switch (object) {
      case PyObj():
        final inClass = object.type.find(name);
        if (inClass is PyProperty) return call(inClass.getter, [object]);
        if (object.values.containsKey(name)) return object.values[name];
        if (inClass != null) return _bind(inClass, object, object.type);
        if (name == '__class__') return object.type;
        if (name == '__dict__') return PyDict()..map.addAll(object.values);
        if (object.type.find('__getattr__') case final find?) {
          return call(find, [object, name]);
        }
      case PyClass():
        final value = object.find(name);
        if (value != null) {
          return switch (value) {
            PyStatic(ofClass: true, :final function) => Bound(object, function),
            PyStatic(:final function) => function,
            _ when identical(value, _none) => null,
            _ => value,
          };
        }
        if (name == '__name__' || name == '__qualname__') return object.name;
        fail(
          'AttributeError',
          "type object '${object.name}' has no attribute '$name'",
        );
      case PySuper():
        final order = object.type.order;
        for (final type in order.skip(order.indexOf(object.after) + 1)) {
          if (type.values.containsKey(name)) {
            return _bind(type.values[name] ?? _none, object.self, object.type);
          }
        }
        if (name == '__init__') {
          return Builtin('__init__', (args, _) {
            if (object.self case final PyObj self
                when self.type.isA(_errors['BaseException']!)) {
              self.values['args'] = PyTuple(args);
            }
            return null;
          });
        }
        if (name == '__str__' || name == '__repr__') {
          return Builtin(name, (_, _) => _plain(object.self));
        }
        fail('AttributeError', "'super' object has no attribute '$name'");
      case PyModule():
        if (object.values.containsKey(name)) return object.values[name];
        fail(
          'AttributeError',
          "module '${object.name}' has no attribute '$name'",
        );
      case PyFunc():
        if (name == '__name__') return object.name;
        if (name == '__doc__') return null;
      case Builtin(name: final own):
        if (name == '__name__') return own;
        final inside = _ofType(this, own, name);
        if (inside != null) return inside;
      default:
        final method = _method(this, object, name);
        if (method != null) return method;
    }
    if (name == '__class__') return builtins[typeName(object)];
    fail(
      'AttributeError',
      "'${typeName(object)}' object has no attribute '$name'",
    );
  }

  void setAttribute(Object? object, String name, Object? value) {
    switch (object) {
      case PyObj():
        final known = object.type.find(name);
        if (known is PyProperty) {
          if (known.setter == null) {
            fail(
              'AttributeError',
              "property '$name' of '${object.type.name}' object has no setter",
            );
          }
          call(known.setter, [object, value]);
        } else if (object.type.find('__frozen__') != null) {
          fail('AttributeError', "cannot assign to field '$name'");
        } else {
          object.values[name] = value;
        }
      case PyClass(make: null):
        object.values[name] = value;
      default:
        fail(
          'AttributeError',
          "'${typeName(object)}' object has no attribute '$name'",
        );
    }
  }

  // ---------------------------------------------------------------- Items

  int _position(Object? key, int length, String what, [String action = '']) {
    if (key is bool) key = key ? 1 : 0;
    if (key is! int) {
      fail(
        'TypeError',
        '$what indices must be integers or slices, not ${typeName(key)}',
      );
    }
    final at = key < 0 ? key + length : key;
    if (at < 0 || at >= length) {
      fail('IndexError', '$what ${action}index out of range');
    }
    return at;
  }

  Iterable<int> _positions(_Slice slice, int length) {
    int? whole(Object? value) => switch (value) {
      null => null,
      final int value => value,
      true => 1,
      false => 0,
      _ => fail(
        'TypeError',
        'slice indices must be integers or None or have an __index__ method',
      ),
    };
    final step = whole(slice.step) ?? 1;
    if (step == 0) fail('ValueError', 'slice step cannot be zero');
    int bound(int? value, int initial) {
      if (value == null) return initial;
      if (value < 0) value += length;
      return value.clamp(step > 0 ? 0 : -1, step > 0 ? length : length - 1);
    }

    final start = bound(whole(slice.start), step > 0 ? 0 : length - 1);
    final stop = bound(whole(slice.stop), step > 0 ? length : -1);
    limits.grow(math.max(0, (stop - start) ~/ step));
    return PyRange(start, stop, step).items.cast();
  }

  Object? item(Object? object, Object? key) {
    switch (object) {
      case final List<Object?> list:
        if (key is _Slice) {
          return <Object?>[
            for (final i in _positions(key, list.length)) list[i],
          ];
        }
        return list[_position(key, list.length, 'list')];
      case PyTuple(:final items):
        if (key is _Slice) {
          return PyTuple([
            for (final i in _positions(key, items.length)) items[i],
          ]);
        }
        return items[_position(key, items.length, 'tuple')];
      case final String text:
        if (key is _Slice) {
          if (key.step == null || key.step == 1) {
            final all = _positions(key, text.length);
            return all.isEmpty
                ? ''
                : text.substring(all.first, all.first + all.length);
          }
          return [for (final i in _positions(key, text.length)) text[i]].join();
        }
        return text[_position(key, text.length, 'string')];
      case PyDict():
        final value = object.map[key];
        if (value != null || object.map.containsKey(key)) return value;
        if (object.missing case final missing?) {
          final fresh = missing();
          if (!object.counts) object.map[key] = fresh;
          return fresh;
        }
        throw PyError(
          PyObj(_errors['KeyError']!)..values['args'] = PyTuple([key]),
        );
      case final PyRange range:
        if (key is _Slice) {
          return [
            for (final i in _positions(key, range.length))
              range.start + i * range.step,
          ];
        }
        return range.start +
            _position(key, range.length, 'range object') * range.step;
      case final PyObj self when self.type.find('__getitem__') != null:
        return invoke(self, '__getitem__', [key]);
      case Builtin() || PyClass():
        // list[int] and the like, only said for readers.
        return object;
      default:
        fail('TypeError', "'${typeName(object)}' object is not subscriptable");
    }
  }

  void setItem(Object? object, Object? key, Object? value) {
    switch (object) {
      case final List<Object?> list when key is _Slice:
        final all = _positions(key, list.length).toList();
        final items = [...iterate(value)];
        limits.grow(items.length);
        if (key.step == null || key.step == 1) {
          final start = all.isEmpty
              ? math.min(
                  _positions(
                        _Slice(key.start, null, null),
                        list.length,
                      ).firstOrNull ??
                      list.length,
                  list.length,
                )
              : all.first;
          list.replaceRange(start, start + all.length, items);
        } else if (all.length != items.length) {
          fail(
            'ValueError',
            'attempt to assign sequence of size ${items.length} to extended '
                'slice of size ${all.length}',
          );
        } else {
          for (final (i, at) in all.indexed) {
            list[at] = items[i];
          }
        }
      case final List<Object?> list:
        list[_position(key, list.length, 'list', 'assignment ')] = value;
      case PyDict(:final map):
        limits.grow(6);
        map[key] = value;
      case final PyObj self when self.type.find('__setitem__') != null:
        invoke(self, '__setitem__', [key, value]);
      default:
        fail(
          'TypeError',
          "'${typeName(object)}' object does not support item assignment",
        );
    }
  }

  void removeItem(Object? object, Object? key) {
    switch (object) {
      case final List<Object?> list when key is _Slice:
        final all = _positions(key, list.length).toSet();
        final rest = [
          for (final (i, e) in list.indexed)
            if (!all.contains(i)) e,
        ];
        list
          ..clear()
          ..addAll(rest);
      case final List<Object?> list:
        list.removeAt(_position(key, list.length, 'list', 'assignment '));
      case PyDict(:final map):
        if (!map.containsKey(key)) {
          throw PyError(
            PyObj(_errors['KeyError']!)..values['args'] = PyTuple([key]),
          );
        }
        map.remove(key);
      case final PyObj self when self.type.find('__delitem__') != null:
        invoke(self, '__delitem__', [key]);
      default:
        fail(
          'TypeError',
          "'${typeName(object)}' object doesn't support item deletion",
        );
    }
  }

  // --------------------------------------------------------------- Values

  Iterable<Object?> iterate(Object? value) => switch (value) {
    final List<Object?> list => _living(list),
    PyTuple(:final items) => items,
    final String text => text.runes.map(String.fromCharCode),
    PyDict(:final map) => _guard(map, map.keys),
    final Set<Object?> set => set,
    final PyRange range => range.items,
    PyView(:final read) => read(),
    final PyIter iter => _rest(iter),
    final PyObj self when self.type.find('__iter__') != null => iterate(
      switch (invoke(self, '__iter__')) {
        final PyObj next when next.type.find('__next__') != null => PyIter(
          _next(next).iterator,
        ),
        final other => other,
      },
    ),
    final PyObj self when self.type.find('__getitem__') != null => _byIndex(
      self,
    ),
    _ => fail('TypeError', "'${typeName(value)}' object is not iterable"),
  };

  /// A list may grow while a loop goes through it.
  static Iterable<Object?> _living(List<Object?> list) sync* {
    for (var i = 0; i < list.length; i++) {
      yield list[i];
    }
  }

  Iterable<Object?> _guard(
    Map<Object?, Object?> map,
    Iterable<Object?> read,
  ) sync* {
    final count = map.length;
    final iterator = read.iterator;
    while (true) {
      if (map.length != count) {
        fail('RuntimeError', 'dictionary changed size during iteration');
      }
      if (!iterator.moveNext()) return;
      yield iterator.current;
    }
  }

  static Iterable<Object?> _rest(PyIter iter) sync* {
    while (iter.iterator.moveNext()) {
      yield iter.iterator.current;
    }
  }

  Iterable<Object?> _next(PyObj object) sync* {
    while (true) {
      final Object? value;
      try {
        value = invoke(object, '__next__');
      } on PyError catch (error) {
        if (error.value.type.name == 'StopIteration') return;
        rethrow;
      }
      yield value;
    }
  }

  Iterable<Object?> _byIndex(PyObj object) sync* {
    for (var i = 0; ; i++) {
      final Object? value;
      try {
        value = invoke(object, '__getitem__', [i]);
      } on PyError catch (error) {
        if (error.value.type.name == 'IndexError') return;
        rethrow;
      }
      yield value;
    }
  }

  PyDict toDict(Object? value) {
    if (value is PyDict) return value;
    final result = PyDict();
    for (final pair in iterate(value)) {
      final items = [...iterate(pair)];
      if (items.length != 2) {
        fail(
          'ValueError',
          'dictionary update sequence element #${result.map.length} has '
              'length ${items.length}; 2 is required',
        );
      }
      result.map[items[0]] = items[1];
    }
    return result;
  }

  bool truth(Object? value) => switch (value) {
    final bool value => value,
    null => false,
    final int value => value != 0,
    final double value => value != 0,
    final String text => text.isNotEmpty,
    PyObj() when value.type.find('__bool__') != null => truth(
      invoke(value, '__bool__'),
    ),
    PyObj() when value.type.find('__len__') != null => length(value) != 0,
    PyObj() => true,
    List() ||
    PyTuple() ||
    PyDict() ||
    Set<Object?>() ||
    PyRange() ||
    PyView() => length(value) != 0,
    _ => true,
  };

  int length(Object? value) => switch (value) {
    final String text => text.length,
    final List<Object?> list => list.length,
    PyTuple(:final items) => items.length,
    PyDict(:final map) => map.length,
    final Set<Object?> set => set.length,
    final PyRange range => range.length,
    PyView(:final read) => read().length,
    PyObj() when value.type.find('__len__') != null => switch (invoke(
      value,
      '__len__',
    )) {
      final int length => length,
      _ => fail('TypeError', 'an integer is required'),
    },
    _ => fail('TypeError', "object of type '${typeName(value)}' has no len()"),
  };

  static bool _isNumber(Object? value) =>
      value is num || value is BigInt || value is bool;

  static bool _isWhole(Object? value) =>
      value is int || value is BigInt || value is bool;

  double _double(Object? value) => switch (value) {
    final num value => value.toDouble(),
    final BigInt value =>
      value.toDouble().isFinite
          ? value.toDouble()
          : fail('OverflowError', 'int too large to convert to float'),
    true => 1,
    false => 0,
    _ => fail('TypeError', 'must be real number, not ${typeName(value)}'),
  };

  bool equal(Object? a, Object? b) {
    if (identical(a, b)) return a is! double || !a.isNaN;
    if (_isNumber(a) && _isNumber(b)) {
      if (a is double || b is double) return _number(a) == _number(b);
      return _big(a) == _big(b);
    }
    bool lists(List<Object?> a, List<Object?> b) {
      if (a.length != b.length) return false;
      for (var i = 0; i < a.length; i++) {
        if (!equal(a[i], b[i])) return false;
      }
      return true;
    }

    return switch ((a, b)) {
      (final PyObj a, _) when a.type.find('__eq__') != null => truth(
        invoke(a, '__eq__', [b]),
      ),
      (_, final PyObj b) when b.type.find('__eq__') != null => truth(
        invoke(b, '__eq__', [a]),
      ),
      (final String a, final String b) => a == b,
      (final List<Object?> a, final List<Object?> b) => lists(a, b),
      (PyTuple(items: final a), PyTuple(items: final b)) => lists(a, b),
      (final Set<Object?> a, final Set<Object?> b) =>
        a.length == b.length && a.every(b.contains),
      (PyView(read: final a), PyView(read: final b)) => lists(
        a().toList(),
        b().toList(),
      ),
      (PyRange(items: final a), PyRange(items: final b)) => lists(
        a.toList(),
        b.toList(),
      ),
      (PyDict(map: final a), PyDict(map: final b)) =>
        a.length == b.length &&
            a.entries.every(
              (e) => b.containsKey(e.key) && equal(e.value, b[e.key]),
            ),
      (final Bound a, final Bound b) =>
        identical(a.self, b.self) && identical(a.function, b.function),
      _ => false,
    };
  }

  static double _number(Object? value) => switch (value) {
    final num value => value.toDouble(),
    final BigInt value => value.toDouble(),
    true => 1,
    _ => 0,
  };

  static const _mirrored = {'<': '>', '>': '<', '<=': '>=', '>=': '<='};
  static const _names = {
    '<': '__lt__',
    '>': '__gt__',
    '<=': '__le__',
    '>=': '__ge__',
  };

  Object? compare(String op, Object? a, Object? b) {
    switch (op) {
      case '==':
        return equal(a, b);
      case '!=':
        if (a is PyObj && a.type.find('__ne__') != null) {
          return invoke(a, '__ne__', [b]);
        }
        return !equal(a, b);
      case 'is':
        return _isSame(a, b);
      case 'is not':
        return !_isSame(a, b);
      case 'in':
        return contains(b, a);
      case 'not in':
        return !contains(b, a);
    }
    if (_isNumber(a) && _isNumber(b)) {
      if (a is double || b is double) {
        final x = _number(a), y = _number(b);
        return switch (op) {
          '<' => x < y,
          '>' => x > y,
          '<=' => x <= y,
          _ => x >= y,
        };
      }
      return _side(
        op,
        a is int && b is int ? a.compareTo(b) : _big(a).compareTo(_big(b)),
      );
    }
    if (a is PyObj && a.type.find(_names[op]!) != null) {
      return invoke(a, _names[op]!, [b]);
    }
    if (b is PyObj && b.type.find(_names[_mirrored[op]]!) != null) {
      return invoke(b, _names[_mirrored[op]]!, [a]);
    }
    if (a is Set<Object?> && b is Set<Object?>) {
      return switch (op) {
        '<=' => a.every(b.contains),
        '<' => a.length < b.length && a.every(b.contains),
        '>=' => b.every(a.contains),
        _ => b.length < a.length && b.every(a.contains),
      };
    }
    final order = _order(a, b);
    if (order == null) {
      fail(
        'TypeError',
        "'$op' not supported between instances of '${typeName(a)}' and "
            "'${typeName(b)}'",
      );
    }
    return _side(op, order);
  }

  static bool _side(String op, int order) => switch (op) {
    '<' => order < 0,
    '>' => order > 0,
    '<=' => order <= 0,
    _ => order >= 0,
  };

  int? _order(Object? a, Object? b) {
    if (a is String && b is String) return a.compareTo(b).sign;
    final (x, y) = switch ((a, b)) {
      (final List<Object?> a, final List<Object?> b) => (a, b),
      (PyTuple(items: final a), PyTuple(items: final b)) => (a, b),
      _ => (null, null),
    };
    if (x == null || y == null) return null;
    for (var i = 0; i < x.length && i < y.length; i++) {
      if (equal(x[i], y[i])) continue;
      return truth(compare('<', x[i], y[i])) ? -1 : 1;
    }
    return x.length.compareTo(y.length);
  }

  /// For sorting, which only ever asks whether something is smaller.
  bool less(Object? a, Object? b) => truth(compare('<', a, b));

  static bool _isSame(Object? a, Object? b) => switch ((a, b)) {
    (final num a, final num b) => a.runtimeType == b.runtimeType && a == b,
    (final String a, final String b) => a == b,
    _ => identical(a, b),
  };

  bool contains(Object? all, Object? value) => switch (all) {
    final String text =>
      value is String
          ? text.contains(value)
          : fail(
              'TypeError',
              "'in <string>' requires string as left operand, not "
                  '${typeName(value)}',
            ),
    PyDict(:final map) => map.containsKey(value),
    final Set<Object?> set => set.contains(value),
    PyObj() when all.type.find('__contains__') != null => truth(
      invoke(all, '__contains__', [value]),
    ),
    final PyRange range when value is int =>
      (range.step > 0
              ? value >= range.start && value < range.stop
              : value <= range.start && value > range.stop) &&
          (value - range.start) % range.step == 0,
    _ => iterate(all).any((e) => equal(e, value)),
  };

  // ------------------------------------------------------------ Operators

  Object? unary(String op, Object? value) {
    if (value is PyObj) {
      final name = switch (op) {
        '-' => '__neg__',
        '+' => '__pos__',
        _ => '__invert__',
      };
      if (value.type.find(name) != null) return invoke(value, name);
    }
    if (value is double && op != '~') return op == '-' ? -value : value;
    if (!_isWhole(value)) {
      fail('TypeError', "bad operand type for unary $op: '${typeName(value)}'");
    }
    final whole = _big(value);
    return _norm(switch (op) {
      '-' => -whole,
      '+' => whole,
      _ => -whole - BigInt.one,
    });
  }

  static const _methods = {
    '+': 'add', '-': 'sub', '*': 'mul', '/': 'truediv', '//': 'floordiv', //
    '%': 'mod', '**': 'pow', '&': 'and', '|': 'or', '^': 'xor',
    '<<': 'lshift', '>>': 'rshift', '@': 'matmul',
  };

  Object? binary(String op, Object? a, Object? b) {
    // By far the most frequent case.
    if (a is int && b is int) {
      switch (op) {
        case '+':
          final sum = a + b;
          if (((a ^ sum) & (b ^ sum)) >= 0) return sum;
        case '-':
          final rest = a - b;
          if (((a ^ b) & (a ^ rest)) >= 0) return rest;
        case '*':
          if (a.abs() < 0x7fffffff && b.abs() < 0x7fffffff) return a * b;
        case '%' when b > 0:
          return a % b;
        case '//' when b > 0:
          return (a - a % b) ~/ b;
      }
    }
    if (_isNumber(a) && _isNumber(b)) return _calculate(op, a, b);
    if (a is PyObj || b is PyObj) {
      final name = _methods[op]!;
      if (a is PyObj && a.type.find('__${name}__') != null) {
        final result = invoke(a, '__${name}__', [b]);
        if (!identical(result, _notImplemented)) return result;
      }
      if (b is PyObj && b.type.find('__r${name}__') != null) {
        final result = invoke(b, '__r${name}__', [a]);
        if (!identical(result, _notImplemented)) return result;
      }
    }
    if (op == '%' && a is String) return _percent(this, a, b);
    if (op == '*') {
      if (_isWhole(a) && !_isNumber(b)) return binary(op, b, a);
      if (_isWhole(b)) {
        final count = b is int ? math.max(0, b) : (b == true ? 1 : 0);
        List<Object?> repeat(List<Object?> items) {
          if (items.isEmpty || count == 0) return [];
          limits.grow(
            count > Limits.mostLength
                ? Limits.mostLength + 1
                : items.length * count,
          );
          return [for (var i = 0; i < count; i++) ...items];
        }

        switch (a) {
          case final String text:
            if (text.isEmpty || count == 0) return '';
            limits.grow(
              count > Limits.mostLength
                  ? Limits.mostLength + 1
                  : text.length * count ~/ 4,
            );
            return text * count;
          case final List<Object?> list:
            return repeat(list);
          case PyTuple(:final items):
            return PyTuple(repeat(items));
        }
      }
    }
    if (op == '+') {
      switch ((a, b)) {
        case (final String a, final String b):
          if (a.length + b.length > 1000) {
            limits.grow((a.length + b.length) ~/ 8);
          }
          return a + b;
        case (final List<Object?> a, final List<Object?> b):
          limits.grow(a.length + b.length);
          return [...a, ...b];
        case (PyTuple(items: final a), PyTuple(items: final b)):
          limits.grow(a.length + b.length);
          return PyTuple([...a, ...b]);
        case (final PyDict a, final PyDict b) when a.counts && b.counts:
          final result = _counter(this, a);
          for (final MapEntry(:key, :value) in b.map.entries) {
            result.map[key] = binary('+', result.map[key] ?? 0, value);
          }
          return result;
        case (final String _, _):
          fail(
            'TypeError',
            'can only concatenate str (not "${typeName(b)}") to str',
          );
      }
    }
    if (a is PyView && b is PyView || a is PyView && b is Set<Object?>) {
      return binary(op, _hashedSet(iterate(a)), _hashedSet(iterate(b)));
    }
    if (a is Set<Object?> && b is Set<Object?>) {
      limits.grow(4 * (a.length + b.length));
      switch (op) {
        case '|':
          return _hashedSet(a)..addAll(b);
        case '&':
          return _hashedSet(a.where(b.contains));
        case '-':
          return _hashedSet(a.where((e) => !b.contains(e)));
        case '^':
          return _hashedSet(a.where((e) => !b.contains(e)))
            ..addAll(b.where((e) => !a.contains(e)));
      }
    }
    if (op == '|' && a is PyDict && b is PyDict) {
      limits.grow(6 * (a.map.length + b.map.length));
      return PyDict()
        ..map.addAll(a.map)
        ..map.addAll(b.map);
    }
    // int | None, only said for readers.
    if (op == '|' &&
        (a is Builtin || a is PyClass || a == null) &&
        (b is Builtin || b is PyClass || b == null)) {
      return a;
    }
    fail(
      'TypeError',
      "unsupported operand type(s) for ${op == '**' ? '** or pow()' : op}: "
          "'${typeName(a)}' and '${typeName(b)}'",
    );
  }

  Object? _calculate(String op, Object? a, Object? b) {
    if (const {'&', '|', '^', '<<', '>>'}.contains(op)) {
      if (!_isWhole(a) || !_isWhole(b)) {
        fail(
          'TypeError',
          "unsupported operand type(s) for $op: '${typeName(a)}' and "
              "'${typeName(b)}'",
        );
      }
      if (a is bool && b is bool && op.length == 1) {
        return switch (op) {
          '&' => a & b,
          '|' => a | b,
          _ => a ^ b,
        };
      }
      final x = _big(a), y = _big(b);
      if (op.length == 2 && y.isNegative) {
        fail('ValueError', 'negative shift count');
      }
      if (op == '<<') {
        limits.grow(y > BigInt.from(1 << 20) ? 1 << 40 : y.toInt() ~/ 32);
      }
      return _norm(switch (op) {
        '&' => x & y,
        '|' => x | y,
        '^' => x ^ y,
        '<<' => x << y.toInt(),
        _ => x >> (y > BigInt.from(1 << 30) ? 1 << 30 : y.toInt()),
      });
    }
    if (a is double || b is double || op == '/') {
      if (op == '/' && a is! double && b is! double) {
        final x = _big(a), y = _big(b);
        if (y == BigInt.zero) fail('ZeroDivisionError', 'division by zero');
        // Large numbers still give the nearest result.
        if (x.bitLength > 53 || y.bitLength > 53) return _divide(x, y);
      }
      final x = _double(a), y = _double(b);
      switch (op) {
        case '+':
          return x + y;
        case '-':
          return x - y;
        case '*':
          return x * y;
        case '/':
          if (y == 0) {
            fail(
              'ZeroDivisionError',
              a is double || b is double
                  ? 'float division by zero'
                  : 'division by zero',
            );
          }
          return x / y;
        case '//' || '%':
          if (y == 0) {
            fail(
              'ZeroDivisionError',
              op == '%' ? 'float modulo' : 'float floor division by zero',
            );
          }
          var rest = x.remainder(y);
          if (rest != 0 && (rest < 0) != (y < 0)) rest += y;
          if (op == '%') return rest == 0 ? (y < 0 ? -0.0 : 0.0) : rest;
          return ((x - rest) / y).roundToDouble();
        case '**':
          if (x == 0 && y < 0) {
            fail(
              'ZeroDivisionError',
              '0.0 cannot be raised to a negative power',
            );
          }
          if (x < 0 && y != y.truncateToDouble()) {
            throw const Halt('Komplexe Zahlen gibt es hier nicht.');
          }
          final result = math.pow(x, y).toDouble();
          if (result.isInfinite && x.isFinite && y.isFinite) {
            fail('OverflowError', "(34, 'Numerical result out of range')");
          }
          return result;
      }
    }
    final x = _big(a), y = _big(b);
    switch (op) {
      case '+':
        return _norm(x + y);
      case '-':
        return _norm(x - y);
      case '*':
        limits.grow((x.bitLength + y.bitLength) ~/ 64);
        return _norm(x * y);
      case '//' || '%':
        if (y == BigInt.zero) {
          fail(
            'ZeroDivisionError',
            op == '%'
                ? 'integer modulo by zero'
                : 'integer division or modulo by zero',
          );
        }
        final rest = x.remainder(y);
        final off = rest != BigInt.zero && rest.isNegative != y.isNegative;
        return _norm(
          op == '%'
              ? (off ? rest + y : rest)
              : (x ~/ y - (off ? BigInt.one : BigInt.zero)),
        );
      case '**':
        if (y.isNegative) return _calculate(op, _double(a), _double(b));
        if (x.bitLength > 1) {
          final bits = BigInt.from(x.bitLength) * y;
          if (bits > BigInt.from(1 << 20)) {
            throw const Halt('Diese Zahl ist zu groß.');
          }
          limits.grow(bits.toInt() ~/ 16);
        }
        return x == BigInt.zero || x == BigInt.one
            ? (y == BigInt.zero ? 1 : _norm(x))
            : x == -BigInt.one
            ? (y.isEven ? 1 : -1)
            : _norm(x.pow(y.toInt()));
    }
    fail('TypeError', "unsupported operand type(s) for $op: 'int' and 'int'");
  }

  /// The nearest number to a fraction of large whole numbers.
  double _divide(BigInt x, BigInt y) {
    final negative = x.isNegative != y.isNegative;
    x = x.abs();
    y = y.abs();
    final shift = 66 - (x.bitLength - y.bitLength);
    final top = shift > 0 ? x << shift : x,
        bottom = shift < 0 ? y << -shift : y;
    var whole = top ~/ bottom;
    if (whole * bottom != top) whole |= BigInt.one;
    // Rounding once to 53 bits, the last bit says whether there was more.
    final extra = whole.bitLength - 53;
    final half = BigInt.one << (extra - 1);
    final low = whole & ((BigInt.one << extra) - BigInt.one);
    whole >>= extra;
    if (low > half || low == half && whole.isOdd) whole += BigInt.one;
    final result = whole.toDouble() * math.pow(2.0, extra - shift);
    if (result.isInfinite) {
      fail('OverflowError', 'integer division result too large for a float');
    }
    return negative ? -result : result;
  }

  // ----------------------------------------------------------------- Text

  String str(Object? value) => switch (value) {
    final String text => text,
    PyObj() => _objectText(value, false),
    _ => repr(value),
  };

  String _objectText(PyObj value, bool exact) {
    for (final name in [if (!exact) '__str__', '__repr__']) {
      if (value.type.find(name) != null) {
        final text = invoke(value, name);
        if (text is String) return text;
        fail('TypeError', '$name returned non-string (type ${typeName(text)})');
      }
    }
    return _plain(value, exact);
  }

  String _plain(Object? value, [bool exact = false]) {
    if (value is PyObj && value.values['args'] is PyTuple) {
      final args = value.values['args']! as PyTuple;
      if (exact) {
        return '${value.type.name}(${args.items.map(repr).join(', ')})';
      }
      return switch (args.items) {
        [] => '',
        // The key itself, as it stands in the program.
        [final one] => value.type.name == 'KeyError' ? repr(one) : str(one),
        _ => repr(args),
      };
    }
    return '<${value is PyObj ? '__main__.${value.type.name}' : typeName(value)} object>';
  }

  final _writing = <Object?>[];

  String repr(Object? value) {
    switch (value) {
      case null:
        return 'None';
      case true:
        return 'True';
      case false:
        return 'False';
      case double():
        return _floatText(value);
      case int() || BigInt():
        return '$value';
      case String():
        return _quoted(value);
      case PyObj():
        return _objectText(value, true);
      case PyFunc(:final name):
        return '<function $name>';
      case Bound():
        return '<bound method>';
      case PyClass(:final name):
        return "<class '${_errors[name] == value || _ownTypes.contains(name) ? '' : '__main__.'}$name'>";
      case Builtin(:final name):
        return _types.contains(name)
            ? "<class '$name'>"
            : '<built-in function $name>';
      case PyModule(:final name):
        return "<module '$name'>";
      case PyRange(:final start, :final stop, :final step):
        return 'range($start, $stop${step == 1 ? '' : ', $step'})';
      case PyIter():
        return '<generator object>';
    }
    // A list that holds itself.
    if (_writing.any((e) => identical(e, value))) {
      return value is List ? '[...]' : '{...}';
    }
    if (_writing.length > 100) {
      fail('RecursionError', 'maximum recursion depth exceeded');
    }
    _writing.add(value);
    try {
      String all(Iterable<Object?> items) => items.map(repr).join(', ');
      return switch (value) {
        final List<Object?> list => '[${all(list)}]',
        PyTuple(items: [final one]) => '(${repr(one)},)',
        PyTuple(:final items) => '(${all(items)})',
        final Set<Object?> set => set.isEmpty ? 'set()' : '{${all(set)}}',
        PyDict(counts: true) =>
          value.map.isEmpty
              ? 'Counter()'
              : 'Counter({${_pairs(_common(this, value))}})',
        PyDict(missing: != null) =>
          'defaultdict(..., {${_pairs(value.map.entries)}})',
        PyDict(:final map) => '{${_pairs(map.entries)}}',
        PyView(:final name, :final read) => '$name([${all(read())}])',
        _ => '<${typeName(value)}>',
      };
    } finally {
      _writing.removeLast();
    }
  }

  String _pairs(Iterable<MapEntry<Object?, Object?>> entries) =>
      [for (final e in entries) '${repr(e.key)}: ${repr(e.value)}'].join(', ');

  static String _quoted(String text) {
    final quote = text.contains("'") && !text.contains('"') ? '"' : "'";
    final result = StringBuffer(quote);
    for (final rune in text.runes) {
      final char = String.fromCharCode(rune);
      result.write(switch (char) {
        '\n' => r'\n',
        '\t' => r'\t',
        '\r' => r'\r',
        r'\' => r'\\',
        _ when char == quote => '\\$quote',
        _ when rune < 32 || rune == 127 =>
          '\\x${rune.toRadixString(16).padLeft(2, '0')}',
        _ => char,
      });
    }
    return '$result$quote';
  }

  static String _floatText(double value) {
    if (value.isNaN) return 'nan';
    if (value.isInfinite) return value < 0 ? '-inf' : 'inf';
    final sign = value.isNegative ? '-' : '';
    if (value == 0) return '${sign}0.0';
    final (digits, exponent) = shortest(value);
    if (exponent < -4 || exponent >= 16) {
      final mark =
          '${exponent < 0 ? '-' : '+'}'
          '${exponent.abs().toString().padLeft(2, '0')}';
      return '$sign${digits[0]}'
          '${digits.length > 1 ? '.${digits.substring(1)}' : ''}e$mark';
    }
    if (exponent < 0) return '${sign}0.${'0' * (-exponent - 1)}$digits';
    final whole = digits.padRight(exponent + 1, '0');
    final rest = whole.substring(exponent + 1);
    return '$sign${whole.substring(0, exponent + 1)}.${rest.isEmpty ? '0' : rest}';
  }

  String fill(_Text text, Env env) {
    final result = StringBuffer();
    for (final part in text.parts) {
      if (part is! _Hole) {
        result.write(part);
        continue;
      }
      var value = part.value(env);
      if (part.show == 'r' || part.show == 'a') value = repr(value);
      if (part.show == 's') value = str(value);
      final spec = part.spec == null ? '' : fill(part.spec!, env);
      result.write(formatted(this, value, spec));
    }
    limits.grow(result.length ~/ 64);
    return '$result';
  }

  PyModule module(String name) {
    final make = _modules[name];
    if (make == null) {
      final names = _modules.keys.where((e) => !e.contains('.')).toList()
        ..sort();
      throw Halt(
        'Das Modul „$name“ gibt es hier nicht. Es gibt: ${names.join(', ')}.',
      );
    }
    return PyModule(name, make(this));
  }
}

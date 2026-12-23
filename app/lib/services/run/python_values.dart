part of 'python.dart';

class PyTuple(final List<Object?> items);

class PyRange(final int start, final int stop, final int step) {
  int get length => step > 0
      ? (stop > start ? (stop - start + step - 1) ~/ step : 0)
      : (start > stop ? (start - stop - step - 1) ~/ -step : 0);
  Iterable<Object?> get items =>
      Iterable.generate(length, (i) => start + i * step);
}

/// The keys, values or pairs of a dictionary.
class PyView(final String name, final Iterable<Object?> Function() read);

class PyIter(final Iterator<Object?> iterator);

class PyDict {
  final Map<Object?, Object?> map = _hashed();

  /// Makes the value of a missing key, for `defaultdict` and `Counter`.
  Object? Function()? missing;
  bool counts = false;
}

LinkedHashMap<Object?, Object?> _hashed() =>
    LinkedHashMap(equals: _same, hashCode: _hash);
Set<Object?> _hashedSet([Iterable<Object?> items = const []]) =>
    LinkedHashSet<Object?>(equals: _same, hashCode: _hash)..addAll(items);

/// The program that is running, for the methods `__eq__` and `__hash__`.
late Python _py;

bool _same(Object? a, Object? b) => _py.equal(a, b);
int _hash(Object? value) => switch (value) {
  true => 1.hashCode,
  false => 0.hashCode,
  final double d when d.isFinite && d == d.truncateToDouble() =>
    d.abs() < 9e15 ? d.toInt().hashCode : BigInt.from(d).hashCode,
  final PyTuple t => Object.hashAll(t.items.map(_hash)),
  List() || PyDict() || Set<Object?>() => _py.fail(
    'TypeError',
    "unhashable type: '${_py.typeName(value)}'",
  ),
  final PyObj o when o.type.find('__hash__') != null =>
    _py.invoke(o, '__hash__').hashCode,
  final PyObj o when o.type.find('__eq__') != null => _py.fail(
    'TypeError',
    "unhashable type: '${o.type.name}'",
  ),
  _ => value.hashCode,
};

typedef Call = Object? Function(List<Object?> args, Map<String, Object?> named);

class Builtin(final String name, final Call call);

class PyModule(final String name, final Map<String, Object?> values);

class _Param(final String name, final Ev? initial, final int stars);

class PyFunc {
  final String name;
  final List<_Param> params;
  final List<Object?> defaults;
  final Object? Function(Env env) body;
  final Env home;
  final Set<String> locals;
  PyClass? owner;
  PyFunc(
    this.name,
    this.params,
    this.defaults,
    this.body,
    this.home,
    this.locals,
  );
}

class Bound(final Object? self, final Object? function);

class PyProperty(final Object? getter, final Object? setter);

class PyStatic(final Object? function, final bool ofClass);

class PyClass {
  final String name;
  final List<PyClass> bases;
  final Map<String, Object?> values;
  final Call? make;
  PyClass(this.name, this.bases, this.values, [this.make]);

  late final List<PyClass> order = _order();
  List<PyClass> _order() {
    // The order of Python: a class stands before its bases, and bases keep
    // their order.
    final lists = [
      for (final base in bases) [...base.order],
      [...bases],
    ];
    final result = [this];
    while (lists.any((e) => e.isNotEmpty)) {
      final next = lists
          .where((e) => e.isNotEmpty)
          .map((e) => e.first)
          .where((c) => !lists.any((e) => e.skip(1).contains(c)))
          .firstOrNull;
      if (next == null) {
        _py.fail('TypeError', 'Cannot create a consistent method order');
      }
      result.add(next);
      for (final list in lists) {
        if (list.isNotEmpty && identical(list.first, next)) list.removeAt(0);
      }
    }
    return result;
  }

  Object? find(String name) {
    for (final type in order) {
      if (type.values.containsKey(name)) return type.values[name] ?? _none;
    }
    return null;
  }

  bool isA(PyClass other) => order.contains(other);
}

/// Stands for a stored None while looking something up.
const _none = Object();

class PyObj(final PyClass type) {
  final Map<String, Object?> values = {};
}

class PySuper(final Object? self, final PyClass type, final PyClass after);

class PyError(final PyObj value) implements Exception {
  int? line;
}

class Env {
  final Map<String, Object?> vars = {};
  final Env? parent;
  final Python py;

  /// The names a function writes. Reading them early is a mistake.
  final Set<String> locals;
  final PyClass? owner;
  Set<String> globals = const {}, outer = const {};
  Env(this.py, this.parent, [this.locals = const {}, this.owner]);

  Env get root {
    var env = this;
    while (env.parent != null) {
      env = env.parent!;
    }
    return env;
  }

  Object? read(String name) {
    if (globals.contains(name)) return root.read(name);
    for (Env? env = this; env != null; env = env.parent) {
      final value = env.vars[name];
      if (value != null || env.vars.containsKey(name)) return value;
      if (env.locals.contains(name)) {
        py.fail(
          'UnboundLocalError',
          "cannot access local variable '$name' where it is not associated "
              'with a value',
        );
      }
    }
    final value = py.builtins[name];
    if (value != null) return value;
    final gone = py.gone[name];
    if (gone != null) throw Halt(gone);
    py.fail('NameError', "name '$name' is not defined");
  }

  void write(String name, Object? value) {
    if (globals.contains(name)) {
      root.vars[name] = value;
      return;
    }
    if (outer.contains(name)) {
      for (var env = parent; env != null; env = env.parent) {
        if (env.vars.containsKey(name)) {
          env.vars[name] = value;
          return;
        }
      }
    }
    vars[name] = value;
  }

  void delete(String name) {
    final env = globals.contains(name) ? root : this;
    if (!env.vars.containsKey(name)) {
      py.fail('NameError', "name '$name' is not defined");
    }
    env.vars.remove(name);
  }
}

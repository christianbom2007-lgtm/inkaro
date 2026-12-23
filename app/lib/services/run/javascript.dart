import 'dart:collection';
import 'dart:convert';
import 'dart:math' as math;

import 'package:butterfly/services/run/limits.dart';

part 'javascript_inspect.dart';
part 'javascript_library.dart';
part 'javascript_parser.dart';

/// `null`. What Dart calls null is `undefined` here.
const jsNull = _Null();

class _Null {
  const _Null();
}

/// A gap in an array.
const _hole = _Hole();

class _Hole {
  const _Hole();
}

class JsSymbol(final String? name);

class _Accessor(final JsFunc? getter, final JsFunc? setter);

class JsObj {
  JsObj? proto;
  final props = <Object, Object?>{};

  /// Names that a loop does not see.
  Set<Object>? hidden;

  /// 1 takes no new names, 2 loses none, 3 never changes.
  int locked = 0;
  JsObj(this.proto);
}

class JsArray(super.proto, final List<Object?> items) extends JsObj;

class JsMap(super.proto) extends JsObj {
  final Map<Object?, Object?> map = LinkedHashMap(
    equals: _sameKey,
    hashCode: (e) => e == 0 ? 0 : e.hashCode,
  );
}

class JsSet(super.proto) extends JsMap;

class JsRegex(super.proto, final RegExp pattern, final String flags)
    extends JsObj {
  double last = 0;
}

class JsDate(super.proto, var DateTime? time) extends JsObj;

class JsIter(super.proto, final Iterator<Object?> iterator) extends JsObj;

/// A number, text or truth value made with `new`.
class JsBox(super.proto, final Object? value) extends JsObj;

typedef Native = Object? Function(Object? self, List<Object?> args);

class JsFunc extends JsObj {
  final String name;
  final int length;
  final Native? native;

  /// How a built-in type makes an object. [target] is the class asked for.
  Object? Function(List<Object?> args, JsFunc target)? make;
  _Code? code;
  Env? scope;
  JsObj? home;
  bool isClass = false, makes = false, parent = false;
  List<(Object, JsFunc?)> fields = const [];
  JsFunc(super.proto, this.name, this.length, this.native);
}

class JsError(final Object? value, final int line) implements Exception;

class _Var {
  Object? value;
  final bool constant;
  bool ready;
  _Var(this.value, {this.constant = false, this.ready = true});
  void start(Object? value) {
    this.value = value;
    ready = true;
  }
}

/// One call of a function.
class _Call {
  final JsFunc? function, target;
  Object? value;
  bool ready;
  _Call(this.function, this.target, this.value, {this.ready = true});
}

class Env {
  final Env? parent;
  final _Call? frame;
  final vars = <String, _Var>{};
  Env(Env this.parent) : frame = parent.frame;
  Env.call(this.parent, this.frame);

  Object? get self {
    final frame = this.frame;
    if (frame == null) return null;
    if (!frame.ready) {
      _js.fail(
        'ReferenceError',
        "Must call super constructor in derived class before accessing 'this' "
            'or returning from derived constructor',
      );
    }
    return frame.value;
  }

  _Var? find(String name) {
    for (Env? env = this; env != null; env = env.parent) {
      final found = env.vars[name];
      if (found != null) return found;
    }
    return null;
  }

  Object? read(String name) {
    final found = find(name);
    if (found != null) {
      if (found.ready) return found.value;
      _js.fail('ReferenceError', "Cannot access '$name' before initialization");
    }
    final global = _js.globals[name];
    if (global != null || _js.globals.containsKey(name)) return global;
    if (Js.gone[name] case final why?) throw Halt(why, _js.line);
    _js.fail('ReferenceError', '$name is not defined');
  }

  void write(String name, Object? value) {
    final found = find(name);
    if (found == null) {
      // Without „let“ it lands outside, as it always did.
      _js.globals[name] = value;
      return;
    }
    if (!found.ready) {
      _js.fail('ReferenceError', "Cannot access '$name' before initialization");
    }
    if (found.constant) {
      _js.fail('TypeError', 'Assignment to constant variable.');
    }
    found.value = value;
  }
}

/// The program that is running.
late Js _js;

/// Runs small programs in JavaScript. Like the one for Python this is a
/// language of its own that knows nothing but the values of the program.
class Js {
  final Limits limits;
  int line = 0;
  Object? caught;

  final objectProto = JsObj(null);
  late final functionProto = JsObj(objectProto),
      arrayProto = JsObj(objectProto),
      stringProto = JsObj(objectProto),
      numberProto = JsObj(objectProto),
      booleanProto = JsObj(objectProto),
      bigProto = JsObj(objectProto),
      symbolProto = JsObj(objectProto),
      mapProto = JsObj(objectProto),
      setProto = JsObj(objectProto),
      errorProto = JsObj(objectProto),
      regexProto = JsObj(objectProto),
      dateProto = JsObj(objectProto),
      iterProto = JsObj(objectProto);
  final errors = <String, JsFunc>{};
  final globals = <String, Object?>{};

  /// What waits to be run later, with its time.
  final _later =
      <({double at, int id, JsFunc run, List<Object?> args, double? every})>[];
  int _ids = 0;
  double _clock = 0;
  int _indent = 0;

  static final iterator = JsSymbol('Symbol.iterator'),
      toPrimitive = JsSymbol('Symbol.toPrimitive'),
      tag = JsSymbol('Symbol.toStringTag');

  static const gone = {
    'window': 'Es gibt hier keine Webseite, also auch kein window.',
    'document': 'Es gibt hier keine Webseite, also auch kein document.',
    'localStorage': 'Programme können sich hier nichts dauerhaft merken.',
    'fetch': 'Programme kommen hier nicht ins Netz.',
    'XMLHttpRequest': 'Programme kommen hier nicht ins Netz.',
    'WebSocket': 'Programme kommen hier nicht ins Netz.',
    'process': 'Programme kommen hier nicht an das Gerät.',
    'module': 'Module gibt es hier nicht.',
    'exports': 'Module gibt es hier nicht.',
    'eval': 'eval() gibt es hier nicht.',
    'Function': 'Function() gibt es hier nicht.',
    'Proxy': 'Proxy gibt es hier nicht.',
    'prompt':
        'prompt() gibt es hier nicht. Schreib den Wert fest ins Programm.',
    'confirm':
        'confirm() gibt es hier nicht. Schreib den Wert fest ins Programm.',
    'queueMicrotask': 'queueMicrotask() gibt es hier nicht.',
  };

  Js(this.limits) {
    _js = this;
    _library(this);
  }

  void run(String source) {
    final program = _Parser(_Lexer(source.replaceAll('\r\n', '\n')).read())
        .program();
    final env = Env.call(null, _Call(null, null, null));
    for (final name in program.frame.vars) {
      env.vars[name] = _Var(null);
    }
    program.scope.fill(env);
    try {
      _Parser._runAll(program.body, env);
      while (_later.isNotEmpty) {
        _later.sort(
          (a, b) => a.at == b.at ? a.id - b.id : a.at.compareTo(b.at),
        );
        final next = _later.removeAt(0);
        _clock = next.at;
        limits.grow(1);
        if (next.every case final every?) {
          _later.add((
            at: next.at + math.max(1, every),
            id: next.id,
            run: next.run,
            args: next.args,
            every: every,
          ));
        }
        call(next.run, null, next.args);
      }
    } on JsError catch (error) {
      final value = error.value;
      throw Halt(
        value is JsObj && isError(value)
            ? errorText(value)
            : 'Uncaught ${inspect(value)}',
        error.line,
      );
    } on Halt catch (halt) {
      if (halt.line != null) rethrow;
      throw Halt(halt.message, line);
    } on StackOverflowError {
      final value = tooDeep();
      throw Halt(errorText(value.value! as JsObj), value.line);
    }
  }

  // --------------------------------------------------------------- Making

  JsObj object() {
    limits.grow(16);
    return JsObj(objectProto);
  }

  JsArray array(List<Object?> items) {
    limits.grow(items.length + 16);
    return JsArray(arrayProto, items);
  }

  JsRegex regex(String pattern, String flags) {
    try {
      return JsRegex(
        regexProto,
        RegExp(
          pattern,
          caseSensitive: !flags.contains('i'),
          multiLine: flags.contains('m'),
          dotAll: flags.contains('s'),
          unicode: flags.contains('u') || flags.contains('v'),
        ),
        flags,
      );
    } on FormatException {
      fail('SyntaxError', 'Invalid regular expression: /$pattern/: ');
    }
  }

  JsFunc function(_Code code, Env scope) {
    limits.grow(1);
    final result = JsFunc(functionProto, code.name, code.length, null)
      ..code = code
      ..scope = scope;
    if (!code.arrow && !code.method) {
      result
        ..makes = true
        ..hidden = {'prototype'}
        ..props['prototype'] = (object()
          ..props['constructor'] = result
          ..hidden = {'constructor'});
    }
    return result;
  }

  JsError error(String type, String message) {
    final value = JsObj(errors[type]!.props['prototype'] as JsObj?)
      ..props['message'] = message
      ..hidden = {'message', 'stack'};
    return JsError(value, line);
  }

  Never fail(String type, String message) => throw error(type, message);
  JsError tooDeep() {
    limits.depth = 0;
    return error('RangeError', 'Maximum call stack size exceeded');
  }

  bool isError(JsObj value) {
    for (JsObj? at = value; at != null; at = at.proto) {
      if (identical(at, errorProto)) return true;
    }
    return false;
  }

  String errorText(JsObj value) {
    final name = str(get(value, 'name')), message = str(get(value, 'message'));
    return message.isEmpty
        ? name
        : (name.isEmpty ? message : '$name: $message');
  }

  // --------------------------------------------------------------- Calling

  Object? call(Object? function, Object? self, List<Object?> args) {
    if (function is! JsFunc) {
      fail('TypeError', '${inspect(function)} is not a function');
    }
    final native = function.native;
    if (native != null) return native(self, args);
    if (function.isClass) {
      fail(
        'TypeError',
        "Class constructor ${function.name} cannot be invoked without 'new'",
      );
    }
    return _run(
      function,
      function.code!.arrow
          ? function.scope!.frame
          : _Call(function, null, self),
      args,
    );
  }

  Object? _run(JsFunc function, _Call? frame, List<Object?> args) {
    if (++limits.depth > Limits.deepest) throw tooDeep();
    final depth = limits.depth;
    try {
      final code = function.code!, env = Env.call(function.scope, frame);
      final vars = env.vars;
      if (code.frame.arguments && !code.arrow) {
        vars['arguments'] = _Var(array([...args]));
      }
      for (final (i, (put, initial)) in code.params.indexed) {
        var value = i < args.length ? args[i] : null;
        if (value == null && initial != null) value = initial(env);
        put(env, value);
      }
      code.rest?.call(
        env,
        array(
          args.length > code.params.length
              ? args.sublist(code.params.length)
              : [],
        ),
      );
      for (final name in code.frame.vars) {
        vars[name] ??= _Var(null);
      }
      code.scope.fill(env);
      if (code.value case final value?) return value(env);
      for (final run in code.body) {
        final signal = run(env);
        if (signal is _Result) return signal.value;
      }
      return null;
    } finally {
      limits.depth = depth - 1;
    }
  }

  Object? construct(JsFunc function, List<Object?> args, JsFunc target) {
    if (function.make case final make?) return make(args, target);
    limits.grow(16);
    if (function.parent) {
      final frame = _Call(function, target, null, ready: false);
      if (function.code == null) {
        final parent = function.proto;
        if (parent is! JsFunc) {
          fail('TypeError', 'Super constructor null is not a constructor');
        }
        final made = construct(parent, args, target);
        fillFields(function, made);
        return made;
      }
      final result = _run(function, frame, args);
      if (result is JsObj) return result;
      return Env.call(null, frame).self;
    }
    final prototype = get(target, 'prototype');
    final made = JsObj(prototype is JsObj ? prototype : objectProto);
    fillFields(function, made);
    if (function.code == null) return made;
    final result = _run(function, _Call(function, target, made), args);
    return result is JsObj ? result : made;
  }

  void fillFields(JsFunc type, Object? made) {
    for (final (key, value) in type.fields) {
      (made! as JsObj).props[key] = value == null
          ? null
          : _run(value, _Call(value, null, made), const []);
      if (key is String && key.startsWith('#')) {
        ((made as JsObj).hidden ??= {}).add(key);
      }
    }
  }

  // ------------------------------------------------------------ Attributes

  JsObj? _protoOf(Object? value) => switch (value) {
    final JsObj object => object.proto,
    String() => stringProto,
    double() => numberProto,
    bool() => booleanProto,
    BigInt() => bigProto,
    JsSymbol() => symbolProto,
    _ => null,
  };

  Object key(Object? value) => switch (value) {
    final String text => text,
    final JsSymbol symbol => symbol,
    _ => switch (primitive(value, 'string')) {
      final JsSymbol symbol => symbol,
      final plain => str(plain),
    },
  };

  static int? _index(Object? key) {
    if (key is double) {
      final whole = key.toInt();
      return whole >= 0 && whole == key ? whole : null;
    }
    if (key is! String || key.isEmpty || key.length > 10) return null;
    final first = key.codeUnitAt(0) ^ 48;
    if (first > 9 || first == 0 && key.length > 1) return null;
    return int.tryParse(key);
  }

  Object? get(Object? object, Object? at, [String? text]) {
    if (object is JsArray) {
      final index = at is double || at is String ? _index(at) : null;
      if (index != null) {
        if (index >= object.items.length) return null;
        final value = object.items[index];
        return identical(value, _hole) ? null : value;
      }
      if (at == 'length') return object.items.length.toDouble();
    } else if (object is String) {
      final index = _index(at);
      if (index != null) {
        return index < object.length ? object[index] : null;
      }
      if (at == 'length') return object.length.toDouble();
    } else if (object == null || identical(object, jsNull)) {
      final name = key(at);
      fail(
        'TypeError',
        'Cannot read properties of ${str(object)} (reading '
            "'${name is JsSymbol ? 'Symbol(${name.name})' : name}')",
      );
    }
    final name = at is String ? at : key(at);
    if (object is JsObj) {
      if (object is JsFunc && !object.props.containsKey(name)) {
        if (name == 'name') return object.name;
        if (name == 'length') return object.length.toDouble();
      }
      if (object is JsRegex && name == 'lastIndex') return object.last;
      if (name == '__proto__') return object.proto ?? jsNull;
      if (name is String && name.startsWith('#') && !_hasKey(object, name)) {
        fail(
          'TypeError',
          'Cannot read private member $name from an object whose class did '
              'not declare it',
        );
      }
      return find(object, name, object);
    }
    return find(_protoOf(object), name, object);
  }

  Object? find(JsObj? from, Object name, Object? self) {
    for (JsObj? at = from; at != null; at = at.proto) {
      final value = at.props[name];
      if (value != null) {
        if (value is! _Accessor) return value;
        final getter = value.getter;
        return getter == null ? null : call(getter, self, const []);
      }
      if (at.props.containsKey(name)) return null;
    }
    return null;
  }

  static bool _hasKey(JsObj object, Object name) {
    for (JsObj? at = object; at != null; at = at.proto) {
      if (at.props.containsKey(name)) return true;
    }
    return false;
  }

  void set(Object? object, Object? at, Object? value) {
    if (object is JsArray && object.locked == 0) {
      final index = _index(at);
      if (index != null) {
        final items = object.items;
        if (index < items.length) {
          items[index] = value;
        } else {
          _reach(items, index);
          items.add(value);
        }
        return;
      }
      if (at == 'length') {
        final length = number(value);
        if (length < 0 || length != length.truncateToDouble()) {
          fail('RangeError', 'Invalid array length');
        }
        final count = length.toInt();
        if (count < object.items.length) {
          object.items.length = count;
        } else {
          _reach(object.items, count);
        }
        return;
      }
    }
    if (object is! JsObj) {
      if (object == null || identical(object, jsNull)) {
        fail(
          'TypeError',
          'Cannot set properties of ${str(object)} '
              "(setting '${key(at)}')",
        );
      }
      return;
    }
    final name = at is String ? at : key(at);
    for (JsObj? from = object; from != null; from = from.proto) {
      final old = from.props[name];
      if (old is _Accessor) {
        // Without a way to write, nothing happens, except in a class.
        if (old.setter != null) {
          call(old.setter, object, [value]);
        } else if (object.proto?.props['constructor'] case JsFunc(
          isClass: true,
        )) {
          fail(
            'TypeError',
            'Cannot set property $name of ${_tag(object)} which has only a '
                'getter',
          );
        }
        return;
      }
      if (old != null) break;
    }
    if (object is JsRegex && name == 'lastIndex') {
      object.last = number(value);
      return;
    }
    if (name == '__proto__') {
      object.proto = value is JsObj ? value : null;
      return;
    }
    if (object.locked > 0 &&
        (object.locked == 3 || !object.props.containsKey(name))) {
      return;
    }
    if (!object.props.containsKey(name)) limits.grow(1);
    object.props[name] = value;
  }

  void _reach(List<Object?> items, int length) {
    limits.grow(length - items.length);
    while (items.length < length) {
      items.add(_hole);
    }
  }

  bool remove(Object? object, Object? at) {
    if (object is! JsObj) return true;
    if (object.locked > 1) return false;
    final index = object is JsArray ? _index(at) : null;
    if (index != null) {
      final items = (object as JsArray).items;
      if (index < items.length) items[index] = _hole;
      return true;
    }
    object.props.remove(key(at));
    return true;
  }

  bool has(Object? object, Object? at) {
    if (object is! JsObj) {
      fail(
        'TypeError',
        "Cannot use 'in' operator to search for '${str(at)}' in "
            '${str(object)}',
      );
    }
    return hasOwn(object, at) ||
        object.proto != null && _hasKey(object.proto!, key(at));
  }

  bool hasOwn(Object? object, Object? at) {
    final index = _index(at);
    if (object is String) return index != null && index < object.length;
    if (object is JsArray) {
      if (index != null) {
        return index < object.items.length &&
            !identical(object.items[index], _hole);
      }
      if (at == 'length') return true;
    }
    return object is JsObj && object.props.containsKey(key(at));
  }

  /// The names of an object that a loop sees, numbers first.
  List<String> keys(Object? object) {
    final result = <String>[];
    if (object is JsArray) {
      for (var i = 0; i < object.items.length; i++) {
        if (!identical(object.items[i], _hole)) result.add('$i');
      }
    } else if (object is String) {
      return [for (var i = 0; i < object.length; i++) '$i'];
    }
    if (object is! JsObj) return result;
    final numbers = <int>[], names = <String>[];
    for (final key in object.props.keys) {
      if (key is! String || object.hidden?.contains(key) == true) continue;
      final index = _index(key);
      index == null ? names.add(key) : numbers.add(index);
    }
    numbers.sort();
    return result
      ..addAll(numbers.map((e) => '$e'))
      ..addAll(names);
  }

  List<Object?> allKeys(Object? object) {
    final result = <String>{...keys(object)};
    for (var at = _protoOf(object); at != null; at = at.proto) {
      result.addAll(keys(at));
    }
    return [...result];
  }

  // ---------------------------------------------------------------- Values

  Iterable<Object?> iterate(Object? value) {
    switch (value) {
      case final JsArray list:
        return _living(list.items);
      case final String text:
        return text.runes.map(String.fromCharCode);
      case final JsSet set:
        return _entries(set.map).map((e) => e.key);
      case final JsMap map:
        return _entries(map.map).map((e) => array([e.key, e.value]));
      case final JsIter iter:
        return _rest(iter.iterator);
      case final JsObj object:
        final make = find(object, iterator, object);
        if (make is JsFunc) {
          final made = call(make, object, const []);
          return made is JsIter ? _rest(made.iterator) : _steps(made);
        }
    }
    fail('TypeError', '${_shown(value)} is not iterable');
  }

  String _shown(Object? value) => value is JsObj
      ? (value is JsFunc ? inspect(value) : 'object')
      : (value is String ? '"$value"' : '${typeOf(value)} ${str(value)}')
            .replaceFirst(RegExp('^undefined '), '')
            .replaceFirst(RegExp('^object '), 'object ');

  static Iterable<Object?> _living(List<Object?> items) sync* {
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      yield identical(item, _hole) ? null : item;
    }
  }

  static Iterable<MapEntry<Object?, Object?>> _entries(
    Map<Object?, Object?> map,
  ) sync* {
    final done = <Object?>{};
    while (true) {
      final rest = [
        for (final key in map.keys)
          if (!done.contains(key)) key,
      ];
      if (rest.isEmpty) return;
      for (final key in rest) {
        done.add(key);
        if (map.containsKey(key)) yield MapEntry(key, map[key]);
      }
    }
  }

  static Iterable<Object?> _rest(Iterator<Object?> iterator) sync* {
    while (iterator.moveNext()) {
      yield iterator.current;
    }
  }

  Iterable<Object?> _steps(Object? iterator) sync* {
    final next = get(iterator, 'next');
    while (true) {
      final step = call(next, iterator, const []);
      if (step is! JsObj) {
        fail('TypeError', 'Iterator result ${str(step)} is not an object');
      }
      if (truth(get(step, 'done'))) return;
      yield get(step, 'value');
    }
  }

  static String typeOf(Object? value) => switch (value) {
    null => 'undefined',
    double() => 'number',
    String() => 'string',
    bool() => 'boolean',
    BigInt() => 'bigint',
    JsSymbol() => 'symbol',
    JsFunc() => 'function',
    _ => 'object',
  };

  bool truth(Object? value) => switch (value) {
    final bool value => value,
    null || _Null() => false,
    final double value => value != 0 && !value.isNaN,
    final String text => text.isNotEmpty,
    final BigInt value => value != BigInt.zero,
    _ => true,
  };

  Object? primitive(Object? value, [String hint = 'default']) {
    if (value is! JsObj) return value;
    final own = find(value, toPrimitive, value);
    if (own is JsFunc) return call(own, value, [hint]);
    if (value is JsDate && hint == 'default') hint = 'string';
    for (final name
        in hint == 'string'
            ? const ['toString', 'valueOf']
            : const ['valueOf', 'toString']) {
      final method = find(value, name, value);
      if (method is! JsFunc) continue;
      final result = call(method, value, const []);
      if (result is! JsObj) return result;
    }
    fail('TypeError', 'Cannot convert object to primitive value');
  }

  static final _numeric = RegExp(
    r'^[+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?$',
  );

  double number(Object? value) {
    switch (value) {
      case final double value:
        return value;
      case null:
        return double.nan;
      case _Null():
        return 0;
      case final bool value:
        return value ? 1 : 0;
      case final String text:
        final clean = text.trim();
        if (clean.isEmpty) return 0;
        if (_numeric.hasMatch(clean)) {
          return double.parse(
            clean
                .replaceFirst(RegExp(r'\.(?=$|[eE])'), '.0')
                .replaceFirst(RegExp(r'(?<!\d)\.'), '0.'),
          );
        }
        final special = RegExp(
          r'^(?:([+-]?)Infinity|0([xXbBoO])([\da-fA-F]+))$',
        ).firstMatch(clean);
        if (special == null) return double.nan;
        if (special[2] == null) {
          return special[1] == '-' ? double.negativeInfinity : double.infinity;
        }
        return BigInt.tryParse(
              special[3]!,
              radix: switch (special[2]!.toLowerCase()) {
                'x' => 16,
                'b' => 2,
                _ => 8,
              },
            )?.toDouble() ??
            double.nan;
      case BigInt():
        fail('TypeError', 'Cannot convert a BigInt value to a number');
      case JsSymbol():
        fail('TypeError', 'Cannot convert a Symbol value to a number');
    }
    return number(primitive(value, 'number'));
  }

  int whole(Object? value) {
    final result = number(value);
    if (result.isNaN) return 0;
    return result.clamp(-9e15, 9e15).toInt();
  }

  String str(Object? value) => switch (value) {
    final String text => text,
    null => 'undefined',
    _Null() => 'null',
    final double value => numberText(value),
    bool() || BigInt() => '$value',
    JsSymbol() => fail(
      'TypeError',
      'Cannot convert a Symbol value to a string',
    ),
    _ => str(primitive(value, 'string')),
  };

  static String numberText(double value) {
    if (value == 0) return '0';
    final text = '$value';
    return text.endsWith('.0') ? text.substring(0, text.length - 2) : text;
  }

  static bool same(Object? a, Object? b) =>
      identical(a, b) && (a is! double || !a.isNaN) ||
      switch (a) {
        double() || String() || bool() || BigInt() => a == b,
        _ => false,
      };

  bool loose(Object? a, Object? b) {
    final none = a == null || a == jsNull, other = b == null || b == jsNull;
    if (none || other) return none && other;
    if (typeOf(a) == typeOf(b) || a is JsObj && b is JsObj) return same(a, b);
    if (a is JsObj) return loose(primitive(a), b);
    if (b is JsObj) return loose(a, primitive(b));
    if (a is JsSymbol || b is JsSymbol) return false;
    double of(Object? value) =>
        value is BigInt ? value.toDouble() : number(value);
    return of(a) == of(b);
  }

  bool isInstance(Object? value, Object? type, String text) {
    if (type is! JsFunc) {
      fail('TypeError', "Right-hand side of 'instanceof' is not callable");
    }
    final proto = get(type, 'prototype');
    if (value is! JsObj) return false;
    for (var at = value.proto; at != null; at = at.proto) {
      if (identical(at, proto)) return true;
    }
    return false;
  }

  bool less(String op, Object? a, Object? b) {
    if (a is! double || b is! double) {
      a = primitive(a, 'number');
      b = primitive(b, 'number');
      if (a is String && b is String) {
        final order = a.compareTo(b);
        return switch (op) {
          '<' => order < 0,
          '>' => order > 0,
          '<=' => order <= 0,
          _ => order >= 0,
        };
      }
      if (a is BigInt && b is BigInt) {
        final order = a.compareTo(b);
        return switch (op) {
          '<' => order < 0,
          '>' => order > 0,
          '<=' => order <= 0,
          _ => order >= 0,
        };
      }
      a = a is BigInt ? a.toDouble() : number(a);
      b = b is BigInt ? b.toDouble() : number(b);
    }
    return switch (op) {
      '<' => a < b,
      '>' => a > b,
      '<=' => a <= b,
      _ => a >= b,
    };
  }

  /// The lowest 32 bits, with a sign.
  int bits(double value) {
    if (!value.isFinite) return 0;
    if (value.abs() < 9e15) return value.toInt().toSigned(32);
    return BigInt.from(value).toSigned(32).toInt();
  }

  Object? step(Object? old, double by) {
    if (old is double) return old + by;
    old = primitive(old, 'number');
    return old is BigInt ? old + BigInt.from(by) : number(old) + by;
  }

  Object? unary(String op, Object? value) {
    if (value is double) {
      if (op == '-') return -value;
      if (op == '+') return value;
    }
    value = primitive(value, 'number');
    if (value is BigInt && op != '+') return op == '-' ? -value : ~value;
    final plain = number(value);
    return switch (op) {
      '-' => -plain,
      '+' => plain,
      _ => (~bits(plain)).toDouble(),
    };
  }

  Object? binary(String op, Object? a, Object? b) {
    if (op == '+') {
      a = primitive(a);
      b = primitive(b);
      if (a is String || b is String) {
        final left = str(a), right = str(b);
        final length = left.length + right.length;
        if (length > 1000) limits.grow(length ~/ 8);
        return left + right;
      }
    } else {
      a = primitive(a, 'number');
      b = primitive(b, 'number');
    }
    if (a is BigInt || b is BigInt) {
      if (a is! BigInt || b is! BigInt) {
        fail(
          'TypeError',
          'Cannot mix BigInt and other types, use explicit conversions',
        );
      }
      return _big(op, a, b);
    }
    final x = number(a), y = number(b);
    switch (op) {
      case '+':
        return x + y;
      case '-':
        return x - y;
      case '*':
        return x * y;
      case '/':
        return x / y;
      case '%':
        if (y.isInfinite && x.isFinite) return x;
        final rest = x.remainder(y);
        return rest == 0 && x.isNegative ? -0.0 : rest;
      case '**':
        return power(x, y);
      case '&':
        return (bits(x) & bits(y)).toDouble();
      case '|':
        return (bits(x) | bits(y)).toDouble();
      case '^':
        return (bits(x) ^ bits(y)).toDouble();
      case '<<':
        return (bits(x) << (bits(y) & 31)).toSigned(32).toDouble();
      case '>>':
        return (bits(x) >> (bits(y) & 31)).toDouble();
      default:
        return (bits(x).toUnsigned(32) >> (bits(y) & 31)).toDouble();
    }
  }

  static double power(double x, double y) =>
      y.isNaN || x.abs() == 1 && y.isInfinite
      ? double.nan
      : math.pow(x, y).toDouble();

  Object _big(String op, BigInt a, BigInt b) {
    limits.grow((a.bitLength + b.bitLength) ~/ 64);
    if (const {'/', '%'}.contains(op) && b == BigInt.zero) {
      fail('RangeError', 'Division by zero');
    }
    if (const {'**', '<<', '>>'}.contains(op)) {
      if (b.isNegative) fail('RangeError', 'Exponent must be non-negative');
      if (b > BigInt.from(100000) ||
          op == '**' && b.toInt() * a.bitLength > 1 << 20) {
        throw const Halt('Diese Zahl ist zu groß.');
      }
    }
    return switch (op) {
      '+' => a + b,
      '-' => a - b,
      '*' => a * b,
      '/' => a ~/ b,
      '%' => a.remainder(b),
      '**' => a.pow(b.toInt()),
      '&' => a & b,
      '|' => a | b,
      '^' => a ^ b,
      '<<' => a << b.toInt(),
      '>>' => a >> b.toInt(),
      _ => fail(
        'TypeError',
        'BigInts have no unsigned right shift, use >> instead',
      ),
    };
  }
}

bool _sameKey(Object? a, Object? b) =>
    Js.same(a, b) || a is double && b is double && a.isNaN && b.isNaN;

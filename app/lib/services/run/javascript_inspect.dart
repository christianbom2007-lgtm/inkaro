part of 'javascript.dart';

/// Shows values the way the console of Node does.
extension Inspect on Js {
  String inspect(Object? value, {int depth = 2}) =>
      _Inspector(this, depth).show(value, 0, false);

  String _tag(JsObj value) {
    for (var at = value.proto; at != null; at = at.proto) {
      if (at.props['constructor'] case final JsFunc type) return type.name;
    }
    return '[Object: null prototype]';
  }

  static String quoted(String text) {
    final quote = !text.contains("'")
        ? "'"
        : !text.contains('"')
        ? '"'
        : !text.contains('`') && !text.contains(r'${')
        ? '`'
        : "'";
    final inner = text
        .replaceAll(r'\', r'\\')
        .replaceAll('\n', r'\n')
        .replaceAll('\t', r'\t')
        .replaceAll('\r', r'\r')
        .replaceAll('\b', r'\b');
    return '$quote${quote == "'" ? inner.replaceAll("'", r"\'") : inner}$quote';
  }
}

class _Inspector(final Js js, final int depth) {
  /// Lines end about here.
  static const _wide = 80;
  static final _plainName = RegExp(r'^[a-zA-Z_][a-zA-Z_0-9]*$');

  final _open = <JsObj>[];
  JsObj? _circle;
  int _indent = 0, _current = 0;

  String show(Object? value, int level, bool inside) => switch (value) {
    final String text => Inspect.quoted(text),
    final double value =>
      value == 0 && value.isNegative ? '-0' : Js.numberText(value),
    final BigInt value => '${value}n',
    JsSymbol(:final name) => 'Symbol(${name ?? ''})',
    final JsObj value => _object(value, level),
    _ => js.str(value),
  };

  String _name(Object key) => key is JsSymbol
      ? '[Symbol(${key.name})]'
      : _plainName.hasMatch(key as String)
      ? key
      : Inspect.quoted(key);

  String _object(JsObj value, int level) {
    if (_open.contains(value)) {
      _circle = value;
      return '[Circular *1]';
    }
    final tag = js._tag(value);
    var keys = <Object>[
      ...js
          .keys(value)
          .skip(
            value is JsArray
                ? value.items.where((e) => !identical(e, _hole)).length
                : 0,
          ),
      for (final key in value.props.keys)
        if (key is JsSymbol && value.hidden?.contains(key) != true) key,
    ];
    var base = '', open = '{', close = '}';
    final lines = <String>[];
    var grouped = false;
    List<Object?>? items;
    switch (value) {
      case JsArray():
        final extends_ = tag == 'Array' ? '' : '$tag(${value.items.length}) ';
        (open, close) = ('$extends_[', ']');
        if (value.items.isEmpty && keys.isEmpty) return '$open]';
        items = value.items;
        grouped = true;
      case JsSet():
        open = '$tag(${value.map.length}) {';
        if (value.map.isEmpty && keys.isEmpty) return '$open}';
      case JsMap():
        open = '$tag(${value.map.length}) {';
        if (value.map.isEmpty && keys.isEmpty) return '$open}';
      case JsFunc():
        final parent = value.proto;
        base = value.isClass
            ? '[class ${value.name.isEmpty ? '(anonymous)' : value.name}'
                  '${parent is JsFunc && parent.name.isNotEmpty ? ' extends ${parent.name}' : ''}]'
            : value.name.isEmpty
            ? '[Function (anonymous)]'
            : '[Function: ${value.name}]';
        if (keys.isEmpty) return base;
      case JsRegex():
        base = '/${value.pattern.pattern}/${value.flags}';
        if (keys.isEmpty) return base;
      case JsDate():
        base = value.time == null ? 'Invalid Date' : _iso(value.time!);
        if (keys.isEmpty) return base;
      case JsBox():
        final kind = Js.typeOf(value.value);
        base =
            '[${kind[0].toUpperCase()}${kind.substring(1)}: '
            '${show(value.value, level, true)}]';
        if (keys.isEmpty) return base;
      case JsIter():
        return 'Object [Iterator] {}';
      default:
        if (js.isError(value)) {
          base = js.errorText(value);
          if (level > 0) base = '[$base]';
          if (keys.isEmpty) return base;
        } else {
          final custom = js.find(value, Js.tag, value);
          final prefix = [
            if (tag != 'Object') tag,
            if (custom is String && custom != tag)
              '${tag == 'Object' ? 'Object ' : ''}[$custom]',
          ].join(' ');
          if (keys.isEmpty) return prefix.isEmpty ? '{}' : '$prefix {}';
          if (prefix.isNotEmpty) open = '$prefix {';
        }
    }
    if (level > depth) {
      return value is JsArray ? '[Array]' : '[${tag.isEmpty ? 'Object' : tag}]';
    }
    _open.add(value);
    _current = level;
    String deeper(Object? value) {
      _indent += 2;
      final text = show(value, level + 1, true);
      _indent -= 2;
      return text;
    }

    if (items != null) {
      var gaps = 0;
      void gap() {
        if (gaps > 0) lines.add('<$gaps empty item${gaps == 1 ? '' : 's'}>');
        gaps = 0;
      }

      for (final (i, item) in items.indexed) {
        if (lines.length >= 100) {
          final more = items.length - i;
          lines.add('... $more more item${more == 1 ? '' : 's'}');
          gaps = 0;
          break;
        }
        if (identical(item, _hole)) {
          gaps++;
          continue;
        }
        gap();
        lines.add(deeper(item));
      }
      gap();
    } else if (value is JsMap) {
      for (final e in value.map.entries.take(100)) {
        lines.add(
          value is JsSet
              ? deeper(e.key)
              : '${deeper(e.key)} => ${deeper(e.value)}',
        );
      }
    }
    for (final key in keys) {
      final item = value.props[key];
      lines.add(
        '${_name(key)}: ${switch (item) {
          _Accessor(getter: _?, setter: _?) => '[Getter/Setter]',
          _Accessor(getter: _?) => '[Getter]',
          _Accessor() => '[Setter]',
          _ => deeper(item),
        }}',
      );
    }
    _open.removeLast();
    var text = _join(lines, base, open, close, level, grouped ? items : null);
    if (identical(_circle, value)) {
      _circle = null;
      text = '<ref *1> $text';
    }
    return text;
  }

  String _join(
    List<String> lines,
    String base,
    String open,
    String close,
    int level,
    List<Object?>? items,
  ) {
    final count = lines.length;
    if (items != null && count > 6) lines = _group(lines, items);
    final before = base.isEmpty ? '' : '$base ';
    if (_current - level < 3 && count == lines.length) {
      final start = lines.length + _indent + open.length + base.length + 10;
      final length = lines.fold(
        lines.length + start,
        (sum, e) => sum + e.length,
      );
      if (length <= _wide && !lines.any((e) => e.contains('\n'))) {
        return '$before$open ${lines.join(', ')} $close';
      }
    }
    final space = '\n${' ' * _indent}';
    return '$before$open$space  ${lines.join(',$space  ')}$space$close';
  }

  /// Puts many short items below each other in columns.
  List<String> _group(List<String> lines, List<Object?> items) {
    final more = items.length > 100 ? 1 : 0;
    final count = lines.length - more;
    var total = 0, longest = 0;
    for (final line in lines.take(count)) {
      total += line.length + 2;
      longest = math.max(longest, line.length);
    }
    final most = longest + 2;
    if (most * 3 + _indent >= _wide || total / most <= 5 && longest > 6) {
      return lines;
    }
    final bias = math.sqrt(most - total / lines.length);
    final width = math.max(most - 3 - bias, 1);
    final columns = [
      (math.sqrt(2.5 * width * count) / width).round(),
      (_wide - _indent) ~/ most,
      12,
      15,
    ].reduce(math.min);
    if (columns <= 1) return lines;
    final widths = [
      for (var i = 0; i < columns; i++)
        [for (var j = i; j < count; j += columns) lines[j].length]
                .fold(0, math.max) +
            2,
    ];
    final right = items.every((e) => e is double || e is BigInt);
    return [
      for (var i = 0; i < count; i += columns)
        [
          for (var j = i; j < math.min(i + columns, count); j++)
            if (j == math.min(i + columns, count) - 1)
              right ? lines[j].padLeft(widths[j - i] - 2) : lines[j]
            else if (right)
              '${lines[j]}, '.padLeft(widths[j - i])
            else
              '${lines[j]}, '.padRight(widths[j - i]),
        ].join(),
      if (more > 0) lines.last,
    ];
  }

  static String _iso(DateTime time) => time.toUtc().toIso8601String();
}

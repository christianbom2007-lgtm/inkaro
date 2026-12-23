import 'dart:math';

import 'package:butterfly/services/calculator.dart';

/// Pieces of a curve without a gap, in the numbers of the function.
typedef Curve = List<List<Point<double>>>;

/// Functions of x in one system of coordinates.
class Graph {
  static const maxFunctions = 4, _maxLength = 120;

  final List<String> functions;
  final double left, right;

  /// Null to fit the curves.
  final double? bottom, top;
  final bool grid, marks;

  const Graph({
    this.functions = const [''],
    this.left = -5,
    this.right = 5,
    this.bottom,
    this.top,
    this.grid = true,
    this.marks = false,
  });

  /// Null if the numbers make no picture.
  static Graph? fromJson(Object? json) {
    if (json is! Map) return null;
    double? number(String key) => switch (json[key]) {
      final num value when value.isFinite && value.abs() <= 1e6 =>
        value.toDouble(),
      _ => null,
    };
    final functions = [
      if (json['f'] case final List list)
        for (final f in list.take(maxFunctions))
          if (f is String && f.length <= _maxLength) f,
    ];
    final left = number('l'), right = number('r');
    if (functions.isEmpty || left == null || right == null || left >= right) {
      return null;
    }
    final bottom = number('b'), top = number('t');
    final fixed = bottom != null && top != null && bottom < top;
    return Graph(
      functions: functions,
      left: left,
      right: right,
      bottom: fixed ? bottom : null,
      top: fixed ? top : null,
      grid: json['g'] != false,
      marks: json['m'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
    'f': functions,
    'l': left,
    'r': right,
    'b': ?bottom,
    't': ?top,
    'g': grid,
    'm': marks,
  };

  /// Why [function] cannot be drawn, or null.
  static String? problemOf(String function) {
    if (function.length > _maxLength) return 'Das ist zu lang';
    try {
      final f = calculatorFunction(_plain(function), unit: .radians);
      CalculatorException? last;
      // It may well be undefined at some places, such as ln for minus one.
      for (final x in const [.7, 2.3, -1.4, 11.0]) {
        try {
          f(x);
          return null;
        } on CalculatorException catch (error) {
          last = error;
        }
      }
      final message = last!.message;
      return _outside.any(message.startsWith) ? null : message;
    } on CalculatorException catch (error) {
      return error.message.isEmpty ? 'Da fehlt noch etwas' : error.message;
    }
  }

  /// These only say that there is nothing at this place.
  static const _outside = [
    'Nicht definiert',
    'Durch 0',
    'Keine Wurzel',
    'Das Ergebnis',
    'Der Logarithmus',
    'Geht nur',
  ];

  /// "f(x) = x²" and "y = x²" mean the same as "x²".
  static String _plain(String text) =>
      text.replaceFirst(RegExp(r'^\s*(?:[a-zA-Z]\s*\(\s*x\s*\)|y)\s*='), '');

  /// The picture. Everything in it is written here, so that nothing somebody
  /// typed gets into it but as escaped text.
  String toSvg({
    required List<String> colors,
    required String ink,
    double width = 560,
    double height = 400,
  }) {
    final plan = _Plan(this, width, height);
    final buffer = StringBuffer(
      '<svg xmlns="http://www.w3.org/2000/svg" width="${_n(width)}" '
      'height="${_n(height)}" viewBox="0 0 ${_n(width)} ${_n(height)}">',
    );
    void line(double x1, double y1, double x2, double y2, double w, double o) =>
        buffer.write(
          '<path d="M${_n(x1)} ${_n(y1)}L${_n(x2)} ${_n(y2)}" fill="none" '
          'stroke="$ink" stroke-width="${_n(w)}" stroke-opacity="${_n(o)}"/>',
        );
    void write(
      String text,
      double x,
      double y,
      String anchor, [
      String? color,
    ]) => buffer.write(
      '<text x="${_n(x)}" y="${_n(y)}" font-size="12" '
      'font-family="Roboto" text-anchor="$anchor" '
      'fill="${color ?? ink}">${_escape(text)}</text>',
    );
    final axisX = plan.y(0).clamp(0.0, height);
    final axisY = plan.x(0).clamp(0.0, width);
    for (final x in _steps(left, right, plan.stepX)) {
      final at = plan.x(x);
      if (grid) line(at, 0, at, height, 1, .14);
      line(at, axisX - 4, at, axisX + 4, 1.2, .8);
      if (x != 0 && at > 14 && at < width - 14) {
        write(
          _label(x),
          at,
          axisX > height - 20 ? axisX - 8 : axisX + 17,
          'middle',
        );
      }
    }
    for (final y in _steps(plan.bottom, plan.top, plan.stepY)) {
      final at = plan.y(y);
      if (grid) line(0, at, width, at, 1, .14);
      line(axisY - 4, at, axisY + 4, at, 1.2, .8);
      if (y != 0 && at > 12 && at < height - 8) {
        axisY < 34
            ? write(_label(y), axisY + 8, at + 4, 'start')
            : write(_label(y), axisY - 8, at + 4, 'end');
      }
    }
    line(0, axisX, width, axisX, 1.6, .9);
    line(axisY, height, axisY, 0, 1.6, .9);
    buffer.write(
      '<path d="M${_n(width - 9)} ${_n(axisX - 5)}L${_n(width)} ${_n(axisX)}'
      'L${_n(width - 9)} ${_n(axisX + 5)}Z" fill="$ink"/>'
      '<path d="M${_n(axisY - 5)} 9L${_n(axisY)} 0L${_n(axisY + 5)} 9Z" '
      'fill="$ink"/>',
    );
    write('x', width - 12, axisX - 10, 'middle');
    write('y', axisY + 14, 12, 'middle');
    final labels = <Rectangle<double>>[];
    for (final (index, curve) in plan.curves.indexed) {
      final color = colors[index % colors.length];
      final path = StringBuffer();
      for (final part in curve) {
        for (final (i, point) in part.indexed) {
          path.write(
            '${i == 0 ? 'M' : 'L'}${_n(plan.x(point.x))} '
            '${_n(plan.y(point.y))}',
          );
        }
      }
      if (path.isEmpty) continue;
      buffer.write(
        '<path d="$path" fill="none" stroke="$color" stroke-width="2.6" '
        'stroke-linejoin="round" stroke-linecap="round"/>',
      );
      if (marks) {
        for (final point in pointsOf(functions[index])) {
          final x = plan.x(point.x), y = plan.y(point.y);
          if (y < 0 || y > height) continue;
          buffer.write(
            '<circle cx="${_n(x)}" cy="${_n(y)}" r="4" fill="$color"/>',
          );
          // The dot stays where there is no room for its numbers.
          final text = '(${_label(point.x)} | ${_label(point.y)})';
          final half = text.length * 3.2 + 3;
          final at = x.clamp(half, width - half);
          final line = y < 24 ? y + 20 : y - 10;
          final room = Rectangle(at - half, line - 11, 2 * half, 14.0);
          if (labels.any(room.intersects)) continue;
          labels.add(room);
          write(text, at, line, 'middle', color);
        }
      }
      write(
        '${_names[index]}(x) = ${_plain(functions[index]).trim()}',
        width - 10,
        height - 12 - 17.0 * (functions.length - 1 - index),
        'end',
        color,
      );
    }
    buffer.write('</svg>');
    return buffer.toString();
  }

  static const _names = ['f', 'g', 'h', 'k'];
  static String nameOf(int index) => _names[index];

  double? Function(double) _compile(String function) {
    try {
      final f = calculatorFunction(_plain(function), unit: .radians);
      return (x) {
        try {
          final y = f(x);
          return y.isFinite ? y : null;
        } on CalculatorException {
          return null;
        }
      };
    } on CalculatorException {
      return (_) => null;
    }
  }

  /// Where the curve meets the x axis, and its highest and lowest points.
  List<Point<double>> pointsOf(String function) {
    final f = _compile(function);
    const count = 800;
    final step = (right - left) / count;
    final result = <Point<double>>[];
    void add(double x, double y) {
      // Rounding must not turn 0 into 1e-13.
      double tidy(double v) => (v * 1e6).roundToDouble() / 1e6 + 0.0;
      final point = Point(tidy(x), tidy(y));
      if (result.length < 12 &&
          result.every((e) => e.distanceTo(point) > step / 2)) {
        result.add(point);
      }
    }

    double? before2, before;
    for (var i = 0; i <= count; i++) {
      final x = left + i * step, y = f(x);
      if (y != null && y.abs() < 1e-12) add(x, 0);
      if (y != null && before != null && before * y < 0) {
        var a = x - step, b = x, fa = before;
        for (var n = 0; n < 60; n++) {
          final middle = (a + b) / 2, value = f(middle);
          if (value == null) break;
          fa * value <= 0 ? b = middle : (a = middle, fa = value);
        }
        // At a pole the sign changes too, but the values do not get small.
        final value = f((a + b) / 2);
        if (value != null && value.abs() < 1e-6 * max(1, before.abs())) {
          add((a + b) / 2, 0);
        }
      }
      if (y != null && before != null && before2 != null) {
        final high = before > before2 && before >= y;
        final low = before < before2 && before <= y;
        if (high || low) {
          var a = x - 2 * step, b = x;
          for (var n = 0; n < 60; n++) {
            final p = a + (b - a) / 3, q = b - (b - a) / 3;
            final fp = f(p), fq = f(q);
            if (fp == null || fq == null) break;
            (high ? fp < fq : fp > fq) ? a = p : b = q;
          }
          final at = (a + b) / 2, value = f(at);
          final near = max((before - before2).abs(), (before - y).abs());
          if (value != null && (value - before).abs() <= 4 * near) {
            add(at, value);
          }
        }
      }
      before2 = before;
      before = y;
    }
    return result;
  }
}

class _Plan {
  final Graph graph;
  final double width, height;
  late final double bottom, top, stepX, stepY;
  late final List<Curve> curves;

  _Plan(this.graph, this.width, this.height) {
    const count = 640;
    final samples = [for (final e in graph.functions) graph._compile(e)];
    final step = (graph.right - graph.left) / count;
    final values = [
      for (final f in samples)
        [for (var i = 0; i <= count; i++) f(graph.left + i * step)],
    ];
    if (graph.bottom != null && graph.top != null) {
      bottom = graph.bottom!;
      top = graph.top!;
    } else {
      final all = [for (final list in values) ...list.nonNulls]..sort();
      // A single huge value near a pole must not press the rest flat.
      final trim = all.length ~/ 25;
      var low = all.isEmpty ? -5.0 : min(0.0, all[trim]);
      var high = all.isEmpty ? 5.0 : max(0.0, all[all.length - 1 - trim]);
      if (all.isNotEmpty) {
        // Without a pole the ends belong to the picture.
        final room = (high - low) * 1.6 + 1e-9;
        if (all.first > low - room) low = min(low, all.first);
        if (all.last < high + room) high = max(high, all.last);
      }
      if (high - low < 1e-9) {
        high += 1;
        low -= 1;
      }
      final edge = (high - low) * .08;
      bottom = low - edge;
      top = high + edge;
    }
    stepX = _niceStep(graph.right - graph.left, 10);
    stepY = _niceStep(top - bottom, 8);
    final span = top - bottom;
    curves = [
      for (final (index, list) in values.indexed)
        _pieces(samples[index], list, step, span),
    ];
  }

  double x(double value) =>
      (value - graph.left) / (graph.right - graph.left) * width;
  double y(double value) => (top - value) / (top - bottom) * height;

  /// Cut where the function has a gap or leaves the picture.
  Curve _pieces(
    double? Function(double) f,
    List<double?> values,
    double step,
    double span,
  ) {
    final result = <List<Point<double>>>[];
    var open = <Point<double>>[];
    void close() {
      if (open.length > 1) result.add(open);
      open = [];
    }

    final low = bottom - span * .02, high = top + span * .02;
    double? before;
    for (final (i, value) in values.indexed) {
      final x = graph.left + i * step;
      if (value == null) {
        close();
        before = null;
        continue;
      }
      if (before != null && (value - before).abs() > span * .5) {
        // Either steep or a jump: a steep curve has values in between.
        final middle = f(x - step / 2);
        final between =
            middle != null &&
            middle > min(value, before) &&
            middle < max(value, before);
        if (!between) close();
      }
      final inside = value >= low && value <= high;
      final wasInside = before != null && before >= low && before <= high;
      if (inside) {
        if (!wasInside && before != null && open.isEmpty) {
          open.add(_edge(x - step, before, x, value, low, high));
        }
        open.add(Point(x, value));
      } else if (wasInside && open.isNotEmpty) {
        open.add(_edge(x, value, x - step, before, low, high));
        close();
      } else {
        close();
      }
      before = value;
    }
    close();
    return result;
  }

  /// Where the line from a point outside to one inside enters the picture.
  static Point<double> _edge(
    double xo,
    double yo,
    double xi,
    double yi,
    double low,
    double high,
  ) {
    final edge = yo > high ? high : low;
    if (yo == yi) return Point(xi, yi);
    return Point(xo + (xi - xo) * (edge - yo) / (yi - yo), edge);
  }
}

double _niceStep(double span, int parts) {
  final raw = span / parts;
  final power = pow(10, (log(raw) / ln10).floor()).toDouble();
  for (final factor in const [1, 2, 5, 10]) {
    if (raw <= factor * power * 1.0001) return factor * power;
  }
  return 10 * power;
}

Iterable<double> _steps(double from, double to, double step) sync* {
  for (var i = (from / step).ceil(); i * step <= to + step * 1e-6; i++) {
    yield i * step;
  }
}

String _label(double value) {
  if (value != 0 && (value.abs() >= 1e5 || value.abs() < 1e-3)) {
    return value.toStringAsExponential(1).replaceAll('.', ',');
  }
  return value
      .toStringAsFixed(3)
      .replaceFirst(RegExp(r'\.?0+$'), '')
      .replaceAll('.', ',')
      .replaceFirst(RegExp(r'^-0$'), '0')
      .replaceFirst('-', '−');
}

String _n(double value) =>
    value.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');

String _escape(String text) => text
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

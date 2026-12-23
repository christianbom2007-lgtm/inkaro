import 'dart:math';

import 'package:material_ui/material_ui.dart';

/// A calculation the way it is written by hand: fractions stand on top of each
/// other, roots have a roof and powers stand high.
///
/// Every place in the text keeps its place in the picture, so a caret can walk
/// through it.
class TextbookLayout {
  final _Box _box;
  final Map<int, Rect> _carets = {};
  static const _margin = 4.0;

  TextbookLayout(String text, TextStyle style, {bool holes = true})
    : _box = _Reader(text, style, holes).read() {
    _box.collect(const Offset(_margin, 0), _box.up, _carets);
  }

  Size get size => Size(_box.width + 2 * _margin, _box.up + _box.down);

  /// Where the caret before the character at [index] stands.
  Rect? caret(int index) => _carets[index];

  /// The next place that looks different from [index].
  int? step(int index, int by) {
    final from = _carets[index];
    final places = _carets.keys.toList()..sort();
    final ways = by > 0
        ? places.where((e) => e > index)
        : places.reversed.where((e) => e < index);
    for (final place in ways) {
      if (_carets[place] != from) return place;
    }
    return null;
  }

  /// The place above or below [index], such as from the top of a fraction to
  /// what is under it.
  int? beside(int index, int by) {
    final from = _carets[index];
    if (from == null) return null;
    int? best;
    var least = double.infinity;
    for (final MapEntry(key: other, value: place) in _carets.entries) {
      final dy = (place.center.dy - from.center.dy) * by;
      final dx = (place.left - from.left).abs();
      if (dy < from.height * .85 || dx > from.height * 2) continue;
      if (dx + dy < least) (best, least) = (other, dx + dy);
    }
    return best;
  }

  int nearest(Offset point) {
    var best = 0, least = double.infinity;
    for (final MapEntry(key: index, value: place) in _carets.entries) {
      final dy = point.dy < place.top
          ? place.top - point.dy
          : max(0.0, point.dy - place.bottom);
      final away = (point.dx - place.left).abs() + dy * 3;
      if (away < least) (best, least) = (index, away);
    }
    return best;
  }

  void paint(Canvas canvas, Offset offset) =>
      _box.paint(canvas, offset + Offset(_margin, _box.up));
}

/// Shows a calculation, without a caret and as large as there is room.
class TextbookText extends StatelessWidget {
  final String text;
  final TextStyle? style;
  const TextbookText(this.text, {super.key, this.style});

  @override
  Widget build(BuildContext context) {
    final layout = TextbookLayout(
      text,
      DefaultTextStyle.of(context).style.merge(style),
      holes: false,
    );
    return Semantics(
      label: text,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: CustomPaint(size: layout.size, painter: TextbookPainter(layout)),
      ),
    );
  }
}

class TextbookPainter extends CustomPainter {
  final TextbookLayout layout;
  final int? caret;
  final Color? color;
  const TextbookPainter(this.layout, {this.caret, this.color});

  @override
  void paint(Canvas canvas, Size size) {
    layout.paint(canvas, Offset.zero);
    final place = caret == null ? null : layout.caret(caret!);
    if (place != null) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(place.left - 1, place.top, 2, place.height),
          const Radius.circular(1),
        ),
        Paint()..color = color ?? const Color(0xFF888888),
      );
    }
  }

  @override
  bool shouldRepaint(TextbookPainter old) =>
      old.layout != layout || old.caret != caret || old.color != color;
}

/// A part of the picture, measured from the line it is written on.
abstract class _Box {
  double get width;
  double get up;
  double get down;
  void paint(Canvas canvas, Offset at);

  /// Writes down where every place of the text stands. [baseline] is measured
  /// from the top of the whole picture.
  void collect(Offset at, double baseline, Map<int, Rect> carets) {}
}

class _Glyphs extends _Box {
  final TextPainter _painter;
  final TextStyle style;
  final int from;
  final String text;

  /// How far each letter of the picture is from the first one in the text.
  final int length;
  final double before, after;

  _Glyphs(
    this.text,
    this.style,
    this.from, {
    int? length,
    this.before = 0,
    this.after = 0,
  }) : length = length ?? text.length,
       _painter = TextPainter(
         text: TextSpan(text: text, style: style),
         textDirection: TextDirection.ltr,
       )..layout();

  double get _base =>
      _painter.computeDistanceToActualBaseline(TextBaseline.alphabetic);

  @override
  double get width => before + _painter.width + after;
  @override
  double get up => _base;
  @override
  double get down => _painter.height - _base;

  @override
  void paint(Canvas canvas, Offset at) =>
      _painter.paint(canvas, at + Offset(before, -_base));

  @override
  void collect(Offset at, double baseline, Map<int, Rect> carets) {
    void put(int index, double x) => carets.putIfAbsent(
      index,
      () => Rect.fromLTRB(x, baseline - up, x, baseline + down),
    );
    put(from, at.dx);
    if (length == text.length) {
      for (var i = 1; i < length; i++) {
        put(
          from + i,
          at.dx +
              before +
              _painter.getOffsetForCaret(TextPosition(offset: i), Rect.zero).dx,
        );
      }
    }
    // The next part may know better, because it can stand higher.
    carets[from + length] = Rect.fromLTRB(
      at.dx + width,
      baseline - up,
      at.dx + width,
      baseline + down,
    );
  }
}

/// A place where something is still missing.
class _Hole extends _Box {
  final TextStyle style;
  final int from;
  final bool seen;
  _Hole(this.style, this.from, this.seen);

  double get _size => style.fontSize ?? 20;

  @override
  double get width => seen ? _size * .62 : 0;
  @override
  double get up => _size * .82;
  @override
  double get down => _size * .2;

  @override
  void paint(Canvas canvas, Offset at) {
    if (!seen) return;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(at.dx + 2, at.dy - up * .86, at.dx + width - 2, at.dy),
        const Radius.circular(3),
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = (style.color ?? const Color(0xFF888888)).withValues(
          alpha: .45,
        ),
    );
  }

  @override
  void collect(Offset at, double baseline, Map<int, Rect> carets) =>
      carets[from] = Rect.fromLTRB(
        at.dx + width / 2,
        baseline - up,
        at.dx + width / 2,
        baseline + down,
      );
}

class _Row extends _Box {
  final List<_Box> parts;
  _Row(this.parts);

  @override
  late final double width = parts.fold(0, (sum, e) => sum + e.width);
  @override
  late final double up = parts.fold(0, (most, e) => max(most, e.up));
  @override
  late final double down = parts.fold(0, (most, e) => max(most, e.down));

  @override
  void paint(Canvas canvas, Offset at) {
    for (final part in parts) {
      part.paint(canvas, at);
      at = at.translate(part.width, 0);
    }
  }

  @override
  void collect(Offset at, double baseline, Map<int, Rect> carets) {
    for (final part in parts) {
      part.collect(at, baseline, carets);
      at = at.translate(part.width, 0);
    }
  }
}

/// Moves a part up or down from the line.
class _Raised extends _Box {
  final _Box child;
  final double by;
  _Raised(this.child, this.by);

  @override
  double get width => child.width + 1;
  @override
  double get up => max(0, child.up + by);
  @override
  double get down => max(0, child.down - by);

  @override
  void paint(Canvas canvas, Offset at) =>
      child.paint(canvas, at.translate(0, -by));

  @override
  void collect(Offset at, double baseline, Map<int, Rect> carets) =>
      child.collect(at, baseline - by, carets);
}

class _Fraction extends _Box {
  final _Box top, bottom;
  final TextStyle style;

  /// The places before and behind the whole fraction.
  final int from, to;
  _Fraction(this.top, this.bottom, this.style, this.from, this.to);

  double get _size => style.fontSize ?? 20;
  double get _axis => _size * .3;
  double get _gap => _size * .1 + 1;

  @override
  late final double width = max(top.width, bottom.width) + _size * .5;
  @override
  late final double up = _axis + _gap + top.down + top.up;
  @override
  late final double down = _gap + bottom.up + bottom.down - _axis;

  @override
  void paint(Canvas canvas, Offset at) {
    final line = at.dy - _axis;
    top.paint(
      canvas,
      Offset(at.dx + (width - top.width) / 2, line - _gap - top.down),
    );
    bottom.paint(
      canvas,
      Offset(at.dx + (width - bottom.width) / 2, line + _gap + bottom.up),
    );
    canvas.drawLine(
      Offset(at.dx + _size * .12, line),
      Offset(at.dx + width - _size * .12, line),
      Paint()
        ..strokeWidth = max(1, _size * .06)
        ..color = style.color ?? const Color(0xFF888888),
    );
  }

  @override
  void collect(Offset at, double baseline, Map<int, Rect> carets) {
    final line = baseline - _axis;
    Rect side(double x) =>
        Rect.fromLTRB(x, baseline - _size * .82, x, baseline + _size * .2);
    carets[from] = side(at.dx);
    top.collect(
      at.translate((width - top.width) / 2, 0),
      line - _gap - top.down,
      carets,
    );
    bottom.collect(
      at.translate((width - bottom.width) / 2, 0),
      line + _gap + bottom.up,
      carets,
    );
    carets[to] = side(at.dx + width);
  }
}

class _Root extends _Box {
  final _Box child;
  final _Box? index;
  final TextStyle style;
  final int from, to;
  _Root(this.child, this.index, this.style, this.from, this.to);

  double get _size => style.fontSize ?? 20;
  double get _hook => _size * .55 + max(0, (index?.width ?? 0) - _size * .28);

  @override
  late final double width = _hook + child.width + _size * .16;
  @override
  late final double up = max(
    child.up + _size * .14,
    index == null ? 0 : _size * .62 + index!.up + index!.down,
  );
  @override
  double get down => child.down;

  double get _roof => child.up + _size * .1;

  @override
  void paint(Canvas canvas, Offset at) {
    final x = at.dx + _hook - _size * .5;
    canvas.drawPath(
      Path()
        ..moveTo(x, at.dy - _size * .3)
        ..lineTo(x + _size * .1, at.dy - _size * .36)
        ..lineTo(x + _size * .24, at.dy + child.down * .7)
        ..lineTo(x + _size * .42, at.dy - _roof)
        ..lineTo(at.dx + width - _size * .06, at.dy - _roof),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round
        ..strokeWidth = max(1, _size * .07)
        ..color = style.color ?? const Color(0xFF888888),
    );
    child.paint(canvas, at.translate(_hook, 0));
    index?.paint(canvas, at.translate(0, -_size * .5 - index!.down));
  }

  @override
  void collect(Offset at, double baseline, Map<int, Rect> carets) {
    Rect side(double x) =>
        Rect.fromLTRB(x, baseline - _size * .82, x, baseline + _size * .2);
    carets.putIfAbsent(from, () => side(at.dx));
    index?.collect(at, baseline - _size * .5 - index!.down, carets);
    child.collect(at.translate(_hook, 0), baseline, carets);
    carets[to] = side(at.dx + width);
  }
}

/// Brackets or bars that are as high as what they hold.
class _Fence extends _Box {
  final _Box child;
  final TextStyle style;
  final bool bars, closed;
  final int from, to;
  _Fence(
    this.child,
    this.style,
    this.from,
    this.to, {
    this.bars = false,
    this.closed = true,
  });

  double get _size => style.fontSize ?? 20;
  double get _side => _size * .34;

  @override
  late final double width = child.width + 2 * _side;
  @override
  double get up => max(child.up, _size * .85);
  @override
  double get down => max(child.down, _size * .22);

  @override
  void paint(Canvas canvas, Offset at) {
    Paint pen(bool strong) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = max(1, _size * .065)
      ..color = (style.color ?? const Color(0xFF888888)).withValues(
        alpha: strong ? null : .35,
      );
    final top = at.dy - up + _size * .06, bottom = at.dy + down - _size * .04;
    void draw(double x, double bow, bool strong) => canvas.drawPath(
      Path()
        ..moveTo(x + bow, top)
        ..quadraticBezierTo(x - bow, (top + bottom) / 2, x + bow, bottom),
      pen(strong),
    );
    final bow = bars ? 0.0 : _size * .1;
    draw(at.dx + _side * .5, bow, true);
    // The closing one is only a hint as long as nobody wrote it.
    draw(at.dx + width - _side * .5, -bow, closed);
    child.paint(canvas, at.translate(_side, 0));
  }

  @override
  void collect(Offset at, double baseline, Map<int, Rect> carets) {
    Rect side(double x) =>
        Rect.fromLTRB(x, baseline - _size * .82, x, baseline + _size * .2);
    carets.putIfAbsent(from, () => side(at.dx));
    child.collect(at.translate(_side, 0), baseline, carets);
    if (closed) carets[to] = side(at.dx + width);
  }
}

/// A large sign with something small above and below it.
class _Large extends _Box {
  final String sign;
  final _Box? above, below;
  final TextStyle style;
  final int from;
  _Large(this.sign, this.above, this.below, this.style, this.from);

  double get _size => style.fontSize ?? 20;
  late final _painter = TextPainter(
    text: TextSpan(
      text: sign,
      style: style.copyWith(fontSize: _size * 1.5, height: 1),
    ),
    textDirection: TextDirection.ltr,
  )..layout();

  @override
  late final double width =
      max(_painter.width, max(above?.width ?? 0, below?.width ?? 0)) +
      _size * .15;
  double get _half => _size * .8;
  double get _axis => _size * .3;
  @override
  late final double up =
      _axis + _half + (above == null ? 0 : above!.up + above!.down);
  @override
  late final double down =
      _half - _axis + (below == null ? 0 : below!.up + below!.down);

  double _aboveLine(double baseline) =>
      baseline - _axis - _half - (above?.down ?? 0);
  double _belowLine(double baseline) =>
      baseline - _axis + _half + (below?.up ?? 0);

  @override
  void paint(Canvas canvas, Offset at) {
    _painter.paint(
      canvas,
      Offset(
        at.dx + (width - _painter.width) / 2,
        at.dy - _axis - _painter.height / 2,
      ),
    );
    above?.paint(
      canvas,
      Offset(at.dx + (width - above!.width) / 2, _aboveLine(at.dy)),
    );
    below?.paint(
      canvas,
      Offset(at.dx + (width - below!.width) / 2, _belowLine(at.dy)),
    );
  }

  @override
  void collect(Offset at, double baseline, Map<int, Rect> carets) {
    carets[from] = Rect.fromLTRB(
      at.dx,
      baseline - _size * .82,
      at.dx,
      baseline + _size * .2,
    );
    above?.collect(
      at.translate((width - above!.width) / 2, 0),
      _aboveLine(baseline),
      carets,
    );
    below?.collect(
      at.translate((width - below!.width) / 2, 0),
      _belowLine(baseline),
      carets,
    );
  }
}

/// Reads the line of the calculator into parts of a picture. It takes
/// everything, half of a calculation as well.
class _Reader {
  final String text;
  final TextStyle style;
  final bool holes;
  int _at = 0, _deep = 0;
  _Reader(this.text, this.style, this.holes);

  static final _name = RegExp(
    r'(?:sin⁻¹|cos⁻¹|tan⁻¹|logₐ|ʸ√|d/dx|Ran#|[A-Za-z]{2,})',
  );
  static final _plain = RegExp(r'[0-9.,]+');
  static final _power = RegExp(r'[−-]?\d*');
  static const _marks = {'²': '2', '³': '3', '⁻¹': '−1'};

  TextStyle _small(TextStyle style, [double by = .68]) =>
      style.copyWith(fontSize: max(9, (style.fontSize ?? 20) * by));

  _Box read() {
    final parts = <_Box>[];
    while (_at < text.length) {
      parts.add(_row(style));
      // A bracket or semicolon that belongs to nothing.
      if (_at < text.length) {
        parts.add(_Glyphs(text[_at], style, _at));
        _at++;
      }
    }
    return parts.isEmpty ? _Hole(style, 0, false) : _Row(parts);
  }

  bool _next(String sign) => text.startsWith(sign, _at);

  /// Everything up to a closing bracket or a semicolon.
  _Box _row(TextStyle style) {
    final parts = <_Box>[];
    // Nobody nests this deep; it only keeps nonsense from breaking anything.
    if (++_deep > 40) {
      final rest = _Glyphs(text.substring(_at), style, _at);
      _at = text.length;
      _deep--;
      return rest;
    }
    while (_at < text.length && !_next(')') && !_next(';')) {
      final from = _at;
      final part = _part(style, parts.isNotEmpty);
      if (_next('⁄')) {
        _at++;
        final top = _bare(part);
        final bottom = _operand(style, 1);
        parts.add(_Fraction(top, bottom, style, from, _at));
      } else {
        parts.add(part);
      }
    }
    _deep--;
    return parts.isEmpty ? _Hole(style, _at, holes) : _Row(parts);
  }

  /// The top of a fraction needs no brackets around it.
  static _Box _bare(_Box part) =>
      part is _Fence && !part.bars ? part.child : part;

  /// What a sign like the root works on, without its brackets.
  _Box _operand(TextStyle style, double by) {
    final small = by == 1 ? style : _small(style, by);
    if (_at >= text.length) return _Hole(small, _at, holes);
    if (_next('(')) {
      _at++;
      final inside = _row(small);
      if (_next(')')) _at++;
      return inside;
    }
    if (_next(')') || _next(';')) return _Hole(small, _at, holes);
    final parts = <_Box>[];
    if (_next('−') || _next('-')) {
      parts.add(_Glyphs('−', small, _at));
      _at++;
    }
    if (_at < text.length && !_next(')') && !_next(';')) {
      parts.add(_part(small, false));
    }
    return _Row(parts);
  }

  List<_Box> _list(TextStyle style, List<double> sizes) {
    // Behind the bracket that opened it.
    final parts = <_Box>[];
    for (var i = 0; i < sizes.length; i++) {
      parts.add(_row(sizes[i] == 1 ? style : _small(style, sizes[i])));
      if (i < sizes.length - 1) {
        if (!_next(';')) break;
        _at++;
      }
    }
    if (_next(')')) _at++;
    return parts;
  }

  _Box _part(TextStyle style, bool behind) {
    final from = _at, size = style.fontSize ?? 20;
    for (final MapEntry(key: mark, value: shown) in _marks.entries) {
      if (!_next(mark)) continue;
      _at += mark.length;
      return _Raised(
        _Glyphs(shown, _small(style), from, length: mark.length),
        size * .42,
      );
    }
    if (_next('^')) {
      _at++;
      final power = _operand(style, .68);
      return _Raised(power, size * .42);
    }
    if (_next('ᴇ')) {
      _at++;
      final ten = _Glyphs('×10', style, from, length: 1);
      final digits = _power.matchAsPrefix(text, _at)?.group(0) ?? '';
      final start = _at;
      _at += digits.length;
      return _Row([
        ten,
        _Raised(
          digits.isEmpty
              ? _Hole(_small(style), start, holes)
              : _Glyphs(digits.replaceFirst('-', '−'), _small(style), start),
          size * .42,
        ),
      ]);
    }
    if (_next('√') || _next('∛')) {
      final third = _next('∛');
      _at++;
      final inside = _operand(style, 1);
      return _Root(
        inside,
        third ? _Glyphs('3', _small(style, .55), from, length: 0) : null,
        style,
        from,
        _at,
      );
    }
    if (_next('(')) {
      _at++;
      final inside = _row(style);
      final closed = _next(')');
      if (closed) _at++;
      return _Fence(inside, style, from, _at, closed: closed);
    }
    for (final sign in const ['∫', 'Σ', 'Π']) {
      if (!_next('$sign(')) continue;
      _at += 2;
      final list = _list(style, const [1, .62, .62]);
      return _Row([
        _Large(
          sign,
          list.elementAtOrNull(2),
          list.elementAtOrNull(1),
          style,
          from,
        ),
        list.first,
        if (sign == '∫') _Glyphs(' dx', style, _at, length: 0),
      ]);
    }
    final name = _name.matchAsPrefix(text, _at)?.group(0);
    if (name != null) {
      _at += name.length;
      if (_next('(')) {
        switch (name) {
          case 'abs':
            _at++;
            final inside = _row(style);
            final closed = _next(')');
            if (closed) _at++;
            return _Fence(inside, style, from, _at, bars: true, closed: closed);
          case 'ʸ√':
            _at++;
            final list = _list(style, const [.55, 1]);
            return _Root(
              list.elementAtOrNull(1) ?? _Hole(style, _at, holes),
              list.first,
              style,
              from,
              _at,
            );
          case 'logₐ':
            _at++;
            final list = _list(style, const [.62, 1]);
            return _Row([
              _Glyphs('log', style, from, length: 0),
              _Raised(list.first, -size * .22),
              _Fence(
                list.elementAtOrNull(1) ?? _Hole(style, _at, holes),
                style,
                from,
                _at,
              ),
            ]);
          case 'd/dx':
            _at++;
            final list = _list(style, const [1, .62]);
            final small = _small(style, .86);
            return _Row([
              _Fraction(
                _Glyphs('d', small, from, length: 0),
                _Glyphs('dx', small, from, length: 0),
                style,
                from,
                from,
              ),
              _Fence(list.first, style, from, _at),
              if (list.elementAtOrNull(1) case final place?)
                _Raised(
                  _Row([
                    _Glyphs('x=', _small(style, .62), from, length: 0),
                    place,
                  ]),
                  -size * .3,
                ),
            ]);
        }
      }
      final word = name.endsWith('⁻¹')
          ? _Row([
              _Glyphs(
                name.substring(0, name.length - 2),
                style,
                from,
                length: name.length,
              ),
              _Raised(_Glyphs('−1', _small(style), _at, length: 0), size * .42),
            ])
          : _Glyphs(name, style, from, length: name.length);
      return word;
    }
    final plain = _plain.matchAsPrefix(text, _at)?.group(0);
    if (plain != null) {
      _at += plain.length;
      return _Glyphs(plain, style, from);
    }
    final sign = switch (text[_at++]) {
      '*' => '×',
      '/' || ':' => '÷',
      final other => other,
    };
    // A minus at the start belongs to the number behind it.
    final two =
        behind && const {'+', '−', '-', '×', '÷', '·', '='}.contains(sign);
    return _Glyphs(
      sign == '-' ? '−' : sign,
      RegExp('[A-Za-zπ]').hasMatch(sign)
          ? style.copyWith(fontStyle: FontStyle.italic)
          : style,
      from,
      before: two ? size * .14 : 0,
      after: two ? size * .14 : 0,
    );
  }
}

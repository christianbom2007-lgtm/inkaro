import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

/// A notebook of another app, before it becomes one of ours. Everything is in
/// points (72 per inch) from the upper left corner of its page.
class ForeignNote {
  final String app;
  final String? title;
  final List<ForeignPage> pages;

  /// What could not be taken over, in words for the person.
  final Set<String> missing;

  const ForeignNote({
    required this.app,
    this.title,
    required this.pages,
    this.missing = const {},
  });
}

class ForeignPage {
  final double width, height;

  /// The PDF pages lying below everything, such as a script or ruled paper.
  final List<ForeignPdf> pdfs;

  /// The colour of the paper as 0xAARRGGBB. White if null.
  final int? paper;

  /// From the bottom to the top.
  final List<ForeignItem> items;

  const ForeignPage({
    required this.width,
    required this.height,
    this.pdfs = const [],
    this.paper,
    this.items = const [],
  });
}

sealed class ForeignItem {
  const ForeignItem();
}

class ForeignPdf extends ForeignItem {
  final Uint8List bytes;
  final int page;
  final Rectangle<double> rect;
  const ForeignPdf(this.bytes, this.page, this.rect);
}

class ForeignPicture extends ForeignItem {
  final Uint8List bytes;
  final Rectangle<double> rect;

  /// The part of the picture that is shown, in its own dots.
  final Rectangle<double>? crop;

  /// In degrees, clockwise around the middle.
  final double rotation;
  const ForeignPicture(this.bytes, this.rect, {this.crop, this.rotation = 0});
}

typedef InkPoint = ({double x, double y, double width});

class ForeignInk extends ForeignItem {
  final List<InkPoint> points;
  final int color;
  final bool highlighter, pencil;
  const ForeignInk(
    this.points,
    this.color, {
    this.highlighter = false,
    this.pencil = false,
  });
}

typedef ShapePoint = ({
  double x,
  double y,
  Point<double>? before,
  Point<double>? after,
});

ShapePoint corner(double x, double y) =>
    (x: x, y: y, before: null, after: null);

/// A small filled head at the end of an arrow.
ForeignShape arrowHead(
  Point<double> from,
  Point<double> to,
  double width,
  int color,
) {
  final step = (to - from) * (1 / from.distanceTo(to));
  final back = to - step * (5 * width);
  final side = Point(-step.y, step.x) * (2.5 * width);
  return ForeignShape(
    [
      for (final e in [to, back + side, back - side, to]) corner(e.x, e.y),
    ],
    width / 2,
    color,
    fill: color,
  );
}

/// A line of straight and curved parts. It is closed if it ends where it began.
class ForeignShape extends ForeignItem {
  final List<ShapePoint> points;
  final double width;
  final int color;
  final int? fill;
  const ForeignShape(this.points, this.width, this.color, {this.fill});
}

class ForeignText extends ForeignItem {
  final double x, y;

  /// Where lines wrap. Null if the text has no limit.
  final double? width;
  final double rotation;
  final int? background;
  final List<ForeignLine> lines;
  const ForeignText(
    this.x,
    this.y,
    this.width,
    this.lines, {
    this.rotation = 0,
    this.background,
  });
}

enum TextSide { left, center, right, justify }

class ForeignLine {
  final TextSide side;
  final List<ForeignRun> runs;
  const ForeignLine(this.runs, {this.side = TextSide.left});
}

class ForeignRun {
  final String text;
  final double size;
  final int color;
  final int? background;
  final bool bold, italic, underline, strike;
  const ForeignRun(
    this.text, {
    this.size = 12,
    this.color = 0xFF000000,
    this.background,
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.strike = false,
  });
}

int argb(double r, double g, double b, [double a = 1]) {
  int part(double value) =>
      value.isFinite ? (value.clamp(0, 1) * 255).round() : 0;
  return part(a) << 24 | part(r) << 16 | part(g) << 8 | part(b);
}

/// Turns points around a middle, clockwise as seen on the page.
Point<double> turn(Point<double> point, Point<double> middle, double radians) {
  final x = point.x - middle.x, y = point.y - middle.y;
  final c = cos(radians), s = sin(radians);
  return Point(middle.x + x * c - y * s, middle.y + x * s + y * c);
}

/// The outline of a circle that was pulled into [rx] and [ry].
List<ShapePoint> ellipse(
  Point<double> middle,
  double rx,
  double ry, [
  double radians = 0,
]) {
  const k = .5522847498;
  Point<double> at(double x, double y) =>
      turn(Point(middle.x + x, middle.y + y), middle, radians);
  ShapePoint node(double x, double y) {
    // The handles lie along the edge, a quarter turn from the spoke.
    final before = at(x + y / ry * rx * k, y - x / rx * ry * k);
    final after = at(x - y / ry * rx * k, y + x / rx * ry * k);
    final point = at(x, y);
    return (x: point.x, y: point.y, before: before, after: after);
  }

  return [node(rx, 0), node(0, ry), node(-rx, 0), node(0, -ry), node(rx, 0)];
}

/// Reads numbers one after the other. Runs into a [RangeError] at the end of
/// the data, which every reader of a format takes as "damaged".
class ByteReader {
  final Uint8List bytes;
  final ByteData _data;
  int at;
  ByteReader(this.bytes, [this.at = 0]) : _data = ByteData.sublistView(bytes);

  int get left => bytes.length - at;

  int _skip(int count) {
    if (count < 0 || count > left) {
      throw RangeError.range(at + count, 0, bytes.length);
    }
    final from = at;
    at += count;
    return from;
  }

  int u8() => bytes[_skip(1)];
  int u16() => _data.getUint16(_skip(2), Endian.little);
  int i16() => _data.getInt16(_skip(2), Endian.little);
  int u32() => _data.getUint32(_skip(4), Endian.little);
  int i32() => _data.getInt32(_skip(4), Endian.little);
  double f16() => _half(u16());
  double f32() => _data.getFloat32(_skip(4), Endian.little);
  double f64() => _data.getFloat64(_skip(8), Endian.little);
  void skip(int count) => _skip(count);

  Uint8List take(int count) {
    final from = _skip(count);
    return Uint8List.sublistView(bytes, from, from + count);
  }

  String utf16(int units) {
    final from = _skip(units * 2);
    return String.fromCharCodes([
      for (var i = 0; i < units; i++)
        _data.getUint16(from + i * 2, Endian.little),
    ]);
  }

  static double _half(int bits) {
    final sign = bits & 0x8000 == 0 ? 1.0 : -1.0;
    final exponent = bits >> 10 & 31, fraction = bits & 1023;
    return switch (exponent) {
      0 => sign * fraction * pow(2, -24),
      31 => fraction == 0 ? sign * double.infinity : double.nan,
      _ => sign * (1 + fraction / 1024) * pow(2, exponent - 15),
    };
  }
}

/// The fields of a Protocol Buffers message, without knowing its description.
/// Broken ends are left out.
class Message {
  final _fields = <int, List<Object>>{};

  Message(Uint8List data) {
    final reader = ByteReader(data);
    try {
      while (reader.left > 0) {
        final key = varint(reader);
        final Object? value;
        switch (key & 7) {
          case 0:
            value = varint(reader);
          case 1:
            value = reader.f64();
          case 2:
            value = reader.take(varint(reader));
          case 5:
            value = reader.f32();
          case 3 || 4:
            value = null;
          default:
            return;
        }
        if (value != null) (_fields[key >> 3] ??= []).add(value);
      }
    } on RangeError {
      // Keep what was read until here.
    }
  }

  static int varint(ByteReader reader) {
    var result = 0;
    for (var shift = 0; shift < 64; shift += 7) {
      final byte = reader.u8();
      result |= (byte & 0x7F) << shift;
      if (byte & 0x80 == 0) return result;
    }
    throw RangeError('varint');
  }

  /// A row of messages, each with its length in front.
  static List<Uint8List> split(Uint8List data) {
    final reader = ByteReader(data);
    final result = <Uint8List>[];
    try {
      while (reader.left > 0) {
        result.add(reader.take(varint(reader)));
      }
    } on RangeError {
      // Keep what was read until here.
    }
    return result;
  }

  Iterable<int> get keys => _fields.keys;
  bool has(int key) => _fields.containsKey(key);
  int? integer(int key) => _first<int>(key);
  double? number(int key) => switch (_first<double>(key)) {
    final value? when value.isFinite => value,
    _ => null,
  };
  Uint8List? data(int key) => _first<Uint8List>(key);
  Message? message(int key) => switch (data(key)) {
    final data? => Message(data),
    null => null,
  };
  Iterable<Uint8List> all(int key) =>
      _fields[key]?.whereType<Uint8List>() ?? const [];
  String? text(int key) => switch (data(key)) {
    final data? => utf8.decode(data, allowMalformed: true),
    null => null,
  };

  T? _first<T extends Object>(int key) => switch (_fields[key]?.first) {
    final T value => value,
    _ => null,
  };
}

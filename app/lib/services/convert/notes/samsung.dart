import 'dart:math';
import 'dart:typed_data';

import 'package:butterfly/services/convert/file_check.dart';
import 'package:butterfly/services/convert/notes/model.dart';
import 'package:collection/collection.dart';

/// Reads the notebooks of Samsung Notes (.sdocx).
///
/// The format is not published. What is known about it comes from sdocx
/// (twangodev, GPL-3.0), see RECHTLICHES.md.
ForeignNote readSamsungNotes(SafeZip zip) => _Samsung(zip).read();

class _Record {
  final int kind;
  final Uint8List data;
  final List<_Record> children;
  const _Record(this.kind, this.data, this.children);
}

typedef _Frame = ({
  int kind,
  _Mask properties,
  _Mask fields,
  ByteReader fixed,
  ByteReader flexible,
});

class _Mask {
  final Uint8List _bytes;
  const _Mask(this._bytes);
  factory _Mask.read(ByteReader reader) => _Mask(reader.take(reader.u8()));

  bool has(int bit) =>
      bit >> 3 < _bytes.length && _bytes[bit >> 3] & 1 << (bit & 7) != 0;
  bool get isEmpty => _bytes.every((e) => e == 0);
}

typedef _Text = ({
  String text,
  List<_Span> spans,
  List<double> margins,
  List<(int, int)> sections,
});
typedef _Span = ({int kind, int from, int to, Uint8List value});

class _Samsung {
  final SafeZip zip;
  final missing = <String>{};
  final _names = <int, String>{};
  final _media = <int, String>{};

  _Samsung(this.zip);

  ForeignNote read() {
    _readMedia();
    _Text? body;
    String? title;
    try {
      (title, body) = _readNote();
    } on RangeError {
      // The pages can be read without it.
    }
    final pages = <ForeignPage>[];
    for (final (i, name) in _order().indexed) {
      final data = zip.read(name);
      if (data == null) continue;
      try {
        pages.add(_page(data, i, body));
      } on RangeError {
        missing.add('eine beschädigte Seite');
      }
    }
    if (pages.isEmpty) {
      throw const ImportRefused(
        'In diesem Samsung-Notes-Heft sind keine lesbaren Seiten. Ist es '
        'gesperrt, dann entsperre es zuerst oder teile es als PDF.',
      );
    }
    return ForeignNote(
      app: 'Samsung Notes',
      title: title,
      pages: pages,
      missing: missing,
    );
  }

  List<String> _order() {
    final files = zip.names
        .where((e) => e.endsWith('.page') && !e.contains('/'))
        .toList();
    final order = <String>[];
    try {
      final reader = ByteReader(zip.read('pageIdInfo.dat') ?? Uint8List(0));
      reader.skip(32);
      for (var i = reader.u16(); i > 0; i--) {
        order.add('${reader.utf16(reader.u16())}.page');
        reader.skip(32);
      }
    } on RangeError {
      // Then in the order of the archive.
    }
    return {...order.where(files.contains), ...files}.toList();
  }

  void _readMedia() {
    final files = zip.names.where((e) => e.startsWith('media/')).toList();
    for (final file in files) {
      final number = RegExp(r'^media/(\d+)@').firstMatch(file)?.group(1);
      if (number != null) _media[int.parse(number)] = file;
    }
    try {
      final reader = ByteReader(
        zip.read('media/mediaInfo.dat') ?? Uint8List(0),
      );
      reader.skip(4);
      for (var i = reader.u16(); i > 0; i--) {
        final record = ByteReader(reader.take(reader.u32()));
        final id = record.u32();
        final name = 'media/${record.utf16(record.u16())}';
        if (zip.has(name)) _media[id] = name;
      }
    } on RangeError {
      // The names of the files say the same.
    }
  }

  final _files = <String, Uint8List?>{};
  Uint8List? _file(int id) => switch (_media[id]) {
    final name? => _files[name] ??= zip.read(name),
    null => null,
  };

  static void _optionalText(ByteReader reader) {
    final length = reader.u16();
    if (length != 0xFFFF) reader.skip(length * 2);
  }

  (String?, _Text?) _readNote() {
    final reader = ByteReader(zip.read('note.note') ?? Uint8List(0));
    final more = reader.u32();
    _Mask.read(reader);
    final fields = _Mask.read(reader);
    reader.skip(4);
    _optionalText(reader);
    // Revision, two times, four sizes and the oldest version.
    reader.skip(4 + 16 + 20);
    final title = _textOf(reader.take(reader.u32()));
    final body = _textOf(reader.take(reader.u32()));
    try {
      _readNames(ByteReader(reader.bytes, more), fields);
    } on RangeError {
      // Without the names of the pens all of them write like a pen.
    }
    final name = title?.text.trim() ?? '';
    return (name.isEmpty ? null : name, body);
  }

  /// The names of the pens are kept once for the whole notebook.
  void _readNames(ByteReader reader, _Mask fields) {
    for (var bit = 0; bit <= 10; bit++) {
      if (!fields.has(bit)) continue;
      switch (bit) {
        case 0 || 6:
          _optionalText(reader);
        case 1:
          reader.skip(8);
          _optionalText(reader);
        case 2:
          for (var i = 0; i < 3; i++) {
            _optionalText(reader);
          }
          reader.skip(4);
        case 3:
          reader.skip(16);
        case 7:
          reader.skip(4);
        case 9:
          reader.skip(12);
        case 10:
          reader.skip(4);
          for (var i = reader.u16(); i > 0; i--) {
            final id = reader.u32();
            _names[id] = reader.utf16(reader.u16());
          }
        default:
          return;
      }
    }
  }

  ForeignPage _page(Uint8List data, int index, _Text? body) {
    final reader = ByteReader(data);
    final layerAt = reader.u32(), more = reader.u32();
    _Mask.read(reader);
    final fields = _Mask.read(reader);
    reader.skip(4);
    final pageWidth = reader.u32().toDouble();
    final pageHeight = reader.u32().toDouble();
    reader.skip(8);
    _optionalText(reader);
    var version = 0;
    if (reader.left >= 12) {
      reader.skip(8);
      version = reader.u32();
    }
    if (pageWidth < 1 || pageHeight < 1 || pageWidth * pageHeight > 1e10) {
      throw RangeError('size');
    }
    // The size is in the dots of the device. The short side becomes A4.
    final scale = 595.28 / min(pageWidth, pageHeight);
    final area = Rectangle<double>(0, 0, pageWidth * scale, pageHeight * scale);

    int? paper, picture;
    final pdfs = <ForeignPdf>[];
    try {
      final flexible = ByteReader(data, more);
      for (var bit = 0; bit <= 8; bit++) {
        if (!fields.has(bit)) continue;
        switch (bit) {
          case 0:
            flexible.skip(32);
          case 1:
            for (var i = flexible.u16(); i > 0; i--) {
              _optionalText(flexible);
            }
          case 2:
            _optionalText(flexible);
          case 3:
            picture = flexible.i32();
          case 5:
            paper = flexible.u32();
          case 4 || 6 || 7:
            flexible.skip(4);
          case 8:
            for (var i = flexible.u16(); i > 0; i--) {
              final file = _file(flexible.i32());
              final page = flexible.i32();
              double side() =>
                  (version != 0 && version < 2034
                      ? flexible.f32()
                      : flexible.i32().toDouble()) *
                  scale;
              final (left, top) = (side(), side());
              final (right, bottom) = (side(), side());
              if (file == null) {
                missing.add('ein PDF, das nicht in der Datei liegt');
                continue;
              }
              pdfs.add(
                ForeignPdf(
                  file,
                  max(0, page),
                  right - left > 1 && bottom - top > 1
                      ? Rectangle(left, top, right - left, bottom - top)
                      : area,
                ),
              );
            }
        }
      }
    } on RangeError {
      // The strokes are more important than the paper.
    }

    final items = <ForeignItem>[
      if (picture != null)
        if (_file(picture) case final file?) ForeignPicture(file, area),
    ];
    if (body != null) {
      final text = _bodyOf(body, index, scale, area.width);
      if (text != null) items.add(text);
    }
    final layers = ByteReader(data, layerAt);
    final count = layers.u16(), current = layers.u16();
    for (var i = 0; i < count; i++) {
      layers.skip(layers.u32() - 4);
      final records = [
        for (var n = _limited(layers); n > 0; n--) _record(layers, 0),
      ];
      layers.skip(32);
      if (i == min(current, count - 1)) {
        for (final record in records) {
          _read(record, scale, items);
        }
      }
    }
    return ForeignPage(
      width: area.width,
      height: area.height,
      paper: paper == null || paper >> 24 == 0 ? null : paper | 0xFF000000,
      pdfs: pdfs,
      items: items,
    );
  }

  static int _limited(ByteReader reader) {
    final count = reader.u32();
    if (count > reader.left) throw RangeError.value(count);
    return count;
  }

  static _Record _record(ByteReader reader, int depth) {
    if (depth > 32) throw RangeError('depth');
    final kind = reader.u8(), children = reader.u16(), size = reader.u32();
    final data = reader.take(size - 32);
    reader.skip(32);
    return _Record(kind, data, [
      for (var i = 0; i < children; i++) _record(reader, depth + 1),
    ]);
  }

  static _Frame _frame(ByteReader reader) {
    final size = reader.u32();
    final data = ByteReader(reader.take(size - 4));
    final kind = data.i16();
    final offset = data.u32();
    final properties = _Mask.read(data), fields = _Mask.read(data);
    final end = offset == 0 && fields.isEmpty
        ? data.left
        : offset - 4 - data.at;
    return (
      kind: kind,
      properties: properties,
      fields: fields,
      fixed: ByteReader(data.take(end)),
      flexible: ByteReader(data.take(data.left)),
    );
  }

  static _Frame _next(ByteReader reader, int kind) {
    while (true) {
      final frame = _frame(reader);
      if (frame.kind == kind) return frame;
    }
  }

  static Rectangle<double> _box(ByteReader reader, double scale) {
    final x1 = reader.f64(), y1 = reader.f64();
    final x2 = reader.f64(), y2 = reader.f64();
    if (![x1, y1, x2, y2].every((e) => e.isFinite)) throw RangeError('box');
    return Rectangle(
      min(x1, x2) * scale,
      min(y1, y2) * scale,
      (x2 - x1).abs() * scale,
      (y2 - y1).abs() * scale,
    );
  }

  void _read(_Record record, double scale, List<ForeignItem> into) {
    try {
      final reader = ByteReader(record.data);
      final base = _frame(reader);
      // Bit 3 says that it can be seen.
      if (!base.properties.has(3)) return;
      base.fixed.skip(4);
      base.fixed.skip(base.fixed.u16() + 8);
      final box = _box(base.fixed, scale);
      final rotation = base.fields.has(0) ? base.flexible.f32() : 0.0;
      switch (record.kind) {
        case 1:
          final parts = base.fields.has(1) ? base.flexible.u16() : 0;
          final stroke = _stroke(_next(reader, 1), scale, parts);
          if (stroke != null) into.add(stroke);
        case 2:
          final frame = _next(reader, 7);
          if (!frame.fields.has(0)) break;
          final text = _text(frame.flexible);
          final (left, top, right) = (
            text.margins[0] * scale,
            text.margins[1] * scale,
            text.margins[2] * scale,
          );
          final lines = _lines(text, 0, text.text.length, scale);
          if (lines.isEmpty) break;
          into.add(
            ForeignText(
              box.left + left,
              box.top + top,
              max(10, box.width - left - right),
              lines,
              rotation: rotation,
            ),
          );
        case 3:
          final picture = _picture(reader, box, rotation, scale);
          if (picture == null) {
            missing.add('ein Bild');
          } else {
            into.add(picture);
          }
        case 4:
          // A group. What is in it follows below.
          break;
        case 7 || 8:
          final shape = _shape(record.kind, reader, scale);
          if (shape == null) {
            missing.add('einzelne besondere Formen');
          } else {
            into.addAll(shape);
          }
        case 10:
          missing.add('Tonaufnahmen');
        case 11:
          missing.add('Formeln');
        default:
          missing.add('einzelne besondere Inhalte');
      }
    } on RangeError {
      missing.add('einzelne unlesbare Inhalte');
    }
    for (final child in record.children) {
      _read(child, scale, into);
    }
  }

  ForeignInk? _stroke(_Frame frame, double scale, int parts) {
    final data = frame.fixed;
    final count = data.u16();
    final packed = frame.properties.has(0);
    // Property 3 is what the eraser left behind.
    if (count == 0 || frame.properties.has(3)) return null;
    double step(int raw, double unit) =>
        (raw & 0x8000 == 0 ? 1 : -1) * (raw & 0x7FFF) / unit;
    List<double> channel() {
      var value = data.f32();
      return [
        value,
        for (var i = 1; i < count; i++)
          value = packed ? value + step(data.u16(), 4096) : data.f32(),
      ];
    }

    var x = data.f64(), y = data.f64();
    final points = [
      Point(x, y),
      for (var i = 1; i < count; i++)
        packed
            ? Point(x += step(data.u16(), 32), y += step(data.u16(), 32))
            : Point(data.f64(), data.f64()),
    ];
    final pressure = channel();
    if (!points.every((e) => e.x.isFinite && e.y.isFinite)) return null;

    final style = frame.flexible;
    var color = 0xFF000000, size = .8, name = '';
    double? fixed;
    try {
      for (var bit = 0; bit <= 8; bit++) {
        if (!frame.fields.has(bit)) continue;
        switch (bit) {
          case 0 || 7:
            name = _names[style.i32()] ?? name;
          case 1:
            style.skip(4);
          case 2:
            color = style.u32();
          case 3:
            size = style.f32();
          case 4:
            style.skip(1);
          case 5:
            style.skip(parts * 4);
          case 8:
            fixed = style.f32();
          default:
            throw RangeError.value(bit);
        }
      }
    } on RangeError {
      // What comes after the size is only decoration.
    }
    name = name.split('.').last.toLowerCase();
    final highlighter =
        frame.properties.has(6) ||
        name.contains('marker') ||
        name.contains('highlighter');
    if (fixed != null && fixed > 0 && fixed.isFinite) size = fixed;
    if (!size.isFinite || size <= 0) size = .8;
    if (color >> 24 == 0) color |= 0xFF000000;
    // Only these get wider when they are pressed harder.
    final soft = const [
      'fountain',
      'brush',
      'calligraphy',
      'chinese',
    ].any(name.contains);
    return ForeignInk(
      [
        for (final (i, point) in points.indexed)
          (
            x: point.x * scale,
            y: point.y * scale,
            width:
                size *
                scale *
                (soft && pressure[i].isFinite
                    ? (.35 + pressure[i]).clamp(.35, 1.2)
                    : 1),
          ),
      ],
      color,
      highlighter: highlighter,
      pencil: name.contains('pencil') || name.contains('crayon'),
    );
  }

  ForeignPicture? _picture(
    ByteReader reader,
    Rectangle<double> box,
    double rotation,
    double scale,
  ) {
    final frame = _next(reader, 7), fields = frame.flexible;
    int? id;
    for (final bit in const [0, 1, 2, 3, 4, 5]) {
      if (!frame.fields.has(bit)) continue;
      switch (bit) {
        case 0:
          fields.skip(fields.u32());
        case 1:
          fields.skip(1);
        case 5:
          fields.skip(4);
          if (fields.u8() != 2) return null;
          fields.skip(1);
          id = fields.i32();
        default:
          fields.skip(4);
      }
    }
    final file = id == null ? null : _file(id);
    if (file == null) return null;
    final tail = _next(reader, 3);
    Rectangle<double>? crop;
    if (tail.fields.has(1) && !tail.fields.has(0)) {
      final sides = [for (var i = 0; i < 4; i++) tail.flexible.i32()];
      crop = Rectangle(
        sides[0].toDouble(),
        sides[1].toDouble(),
        (sides[2] - sides[0]).toDouble(),
        (sides[3] - sides[1]).toDouble(),
      );
    }
    return ForeignPicture(
      file,
      box,
      rotation: rotation,
      crop: crop == null || crop.width < 1 || crop.height < 1 ? null : crop,
    );
  }

  static List<ForeignItem>? _shape(int kind, ByteReader reader, double scale) {
    final outline = _next(reader, 6);
    int? color = 0xFF000000;
    var width = 2.0, arrows = (false, false);
    if (!outline.fields.has(0) && !outline.fields.has(1)) {
      if (outline.fields.has(2)) {
        final paint = ByteReader(outline.flexible.take(outline.flexible.u32()));
        _Mask.read(paint);
        color = paint.u8() == 2 ? null : paint.u32();
      }
      if (outline.fields.has(3)) {
        final line = ByteReader(outline.flexible.take(outline.flexible.u32()));
        width = line.f32();
        line.skip(4);
        final begin = line.u8();
        line.skip(1);
        arrows = (begin != 0, line.u8() != 0);
      }
    }
    if (!width.isFinite || width < 0) width = 2;
    width *= scale;
    final frame = _next(reader, kind), fixed = frame.fixed;
    Point<double> point() {
      final x = fixed.f64(), y = fixed.f64();
      if (!x.isFinite || !y.isFinite) throw RangeError('point');
      return Point(x * scale, y * scale);
    }

    if (kind == 8) {
      fixed.skip(2);
      for (var i = fixed.u8(); i > 0; i--) {
        point();
      }
      final from = point(), to = point();
      var parts = [
        [corner(from.x, from.y), corner(to.x, to.y)],
      ];
      final fields = frame.flexible;
      if (frame.fields.has(3)) {
        if (frame.fields.has(0)) fields.skip(8);
        if (frame.fields.has(1)) fields.skip(4);
        if (frame.fields.has(2)) fields.skip(4);
        final path = _path(fields, scale);
        if (path.isNotEmpty) parts = path;
      }
      final ink = color ?? 0;
      return [
        for (final part in parts) ForeignShape(part, width, ink),
        if (from.distanceTo(to) > .01) ...[
          if (arrows.$1) arrowHead(to, from, width, ink),
          if (arrows.$2) arrowHead(from, to, width, ink),
        ],
      ];
    }

    final template = fixed.u32();
    final box = _box(fixed, scale);
    final angle = fixed.f32() * pi / 180;
    final path = ByteReader(fixed.take(fixed.u32()));
    int? fill;
    final fields = frame.flexible;
    try {
      if (frame.fields.has(0)) fields.skip(fields.u32());
      if (frame.fields.has(1)) fields.skip(1);
      for (final bit in const [2, 3, 4]) {
        if (frame.fields.has(bit)) fields.skip(4);
      }
      if (frame.fields.has(5)) {
        fields.skip(4);
        if (fields.u8() == 1) {
          final properties = _Mask.read(fields);
          final value = fields.u32();
          if (!properties.has(0) && value >> 24 != 0) fill = value;
        }
      }
    } on RangeError {
      // Then it stays empty inside.
    }
    if (color == null && fill == null) return const [];
    final middle = Point(box.left + box.width / 2, box.top + box.height / 2);
    List<List<ShapePoint>> parts;
    if (path.left > 0) {
      // Already turned to where it belongs.
      parts = _path(path, scale);
    } else if (template == 1) {
      parts = [ellipse(middle, box.width / 2, box.height / 2, angle)];
    } else {
      final corners = switch (template) {
        2 => [Point(middle.x, box.top), box.bottomRight, box.bottomLeft],
        3 => [box.topLeft, box.bottomRight, box.bottomLeft],
        4 => [box.topLeft, box.topRight, box.bottomRight, box.bottomLeft],
        8 => [
          Point(middle.x, box.top),
          Point(box.right, middle.y),
          Point(middle.x, box.bottom),
          Point(box.left, middle.y),
        ],
        _ => const <Point<double>>[],
      };
      if (corners.isEmpty) return null;
      parts = [
        [
          for (final e in [...corners, corners.first])
            if (turn(e, middle, angle) case final e) corner(e.x, e.y),
        ],
      ];
    }
    return [
      for (final part in parts)
        if (part.length > 1) ForeignShape(part, width, color ?? 0, fill: fill),
    ];
  }

  static List<List<ShapePoint>> _path(ByteReader reader, double scale) {
    final result = <List<ShapePoint>>[];
    Point<double> point() {
      final x = reader.f64(), y = reader.f64();
      if (!x.isFinite || !y.isFinite) throw RangeError('point');
      return Point(x * scale, y * scale);
    }

    void curve(Point<double> a, Point<double> b, Point<double> to) {
      final part = result.last, last = part.removeLast();
      part
        ..add((x: last.x, y: last.y, before: last.before, after: a))
        ..add((x: to.x, y: to.y, before: b, after: null));
    }

    for (var i = _limited(reader); i > 0; i--) {
      final verb = reader.u8();
      if (verb != 1 && verb != 5 && verb != 7 && result.isEmpty) {
        throw RangeError('path');
      }
      switch (verb) {
        case 1:
          final to = point();
          result.add([corner(to.x, to.y)]);
        case 2:
          final to = point();
          result.last.add(corner(to.x, to.y));
        case 3:
          final over = point(), to = point(), last = result.last.last;
          final from = Point(last.x, last.y);
          curve(from + (over - from) * (2 / 3), to + (over - to) * (2 / 3), to);
        case 4:
          curve(point(), point(), point());
        case 5:
          // Corner, size, first angle and how far around.
          final at = point(), size = point();
          final first = reader.f64() * pi / 180,
              sweep = reader.f64() * pi / 180;
          if (!first.isFinite || !sweep.isFinite) throw RangeError('path');
          final steps = max(2, (sweep.abs() / (pi / 18)).ceil().clamp(2, 72));
          result.add([
            for (var i = 0; i <= steps; i++)
              corner(
                at.x + size.x / 2 * (1 + cos(first + sweep * i / steps)),
                at.y + size.y / 2 * (1 + sin(first + sweep * i / steps)),
              ),
          ]);
        case 6:
          final first = result.last.first;
          if (result.last.last.x != first.x || result.last.last.y != first.y) {
            result.last.add(corner(first.x, first.y));
          }
        case 7:
          final a = point(), b = point();
          result.add(
            ellipse(
              Point((a.x + b.x) / 2, (a.y + b.y) / 2),
              max(.01, (a.x - b.x).abs() / 2),
              max(.01, (a.y - b.y).abs() / 2),
            ),
          );
        default:
          throw RangeError('path');
      }
    }
    return result;
  }

  static _Text? _textOf(Uint8List data) {
    final reader = ByteReader(data);
    final frame = _next(reader, 7);
    return frame.fields.has(0) ? _text(frame.flexible) : null;
  }

  static _Text _text(ByteReader source) {
    final reader = ByteReader(source.take(source.u32()));
    final text = reader.utf16(reader.u32());
    final spans = <_Span>[];
    for (var i = _limited(reader); i > 0; i--) {
      final span = ByteReader(reader.take(reader.u16()));
      final kind = span.u32(), from = span.u32(), to = span.u32();
      span.skip(4);
      spans.add((kind: kind, from: from, to: to, value: span.take(span.left)));
    }
    for (var i = _limited(reader); i > 0; i--) {
      reader.skip(reader.u16());
    }
    final margins = [
      for (var i = 0; i < 4; i++)
        if (reader.f32() case final value) value.isFinite ? value : 0.0,
    ];
    final sections = <(int, int)>[];
    if (reader.left >= 3) {
      reader.skip(1);
      try {
        for (var i = reader.u16(); i > 0; i--) {
          sections.add((reader.i32(), reader.i32()));
        }
      } on RangeError {
        sections.clear();
      }
    }
    return (text: text, spans: spans, margins: margins, sections: sections);
  }

  static List<ForeignLine> _lines(_Text text, int from, int to, double scale) {
    final content = text.text;
    to = min(to, content.length);
    if (from < 0 || from >= to) return const [];
    final cuts = {
      from,
      to,
      for (final span in text.spans) ...[span.from, span.to],
    }.where((e) => e >= from && e <= to).sorted((a, b) => a.compareTo(b));
    final lines = <List<ForeignRun>>[[]];
    for (final (start, end) in [
      for (var i = 1; i < cuts.length; i++) (cuts[i - 1], cuts[i]),
    ]) {
      var size = 17.0, color = 0xFF000000;
      int? background;
      var bold = false, italic = false, underline = false, strike = false;
      for (final span in text.spans) {
        if (span.from > start || span.to < end) continue;
        final value = ByteReader(span.value);
        bool on() => value.left < 2 || value.u16() == 1;
        switch (span.kind) {
          case 1 when value.left >= 4:
            color = value.u32() | 0xFF000000;
          case 3 when value.left >= 4:
            size = value.f32();
          case 5:
            bold = on();
          case 6:
            italic = on();
          case 7:
            underline = on();
          case 17 when value.left >= 4:
            final ground = value.u32();
            background = ground >> 24 == 0 ? null : ground;
          case 20:
            strike = on();
        }
      }
      if (!size.isFinite || size <= 0) size = 17;
      // Pictures inside of a text are only a placeholder there.
      final words = content.substring(start, end).replaceAll('\uFFFC', '');
      for (final (i, part) in words.split('\n').indexed) {
        if (i > 0) lines.add([]);
        if (part.isEmpty) continue;
        lines.last.add(
          ForeignRun(
            part,
            size: size * scale,
            color: color,
            background: background,
            bold: bold,
            italic: italic,
            underline: underline,
            strike: strike,
          ),
        );
      }
    }
    if (lines.every((e) => e.every((e) => e.text.trim().isEmpty))) {
      return const [];
    }
    return lines.map(ForeignLine.new).toList();
  }

  /// The text that runs through the whole notebook, cut where the pages end.
  static ForeignText? _bodyOf(
    _Text body,
    int page,
    double scale,
    double width,
  ) {
    final (from, length) = page < body.sections.length
        ? body.sections[page]
        : page == 0 && body.sections.isEmpty
        ? (0, body.text.length)
        : (0, 0);
    final lines = _lines(body, from, from + length, scale);
    if (lines.isEmpty) return null;
    final left = max(body.margins[0] * scale, 12.0);
    final right = max(body.margins[2] * scale, 12.0);
    return ForeignText(
      left,
      max(body.margins[1] * scale, 12),
      max(40, width - left - right),
      lines,
    );
  }
}

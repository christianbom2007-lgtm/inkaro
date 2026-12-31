import 'dart:math';
import 'dart:typed_data';

import 'package:butterfly/services/convert/file_check.dart';
import 'package:butterfly/services/convert/notes/model.dart';
import 'package:butterfly/services/convert/notes/rich_text_format.dart';
import 'package:collection/collection.dart';

/// Reads the notebooks of Goodnotes 5 and 6.
///
/// The format is not published. What is known about it comes from goodparse
/// (Franz Thiemann, GPL-3.0) and inkterop (CC BY 4.0), see RECHTLICHES.md.
ForeignNote readGoodnotes(SafeZip zip) => _Goodnotes(zip).read();

/// How many points one unit of the canvas is.
const _unit = 6 / 11;

/// Pens with an even line store their width in half points.
const _even = 11 / 12;

/// A pencil pressed down hard covers this much of the paper.
const _pencil = .65;

typedef _Sheet = ({String? file, Message? layer, String key});

class _Goodnotes {
  final SafeZip zip;
  final missing = <String>{};
  _Goodnotes(this.zip);

  ForeignNote read() {
    final sheets = _sheets();
    final pages = <ForeignPage>[];
    for (final sheet in sheets) {
      final data = zip.read(sheet.file!);
      if (data == null) continue;
      pages.add(_page(data, sheet.layer));
    }
    if (pages.isEmpty) {
      throw const ImportRefused('In diesem Goodnotes-Heft sind keine Seiten.');
    }
    return ForeignNote(app: 'Goodnotes', pages: pages, missing: missing);
  }

  static String? _uuid(Uint8List? data) {
    if (data == null) return null;
    return RegExp(r'[0-9A-Fa-f]{8}(-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}')
        .firstMatch(String.fromCharCodes(data))
        ?.group(0)
        ?.toUpperCase();
  }

  late final Map<String, String> _papers = {};

  /// The pages in their order. Everything that ever happened to the notebook
  /// is written down one after the other, the newest version counts.
  List<_Sheet> _sheets() {
    final files = zip.names.where((e) => e.startsWith('notes/')).toList()
      ..sort();
    // The log and the files differ in the last digit of a name.
    String short(String name) =>
        name.length < 32 ? name : name.substring(0, 32).toUpperCase();
    final byName = {for (final file in files) short(file.substring(6)): file};

    final layers = <String, Message>{};
    final created = <String>[];
    final deleted = <String>{};
    final layerOf = <String, (int, Uint8List)>{};
    final keyOf = <String, (int, Uint8List)>{};
    void assign(
      Map<String, (int, Uint8List)> to,
      String page,
      Message? register,
    ) {
      final value = register?.data(1);
      if (value == null || value.isEmpty) return;
      final version = register?.message(2)?.integer(1) ?? 0;
      if (version >= (to[page]?.$1 ?? -1)) to[page] = (version, value);
    }

    final log = zip.read('index.events.pb') ?? Uint8List(0);
    for (final record in Message.split(log).map(Message.new)) {
      final own = _uuid(record.data(1));
      if (own != null && record.message(2) != null) {
        final info = record.message(2)!;
        final better = info.has(8) || !(layers[own]?.has(8) ?? false);
        if (better && (info.has(4) || info.has(8))) layers[own] = info;
      }
      if (own != null && record.has(56)) deleted.add(short(own));
      if (own != null) {
        final file = _uuid(record.message(6)?.data(2));
        if (file != null) _papers[own] = file;
      }
      for (final operation in const [54, 3, 55]) {
        final body = record.message(operation);
        final page = _uuid(body?.data(2));
        if (body == null || page == null) continue;
        switch (operation) {
          case 54:
            created.add(page);
            assign(layerOf, page, body.message(3));
            assign(keyOf, page, body.message(4));
          case 3:
            assign(layerOf, page, body.message(3));
          case 55:
            assign(keyOf, page, body.message(3));
        }
      }
    }

    final result = <_Sheet>[
      for (final page in created)
        (
          file: byName[short(page)],
          layer: layers[_uuid(layerOf[page]?.$2)],
          key: String.fromCharCodes(keyOf[page]?.$2 ?? const []),
        ),
    ];
    mergeSort(result, compare: (a, b) => a.key.compareTo(b.key));
    result.removeWhere((e) => e.file == null);
    final known = {for (final sheet in result) sheet.file};
    // Pages that the log says nothing about, in the order of the list.
    final listed = [
      for (final record in Message.split(
        zip.read('index.notes.pb') ?? Uint8List(0),
      ))
        if (_uuid(Message(record).data(1)) case final name?)
          byName[short(name)],
    ].nonNulls;
    for (final file in {...listed, ...files}) {
      if (known.add(file)) result.add((file: file, layer: null, key: ''));
    }
    final seen = <String?>{};
    return [
      for (final sheet in result)
        if (seen.add(sheet.file) &&
            !deleted.contains(short(sheet.file!.substring(6))))
          sheet,
    ];
  }

  final _attachments = <String, Uint8List?>{};
  Uint8List? _attachment(String? name) {
    if (name == null) return null;
    return _attachments[name] ??=
        zip.read('attachments/$name') ??
        zip.read('attachments/${name.toLowerCase()}');
  }

  ForeignPage _page(Uint8List data, Message? layer) {
    // A4 if nothing is known about the size.
    var width = 595.28, height = 841.89;
    final size = layer?.message(8);
    final w = size?.number(1), h = size?.number(2);
    if (w != null && h != null && w > 50 && h > 50 && w < 20000 && h < 20000) {
      (width, height) = (w * _unit, h * _unit);
    }
    final paperName = _uuid(layer?.data(4));
    final paper = _attachment(_papers[paperName]) ?? _attachment(paperName);
    final area = Rectangle<double>(0, 0, width, height);

    final ink = <(String, List<ForeignItem>)>[];
    final pictures = <ForeignItem>[], texts = <ForeignItem>[];
    final fills = <String, int>{};
    final flow = <Message>[];
    Message? header;
    for (final record in Message.split(data)) {
      final message = Message(record);
      final kind = message.keys.singleOrNull;
      final body = kind == null ? null : message.message(kind);
      if (kind == null || body == null) {
        header = message;
        continue;
      }
      final id = _uuid(body.data(1)) ?? '';
      final own = _uuid(header?.data(1)) == id ? header : null;
      header = null;
      if (own?.integer(3) == 1 || body.integer(14) == 1) continue;
      switch (kind) {
        case 1:
          final file =
              _attachment(_uuid(own?.data(7))) ??
              _attachment(_uuid(own?.data(4)));
          final rect = _rect(body);
          if (file == null || rect == null) break;
          pictures.add(
            _isPdf(file)
                ? ForeignPdf(file, 0, rect)
                : ForeignPicture(file, rect),
          );
        case 7:
          try {
            ink.add((id, _stroke(body)));
          } on RangeError {
            missing.add('einzelne unlesbare Striche');
          } on FormatException {
            missing.add('einzelne unlesbare Striche');
          }
        case 8:
          final box = _textBox(body);
          if (box != null) texts.add(box);
        case 9:
          final target = _uuid(body.data(5));
          final color = _color(body.message(7));
          if (target != null && color != null) fills[target] = color;
        case 12:
          flow.add(body);
        case 21:
          final box = _textObject(body);
          if (box != null) texts.add(box);
        case 22:
          ink.add((id, _connector(body)));
      }
    }
    texts.addAll(_flow(flow, width));
    return ForeignPage(
      width: width,
      height: height,
      pdfs: [
        if (paper != null && _isPdf(paper))
          ForeignPdf(paper, max(0, (layer?.integer(5) ?? 1) - 1), area),
      ],
      items: [
        if (paper != null && !_isPdf(paper)) ForeignPicture(paper, area),
        ...pictures,
        // The topmost stroke comes first in the file.
        for (final (id, items) in ink.reversed)
          for (final item in items)
            if (item
                case ForeignShape(:final points, :final width, :final color)
                when fills.containsKey(id))
              ForeignShape(points, width, color, fill: fills[id])
            else
              item,
        ...texts,
      ],
    );
  }

  static bool _isPdf(Uint8List data) =>
      data.length > 4 &&
      data[0] == 0x25 &&
      data[1] == 0x50 &&
      data[2] == 0x44 &&
      data[3] == 0x46;

  static Point<double>? _point(Message? message) {
    final x = message?.number(1), y = message?.number(2);
    return x == null || y == null ? null : Point(x * _unit, y * _unit);
  }

  static Rectangle<double>? _rect(Message body) {
    final place = body.message(2);
    final at = _point(place?.message(1)), size = _point(place?.message(2));
    return at == null || size == null
        ? null
        : Rectangle(at.x, at.y, size.x, size.y);
  }

  static int? _color(Message? message, {double alpha = 1}) => message == null
      ? null
      : argb(
          message.number(1) ?? 0,
          message.number(2) ?? 0,
          message.number(3) ?? 0,
          message.number(4) ?? alpha,
        );

  static int _fade(int color, double part) =>
      ((color >>> 24) * part).round() << 24 | color & 0xFFFFFF;

  List<ForeignItem> _stroke(Message body) {
    final color = _color(body.message(4)) ?? 0xFF000000;
    final moved = _point(body.message(6)) ?? const Point(0.0, 0.0);
    final shape = body.message(9);
    if (shape != null) {
      final points = _outline(shape, moved);
      if (points != null) {
        final width = shape.number(15);
        return [
          ForeignShape(
            points,
            (width != null && width > .05 && width < 200 ? width : 10.3937) *
                _unit,
            color,
          ),
        ];
      }
    }
    final packed = body.all(2).firstWhereOrNull(isAppleLz4);
    if (packed == null) return const [];
    final (:paths, :pencil) = _readInk(unpackAppleLz4(packed));
    return [
      for (final path in paths)
        ForeignInk(
          [
            for (final e in path)
              (
                x: e.x * _unit + moved.x,
                y: e.y * _unit + moved.y,
                width: e.width * _unit,
              ),
          ],
          pencil == null ? color : _fade(color, pencil),
          highlighter: body.integer(5) == 1,
          pencil: pencil != null,
        ),
    ];
  }

  static List<ShapePoint>? _outline(Message shape, Point<double> moved) {
    ShapePoint at(Point<double> e) => corner(e.x + moved.x, e.y + moved.y);
    if (shape.message(1) case final polygon?) {
      final points = [
        for (final data in polygon.all(1)) ?_point(Message(data)),
      ];
      if (points.length > 1) return points.map(at).toList();
    }
    if (shape.message(2) case final curve?) {
      final from = _point(curve.message(1));
      final over = _point(curve.message(2));
      final to = _point(curve.message(3));
      if (from != null && over != null && to != null) {
        // The same curve with two handles instead of one.
        Point<double> handle(Point<double> end) =>
            end + (over - end) * (2 / 3) + moved;
        return [
          (
            x: from.x + moved.x,
            y: from.y + moved.y,
            before: null,
            after: handle(from),
          ),
          (
            x: to.x + moved.x,
            y: to.y + moved.y,
            before: handle(to),
            after: null,
          ),
        ];
      }
    }
    for (final kind in const [3, 4]) {
      final message = shape.message(kind);
      final middle = _point(message?.message(1));
      final size = _point(message?.message(2));
      if (middle == null || size == null) continue;
      final angle = message?.number(3) ?? 0;
      final center = middle + moved;
      if (kind == 4) return ellipse(center, size.x, size.y, angle);
      final (w, h) = (size.x / 2, size.y / 2);
      return [
        for (final (x, y) in [(-w, -h), (w, -h), (w, h), (-w, h), (-w, -h)])
          if (turn(Point(center.x + x, center.y + y), center, angle)
              case final e)
            corner(e.x, e.y),
      ];
    }
    return null;
  }

  static List<ForeignItem> _connector(Message body) {
    final route = body.message(21), style = body.message(32);
    final from = _point(route?.message(1)?.message(1));
    final to = _point(route?.message(3)?.message(1));
    if (from == null || to == null) return const [];
    final elbow = _point(route?.message(2));
    final points = [
      from,
      if (elbow != null)
        if (route?.integer(4) == 1) ...[
          Point(from.x, elbow.y),
          Point(to.x, elbow.y),
        ] else ...[
          Point(elbow.x, from.y),
          Point(elbow.x, to.y),
        ],
      to,
    ];
    final width = max(.1, style?.number(1) ?? 1) * _even * _unit;
    final color = _color(style?.message(3)?.message(1)) ?? 0xFF000000;
    final before = points.lastWhereOrNull((e) => e.distanceTo(to) > .01);
    return [
      ForeignShape([for (final e in points) corner(e.x, e.y)], width, color),
      if (before != null) arrowHead(before, to, width, color),
    ];
  }

  ForeignText? _textBox(Message body) {
    final rect = _rect(body);
    final rtf = body.keys
        .expand(body.all)
        .where((e) => String.fromCharCodes(e.take(64)).contains(r'\rtf1'))
        .lastOrNull;
    if (rect == null || rtf == null) return null;
    final lines = readRtf(rtf, scale: _unit);
    if (lines.isEmpty) return null;
    // Without its fourth value the ground is see-through.
    final ground = _color(body.message(9), alpha: 0);
    return ForeignText(
      // The text keeps this distance to the edges of its box.
      rect.left + 10 * _unit,
      rect.top + 8 * _unit,
      max(1, rect.width - 20 * _unit),
      lines,
      background: ground == null || ground >> 24 == 0 ? null : ground,
    );
  }

  static ForeignText? _textObject(Message body) {
    final at = _point(body.message(20)?.message(1));
    final content = body.message(32);
    final packed = content?.message(1)?.data(2);
    if (at == null || content == null || packed == null) return null;
    final Uint8List raw;
    try {
      raw = isAppleLz4(packed) ? unpackAppleLz4(packed) : packed;
    } on RangeError {
      return null;
    } on FormatException {
      return null;
    }
    final base = _style(content.message(5)?.message(1), const _Style());
    final lines = <(TextSide, List<ForeignRun>)>[(TextSide.left, [])];
    var number = 0, begun = false;
    for (final run in Message(raw).all(1).map(Message.new)) {
      final text = run.text(1);
      if (text == null) continue;
      final style = _style(run.message(2), base);
      final paragraph = run.message(3);
      final side = switch (paragraph?.integer(4)) {
        2 => TextSide.center,
        3 => TextSide.right,
        _ => TextSide.left,
      };
      final list = paragraph?.message(3);
      for (final (i, part) in text.split('\n').indexed) {
        if (i > 0) {
          lines.add((TextSide.left, []));
          begun = false;
        }
        if (part.isEmpty) continue;
        var words = part;
        if (!begun) {
          begun = true;
          lines.last = (side, lines.last.$2);
          final numbered = list?.integer(1) == 1;
          number = numbered ? number + 1 : 0;
          if (numbered) {
            words = '$number. $part';
          } else if (list != null && !list.has(1)) {
            words = '• $part';
          }
        }
        lines.last.$2.add(style.run(words));
      }
    }
    while (lines.isNotEmpty && lines.last.$2.isEmpty) {
      lines.removeLast();
    }
    if (lines.isEmpty) return null;
    final inset = content.message(10);
    final size = _point(content.message(2));
    return ForeignText(
      at.x + (inset?.number(2) ?? 0) * _unit,
      at.y + (inset?.number(1) ?? 0) * _unit,
      // The box fits its text tightly, but the font here may be broader.
      size == null || size.x <= 0
          ? null
          : size.x * (lines.first.$1 == TextSide.left ? 1.07 : 1),
      [for (final (side, runs) in lines) ForeignLine(runs, side: side)],
    );
  }

  static _Style _style(Message? message, _Style base) {
    if (message == null) return base;
    final weight = message.integer(60);
    bool flag(int key, bool other) =>
        message.has(key) ? message.integer(key) != 0 : other;
    return _Style(
      color: _color(message.message(3)) ?? base.color,
      size: switch (message.number(40)) {
        final size? when size > 0 => size,
        _ => base.size,
      },
      // -404 says "as before", -60 is the weight of plain text.
      bold: weight == null || weight == -404 ? base.bold : weight > -60,
      italic: flag(50, base.italic),
      underline: flag(2, base.underline),
      strike: flag(1, base.strike),
    );
  }

  /// Text that was typed right onto the page. It has no place of its own,
  /// Goodnotes lines up the paragraphs with these measures.
  static List<ForeignItem> _flow(List<Message> paragraphs, double pageWidth) {
    const margin = 44 * _unit, indent = 31 * _unit;
    if (paragraphs.isEmpty) return const [];
    int index(Message e) => e.message(13)?.message(1)?.integer(1) ?? 0;
    final sorted = paragraphs.toList();
    mergeSort(sorted, compare: (a, b) => index(a).compareTo(index(b)));
    final lines = <ForeignLine>[];
    final numbers = <int, int>{};
    for (final paragraph in sorted) {
      final rtf = paragraph.data(3);
      if (rtf == null) continue;
      final level = min(12, paragraph.message(27)?.integer(1) ?? 0);
      final own = readRtf(rtf, scale: _unit);
      if (own.isEmpty) {
        lines.add(const ForeignLine([]));
        continue;
      }
      final first = own.first.runs.first;
      final mark = RegExp('^(•|\\d+\\.)\t').firstMatch(first.text);
      numbers.removeWhere((key, _) => key > level);
      var start = '    ' * level;
      if (mark == null) {
        numbers.remove(level);
      } else if (mark.group(1) == '•') {
        numbers.remove(level);
        start += '•  ';
      } else {
        start += '${numbers[level] = (numbers[level] ?? 0) + 1}.  ';
      }
      own.first.runs[0] = ForeignRun(
        '$start${first.text.substring(mark?.end ?? 0)}',
        size: first.size,
        color: first.color,
        bold: first.bold,
        italic: first.italic,
        underline: first.underline,
        strike: first.strike,
      );
      lines.addAll(own);
    }
    return [
      ForeignText(
        margin,
        (91.63 - 20) * _unit,
        max(indent, pageWidth - 2 * margin),
        lines,
      ),
    ];
  }
}

class _Style {
  final int color;
  final double size;
  final bool bold, italic, underline, strike;
  const _Style({
    this.color = 0xFF000000,
    this.size = 24,
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.strike = false,
  });

  ForeignRun run(String text) => ForeignRun(
    text,
    size: size * _unit,
    color: color,
    bold: bold,
    italic: italic,
    underline: underline,
    strike: strike,
  );
}

/// The strokes and, for a pencil, how much of the color it leaves behind.
typedef _Ink = ({List<List<InkPoint>> paths, double? pencil});

/// Strokes say themselves how their numbers are laid out: v is a short number,
/// u and f are floats, A(..) is a list and S(..) a group.
_Ink _readInk(Uint8List raw) {
  final reader = ByteReader(raw);
  if (reader.u32() != 0x006C7074) throw const FormatException('tpl');
  reader.u32();
  final name = StringBuffer();
  for (var c = reader.u8(); c != 0; c = reader.u8()) {
    name.writeCharCode(c);
  }
  final layout = name.toString();
  List<int> flags() => [
    for (var i = 0, n = _count(reader, 2); i < n; i++) reader.u16(),
  ];
  List<double> floats(int size) => [
    for (var i = 0, n = _count(reader, 4 * size) * size; i < n; i++)
      reader.f32(),
  ];

  reader.u16();
  if (layout.startsWith('vA(v)A(u)A(u)')) {
    final nodes = flags();
    return (paths: _pressure(nodes, floats(1), floats(1), null), pencil: null);
  }
  if (!layout.startsWith('vuA(v)')) throw FormatException(layout);
  final width = reader.f32();
  final nodes = flags();
  if (layout.startsWith('vuA(v)A(u)A(u)')) {
    return (paths: _pressure(nodes, floats(1), floats(1), width), pencil: null);
  }
  if (layout.startsWith('vuA(v)A(S(uu))A(S(uuuu))')) {
    final starts = floats(2), parts = floats(4);
    InkPoint at(List<double> e, int i) =>
        (x: e[i], y: e[i + 1], width: width * _even);
    return (
      paths: _join(
        nodes,
        [for (var i = 0; i < starts.length; i += 2) at(starts, i)],
        [
          for (var i = 0; i < parts.length; i += 4)
            (at(parts, i), at(parts, i + 2)),
        ],
      ),
      pencil: null,
    );
  }
  if (layout.startsWith('vuA(v)A(S(uuuuu))A(S(uuuuuuuuuuu))')) {
    // A pencil: x, y, direction, tilt, pressure. Leaning it makes it broad.
    final starts = floats(5), parts = floats(11);
    InkPoint at(List<double> e, int i) {
      final cot = 1 / tan(e[i + 3].clamp(.51, pi / 2));
      return (
        x: e[i],
        y: e[i + 1],
        width: width * _even * (1 + 1.27 * (cot * cot - 1 / 3)),
      );
    }

    final paths = _join(
      nodes,
      [for (var i = 0; i < starts.length; i += 5) at(starts, i)],
      [
        for (var i = 0; i < parts.length; i += 11)
          (at(parts, i + 1), at(parts, i + 6)),
      ],
    );
    final pressures = [
      for (var i = 4; i < starts.length; i += 5) starts[i],
      for (var i = 0; i < parts.length; i += 11) ...[
        parts[i + 5],
        parts[i + 10],
      ],
    ].where((e) => e > 0);
    return (
      paths: paths,
      pencil:
          _pencil *
          (pressures.isEmpty ? 1 : sqrt(pressures.average.clamp(.1, 1))),
    );
  }
  throw FormatException(layout);
}

int _count(ByteReader reader, int size) {
  final count = reader.u32();
  if (count * size > reader.left) throw RangeError.value(count);
  return count;
}

List<List<InkPoint>> _pressure(
  List<int> nodes,
  List<double> starts,
  List<double> parts,
  double? width,
) {
  final moves = <InkPoint>[], curves = <(InkPoint, InkPoint)>[];
  var s = 0, p = 0;
  for (final node in nodes) {
    final own = width == null || node & 2 != 0;
    final extra = node & 4 != 0;
    InkPoint at(double x, double y, double half) =>
        (x: x, y: y, width: 2 * half);
    if (node & 1 == 0) {
      moves.add(at(starts[s], starts[s + 1], own ? starts[s + 2] : width));
      s += (own ? 3 : 2) + (extra ? 1 : 0);
    } else if (width == null) {
      curves.add((
        at(parts[p], parts[p + 1], parts[p + 2]),
        at(parts[p + 3], parts[p + 4], parts[p + 5]),
      ));
      p += 6 + (extra ? 3 : 0);
    } else {
      curves.add((
        at(parts[p], parts[p + 1], own ? parts[p + 4] : width),
        at(parts[p + 2], parts[p + 3], own ? parts[p + 5] : width),
      ));
      p += (own ? 6 : 4) + (extra ? 3 : 0);
    }
  }
  return _join(nodes, moves, curves);
}

List<List<InkPoint>> _join(
  List<int> nodes,
  List<InkPoint> moves,
  List<(InkPoint, InkPoint)> curves,
) {
  final paths = <List<InkPoint>>[];
  var m = 0, c = 0;
  for (final node in nodes) {
    if (node & 1 == 0) {
      paths.add([moves[m++]]);
      continue;
    }
    final (over, to) = curves[c++];
    final from = paths.last.last;
    // Enough steps to stay smooth, few enough to keep the notebook small.
    final length =
        sqrt(pow(over.x - from.x, 2) + pow(over.y - from.y, 2)) +
        sqrt(pow(to.x - over.x, 2) + pow(to.y - over.y, 2));
    final steps = length.isFinite ? (length / 4).ceil().clamp(1, 8) : 1;
    for (var i = 1; i <= steps; i++) {
      final t = i / steps, r = 1 - t;
      double mix(double a, double b, double c) =>
          r * r * a + 2 * r * t * b + t * t * c;
      paths.last.add((
        x: mix(from.x, over.x, to.x),
        y: mix(from.y, over.y, to.y),
        width: mix(from.width, over.width, to.width),
      ));
    }
  }
  return paths;
}

bool isAppleLz4(Uint8List data) =>
    data.length > 4 &&
    data[0] == 0x62 &&
    data[1] == 0x76 &&
    data[2] == 0x34 &&
    (data[3] == 0x31 || data[3] == 0x2D);

/// LZ4 in the container that Apple's own library writes.
Uint8List unpackAppleLz4(Uint8List data) {
  const limit = 64 * 1024 * 1024;
  final reader = ByteReader(data);
  final out = BytesBuilder(copy: false);
  while (reader.left >= 4) {
    final magic = String.fromCharCodes(reader.take(4));
    if (magic == r'bv4$') break;
    final size = reader.u32();
    if (size > limit || out.length + size > limit) {
      throw const FormatException('LZ4');
    }
    switch (magic) {
      case 'bv41':
        out.add(_unpackBlock(reader.take(reader.u32()), size));
      case 'bv4-':
        out.add(reader.take(size));
      default:
        throw const FormatException('LZ4');
    }
  }
  return out.takeBytes();
}

Uint8List _unpackBlock(Uint8List data, int size) {
  final reader = ByteReader(data);
  final out = Uint8List(size);
  var at = 0;
  int length(int start) {
    var result = start;
    if (start == 15) {
      for (var next = 255; next == 255;) {
        next = reader.u8();
        result += next;
      }
    }
    return result;
  }

  while (reader.left > 0) {
    final token = reader.u8();
    final plain = reader.take(length(token >> 4));
    out.setRange(at, at + plain.length, plain);
    at += plain.length;
    if (reader.left == 0) break;
    final back = reader.u16();
    final count = length(token & 15) + 4;
    if (back == 0 || back > at || at + count > size) {
      throw const FormatException('LZ4');
    }
    // One by one, because the source may reach into what is written here.
    for (var i = 0; i < count; i++, at++) {
      out[at] = out[at - back];
    }
  }
  if (at != size) throw const FormatException('LZ4');
  return out;
}

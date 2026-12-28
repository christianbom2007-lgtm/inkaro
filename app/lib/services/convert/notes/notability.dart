import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:butterfly/services/convert/file_check.dart';
import 'package:butterfly/services/convert/notes/archived_objects.dart';
import 'package:butterfly/services/convert/notes/model.dart';
import 'package:collection/collection.dart';

/// How large the pages of a PDF inside of the file are, in points. Notability
/// lays everything out below each other, so nothing has a place without it.
typedef PdfSizes = Map<String, List<(double, double)>>;

String? _session(SafeZip zip) => zip.names
    .where((e) => e == 'Session.plist' || e.endsWith('/Session.plist'))
    .firstOrNull;

/// The PDFs whose sizes [readNotability] has to know.
List<String> notabilityPdfs(SafeZip zip) => _session(zip) == null
    ? const []
    : [
        for (final name in zip.names)
          if (name.contains('PDFs/') && !name.endsWith('/')) name,
      ];

/// Reads notes of Notability in the old format (.note), as shared by the app
/// and written by its backups.
///
/// The format is not published. What is known about it comes from
/// notability-to-pdf (lh, MIT), see RECHTLICHES.md.
ForeignNote readNotability(SafeZip zip, PdfSizes sizes) {
  final file = _session(zip);
  final bytes = file == null ? null : zip.read(file, limit: 500 * 1024 * 1024);
  if (file == null || bytes == null || !ArchivedObjects.isOne(bytes)) {
    throw const ImportRefused(_unknown);
  }
  try {
    final folder = file.substring(0, file.length - 'Session.plist'.length);
    return _Notability(zip, folder, sizes, ArchivedObjects.open(bytes)).read();
  } on RangeError {
    throw const ImportRefused(_unknown);
  }
}

const _unknown =
    'Diese Notability-Datei kann ich nicht lesen. Teile die Notiz in '
    'Notability als PDF, das lässt sich immer übernehmen.';

typedef _Band = ({
  double width,
  double height,
  double top,
  double scale,
  ForeignPdf? pdf,
});

class _Notability {
  final SafeZip zip;
  final String folder;
  final PdfSizes sizes;
  final Archived root;
  final missing = <String>{};
  _Notability(this.zip, this.folder, this.sizes, this.root);

  late final Archived content = root['richText'];
  late final Archived paper =
      root['NBNoteTakingSessionDocumentPaperLayoutModelKey'];
  late final Archived attributes = paper['documentPaperAttributes'];
  late final bool a4 = attributes['paperSize'].text == 'a4';

  /// How wide the one long sheet is that everything is written on.
  late final double canvas = () {
    final locked = RegExp(r'lockedWidth:([\d.]+)')
        .firstMatch(attributes['paperSizingBehavior'].text ?? '')
        ?.group(1);
    final width =
        content['reflowState']['pageWidthInDocumentCoordsKey'].number ??
        double.tryParse(locked ?? '');
    if (width != null && width > 50 && width < 10000) return width;
    return (content['formatVersion'].integer ?? 0) >= 4 ? 574.0 : 768.0;
  }();

  ForeignNote read() {
    if (!content.exists) throw const ImportRefused(_unknown);
    final bands = _bands();
    final placed = <(double, int, ForeignItem Function(_Band))>[];
    var bottom = 0.0;
    void add(
      double top,
      double end,
      int order,
      ForeignItem Function(_Band) item,
    ) {
      placed.add((top, order, item));
      bottom = max(bottom, end);
    }

    _media(add);
    _ink(add);
    final native = a4 ? (595.28, 841.89) : (612.0, 803.25);
    final flow = _flow(content);
    void blank() {
      final scale = native.$1 / canvas;
      final last = bands.lastOrNull;
      bands.add((
        width: native.$1,
        height: native.$2,
        top: last == null ? 0 : last.top + last.height / last.scale,
        scale: scale,
        pdf: null,
      ));
    }

    if (bands.isEmpty) blank();
    while (bands.length < 2000 &&
        bands.last.top + bands.last.height / bands.last.scale < bottom) {
      blank();
    }
    final items = [for (final _ in bands) <(int, ForeignItem)>[]];
    for (final (top, order, item) in placed) {
      var index = bands.lastIndexWhere((e) => e.top <= top);
      if (index < 0) index = 0;
      items[index].add((order, item(bands[index])));
    }
    // Typed text has no place, it runs down from the first line.
    var page = 0, y = 0.0;
    var open = <ForeignLine>[];
    void close() {
      if (page < bands.length &&
          open.any((e) => e.runs.any((e) => e.text.trim().isNotEmpty))) {
        items[page].add((
          1 << 20,
          ForeignText(18, 12, bands[page].width - 74, open),
        ));
      }
      open = [];
      page++;
      y = 0;
    }

    for (final line in flow) {
      final band = page < bands.length ? bands[page] : bands.last;
      final size = line.runs.map((e) => e.size).fold(0.0, max);
      final letters = line.runs.fold(0, (sum, e) => sum + e.text.length);
      final rows = max(1, (letters * size * .5 / (band.width - 74)).ceil());
      final height = max(size, 8) * band.scale * 1.17 * rows;
      if (y > 0 && y + height > band.height - 12) {
        close();
        if (page >= bands.length) blank();
        if (page >= items.length) items.add([]);
      }
      y += height;
      final scale = bands[page].scale;
      open.add(ForeignLine([for (final run in line.runs) _sized(run, scale)]));
    }
    close();

    if (zip.names.any(
      (e) =>
          e.startsWith('${folder}Recordings/') &&
          !e.endsWith('.plist') &&
          !e.endsWith('/'),
    )) {
      missing.add('Tonaufnahmen');
    }
    return ForeignNote(
      app: 'Notability',
      missing: missing,
      pages: [
        for (final (i, band) in bands.indexed)
          ForeignPage(
            width: band.width,
            height: band.height,
            pdfs: [?band.pdf],
            items: [
              for (final (_, item) in items[i].sortedByCompare(
                (e) => e.$1,
                (a, b) => a.compareTo(b),
              ))
                item,
            ],
          ),
      ],
    );
  }

  List<_Band> _bands() {
    final versions = {
      for (final file in content['pdfFiles'].items)
        file['pdfFileName'].text: file['version'].integer ?? 1,
    };
    var layout = paper['pageLayoutArray'].items;
    if (layout.isEmpty) layout = content['pageLayoutArray'].items;
    final entries = [
      for (final (i, entry) in layout.indexed)
        (
          order: entry['kPageLayoutDocumentPageNumberKey'].integer ?? i + 1,
          file:
              entry['kPageLayoutPDFFileNameKey'].text ??
              entry['kPageLayoutPDFFileKey']['pdfFileName'].text,
          page: entry['kPageLayoutPDFPageNumberKey'].integer,
        ),
    ];
    mergeSort(entries, compare: (a, b) => a.order.compareTo(b.order));
    final bands = <_Band>[];
    var top = 0.0;
    for (final entry in entries) {
      var (width, height) = a4 ? (595.28, 841.89) : (612.0, 803.25);
      ForeignPdf? pdf;
      final page = entry.page;
      final name = '${folder}PDFs/${entry.file}';
      if (entry.file != null && page != null && page > 0 && page < 1000000) {
        final size = sizes[name]?.elementAtOrNull(page - 1);
        final bytes = _file(name);
        if (size == null || bytes == null || size.$1 < 1 || size.$2 < 1) {
          missing.add('ein PDF, das nicht in der Datei liegt');
        } else {
          final (w, h) = size;
          if (w > h) width = a4 ? 841.89 : 792;
          // The first versions did not make small pages larger.
          final own = w <= h && (versions[entry.file] ?? 1) < 2;
          final scale = own ? min(1.0, width / w) : width / w;
          height = h * scale;
          pdf = ForeignPdf(
            bytes,
            page - 1,
            Rectangle((width - w * scale) / 2, 0, w * scale, height),
          );
        }
      }
      final scale = width / canvas;
      bands.add((
        width: width,
        height: height,
        top: top,
        scale: scale,
        pdf: pdf,
      ));
      top += height / scale;
    }
    return bands;
  }

  final _files = <String, Uint8List?>{};
  Uint8List? _file(String name) => _files[name] ??= zip.read(name);

  /// The upper left corner of the long sheet is not that of the page.
  static Point<double> _place(_Band band, double x, double y) =>
      Point(x * band.scale + 12, (y - band.top) * band.scale - 4);

  void _ink(
    void Function(double, double, int, ForeignItem Function(_Band)) add,
  ) {
    final ink = content['Handwriting Overlay']['SpatialHash'];
    final points = ink['curvespoints'].data;
    final counts = ink['curvesnumpoints'].data;
    final widths = ink['curveswidth'].data;
    final colors = ink['curvescolors'].data;
    if (points == null || counts == null) return;
    final strokes = min(
      ink['numcurves'].integer ?? counts.length ~/ 4,
      counts.length ~/ 4,
    );
    final styles = ink['curvesstyles'].data;
    final point = ByteReader(points), count = ByteReader(counts);
    // Three floats without a fourth one, or four bytes.
    final floats = colors != null && colors.length >= strokes * 12;
    try {
      for (var i = 0; i < strokes; i++) {
        final line = [
          for (var n = count.i32(); n > 0; n--)
            if (Point(point.f32().toDouble(), point.f32().toDouble())
                case final e when e.x.isFinite && e.y.isFinite)
              e,
        ];
        final style = styles?.elementAtOrNull(i) ?? 3;
        if (line.isEmpty || style == 5) continue;
        var width = 2.0, color = 0xFF000000;
        if (widths != null && widths.length >= i * 4 + 4) {
          final value = ByteReader(widths, i * 4).f32();
          if (value.isFinite && value > 0) width = value;
        }
        if (colors != null && floats) {
          final part = ByteReader(colors, i * 12);
          color = argb(part.f32(), part.f32(), part.f32());
        } else if (colors != null && colors.length >= i * 4 + 4) {
          final [r, g, b, a] = colors.sublist(i * 4, i * 4 + 4);
          color = a << 24 | r << 16 | g << 8 | b;
        }
        if (color >> 24 == 0) continue;
        add(
          line.first.y,
          line.map((e) => e.y).max,
          0,
          (band) => ForeignInk(
            [
              for (final e in line)
                if (_place(band, e.x, e.y) case final at)
                  (x: at.x, y: at.y, width: width * band.scale),
            ],
            color,
            highlighter: style == 4,
          ),
        );
      }
    } on RangeError {
      missing.add('einzelne unlesbare Striche');
    }
  }

  void _media(
    void Function(double, double, int, ForeignItem Function(_Band)) add,
  ) {
    for (final media in content['mediaObjects'].items) {
      var origin = media['documentContentOrigin'].numbers;
      if (origin.length < 2) origin = media['documentOrigin'].numbers;
      final size = media['unscaledContentSize'].numbers;
      if (origin.length < 2) continue;
      final [x, y, ...] = origin;
      final (width, height) = size.length < 2 ? (0.0, 0.0) : (size[0], size[1]);
      // Below the writing, but in their own order.
      final order = (media['zIndex'].integer ?? 0).clamp(-9999, 9999) - 10000;
      final store = media['textStore'];
      if (store.exists) {
        final lines = _flow(store);
        if (lines.isEmpty) continue;
        add(y, y + height, order + 30000, (band) {
          final at = _place(band, x, y);
          return ForeignText(
            at.x,
            at.y,
            width > 0 ? width * band.scale : null,
            [
              for (final line in lines)
                ForeignLine([
                  for (final run in line.runs) _sized(run, band.scale),
                ]),
            ],
          );
        });
        continue;
      }
      final figure = media['figure']['FigureBackgroundObjectKey'];
      final path = [
        media['contentSnapshot'],
        figure['kImageObjectSnapshotKey'],
        figure['kImageObjectSnapshotKey']['snapshot'],
      ].map((e) => e['relativePath'].text).nonNulls.firstOrNull;
      final file = path == null || !path.startsWith('Images/')
          ? null
          : _file('$folder$path');
      if (file == null || width <= 0 || height <= 0) {
        missing.add('einzelne Bilder oder Einfügungen');
        continue;
      }
      add(y, y + height, order, (band) {
        final at = _place(band, x, y);
        return ForeignPicture(
          file,
          Rectangle(at.x, at.y, width * band.scale, height * band.scale),
          rotation: media['rotationDegrees'].number ?? 0,
        );
      });
    }
  }

  static ForeignRun _sized(ForeignRun run, double scale) => ForeignRun(
    run.text,
    size: run.size * scale,
    color: run.color,
    bold: run.bold,
    italic: run.italic,
  );

  static List<ForeignLine> _flow(Archived source) {
    final newer =
        source['NBAttributedBackingString']['NBAttributedBackingStringCodingKey'];
    var text = newer['stringKey'].text, parts = newer['subRangesKey'].items;
    if (text == null) {
      final older = source['attributedString'];
      text = older['stringKey'].text ?? older.items.firstOrNull?.text;
      parts = older['subRangesKey'].items;
      if (parts.isEmpty) parts = older.items.elementAtOrNull(1)?.items ?? [];
    }
    if (text == null || text.trim().isEmpty) return const [];
    final lines = <List<ForeignRun>>[[]];
    void write(String words, double size, int color, String font) {
      for (final (i, part) in words.split('\n').indexed) {
        if (i > 0) lines.add([]);
        if (part.isEmpty) continue;
        lines.last.add(
          ForeignRun(
            part,
            size: size,
            color: color,
            bold: font.contains('bold'),
            italic: font.contains('italic') || font.contains('oblique'),
          ),
        );
      }
    }

    var end = 0;
    for (final part in parts) {
      var range = part['subRangeRangeKey'].numbers;
      if (range.length < 2) range = part['NSRange'].numbers;
      if (range.length < 2) continue;
      final from = max(end, range[0].round());
      final to = min(text.length, (range[0] + range[1]).round());
      if (from >= to) continue;
      final font = part['subRangeFontKey'];
      final name =
          font['NSFontNameAttribute'].text ?? font.items.firstOrNull?.text;
      final size =
          font['NSFontSizeAttribute'].number ??
          font.items.elementAtOrNull(1)?.number;
      final numbers = part['subRangeColorCrossPlatformKey'].numbers;
      final color = part['subRangeColorKey'];
      if (from > end) write(text.substring(end, from), 12, 0xFF000000, '');
      write(
        text.substring(from, to),
        size != null && size > 0 ? size : 12,
        numbers.length >= 4
            ? argb(numbers[0], numbers[1], numbers[2], numbers[3])
            : argb(
                color['UIRed'].number ?? 0,
                color['UIGreen'].number ?? 0,
                color['UIBlue'].number ?? 0,
              ),
        name?.toLowerCase() ?? '',
      );
      end = to;
    }
    if (end < text.length) write(text.substring(end), 12, 0xFF000000, '');
    return lines.map(ForeignLine.new).toList();
  }
}

/// Reads notes of the newest Notability (.ntb). Up to now only the strokes are
/// understood. What is known about it comes from inkterop (CC BY 4.0).
ForeignNote readNotabilityBundle(SafeZip zip) {
  final data = zip.read('noteBundle', limit: 500 * 1024 * 1024);
  if (data == null) throw const ImportRefused(_unknown);
  try {
    final root = _Table(data, ByteReader(data).u32());
    String? title;
    var width = 612.0, height = 792.0, strange = false;
    final strokes = <ForeignInk>[];
    for (final step in root.tables(6)) {
      final body = step.table(5);
      if (body == null) continue;
      switch (step.reader(4)?.u8()) {
        case 1:
          title = body.table(0)?.string(0) ?? title;
          final size = body.table(1)?.table(0)?.reader(3);
          if (size != null) {
            final w = size.f32(), h = size.f32();
            if (w > 50 && h > 50 && w < 10000 && h < 10000) {
              (width, height) = (w, h);
            }
          }
        case 15:
          final stroke = _bundled(body);
          if (stroke == null) {
            strange = true;
          } else {
            strokes.add(stroke);
          }
        default:
          strange = true;
      }
    }
    if (strokes.isEmpty) {
      throw const ImportRefused(
        'In dieser Notability-Datei habe ich keine Handschrift gefunden. '
        'Hintergründe, Bilder und Text im neuen Format kann bisher nur '
        'Notability selbst lesen. Teile die Notiz dort als PDF.',
      );
    }
    // One long sheet. It is cut between the pages, a stroke stays in one piece.
    final pages = <int, List<ForeignItem>>{};
    for (final stroke in strokes) {
      final page = (stroke.points.first.y / height).floor().clamp(0, 1999);
      (pages[page] ??= []).add(
        ForeignInk(
          [
            for (final e in stroke.points)
              (x: e.x, y: e.y - page * height, width: e.width),
          ],
          stroke.color,
          highlighter: stroke.highlighter,
          pencil: stroke.pencil,
        ),
      );
    }
    return ForeignNote(
      app: 'Notability',
      title: title == null || title.trim().isEmpty ? null : title.trim(),
      missing: {
        if (strange || zip.names.any((e) => e.contains('/')))
          'Hintergründe, Bilder, Text und Tonaufnahmen',
      },
      pages: [
        for (var i = 0; i <= pages.keys.max; i++)
          ForeignPage(width: width, height: height, items: pages[i] ?? []),
      ],
    );
  } on RangeError {
    throw const ImportRefused(_unknown);
  }
}

ForeignInk? _bundled(_Table body) {
  final origin = body.reader(1), color = body.reader(7);
  final size = body.reader(8)?.f32(), packed = body.bytes(9);
  if (origin == null || size == null || packed == null) return null;
  final ox = origin.f32(), oy = origin.f32();
  final tool = body.reader(4)?.u8() ?? 0;
  var ink = 0xFF000000;
  if (color != null) {
    final [r, g, b, a] = color.take(4);
    ink = a << 24 | r << 16 | g << 8 | b;
  }
  final reader = ByteReader(packed);
  final wide = reader.u8();
  if (wide > 1) return null;
  reader.skip(wide == 1 ? 11 : 7);
  Point<double> point() => wide == 1
      ? Point(reader.f32(), reader.f32())
      : Point(reader.f16(), reader.f16());
  var from = const Point(0.0, 0.0);
  final points = <InkPoint>[];
  (Point<double>, Point<double>, Point<double>)? curve;
  double? before;
  void draw(double width) {
    final (a, b, to) = curve ?? (from, from, from);
    final length = from.distanceTo(a) + a.distanceTo(b) + b.distanceTo(to);
    final steps = curve == null || !length.isFinite
        ? 1
        : (length / 2.5).ceil().clamp(1, 12);
    for (var i = 1; i <= steps; i++) {
      final t = i / steps, r = 1 - t;
      final at =
          from * (r * r * r) +
          a * (3 * r * r * t) +
          b * (3 * r * t * t) +
          to * (t * t * t);
      points.add((
        x: ox + at.x,
        y: oy + at.y,
        width: size * ((before ?? width) * r + width * t),
      ));
    }
    from = to;
    before = width;
  }

  while (reader.left > 6) {
    draw(reader.f16());
    reader.skip(5);
    curve = (point(), point(), point());
  }
  draw(reader.f16());
  if (points.any((e) => !e.x.isFinite || !e.y.isFinite || !e.width.isFinite)) {
    return null;
  }
  return ForeignInk(points, ink, highlighter: tool == 2, pencil: tool == 1);
}

/// A table of FlatBuffers, whose fields are only known by their number.
class _Table {
  final Uint8List _bytes;
  final int _at;
  late final List<int> _fields;

  _Table(this._bytes, this._at) {
    final list = _at - ByteReader(_bytes, _checked(_at)).i32();
    final reader = ByteReader(_bytes, _checked(list));
    final size = reader.u16();
    reader.skip(2);
    _fields = [for (var i = 4; i + 1 < size; i += 2) reader.u16()];
  }

  int _checked(int at) => RangeError.checkValueInInterval(at, 0, _bytes.length);

  ByteReader? reader(int field) =>
      field >= _fields.length || _fields[field] == 0
      ? null
      : ByteReader(_bytes, _checked(_at + _fields[field]));

  ByteReader? _far(int field) {
    final near = reader(field);
    if (near == null) return null;
    final at = near.at;
    return ByteReader(_bytes, _checked(at + near.u32()));
  }

  _Table? table(int field) => switch (_far(field)) {
    final far? => _Table(_bytes, far.at),
    null => null,
  };

  Uint8List? bytes(int field) {
    final far = _far(field);
    return far?.take(far.u32());
  }

  String? string(int field) => switch (bytes(field)) {
    final data? => utf8.decode(data, allowMalformed: true),
    null => null,
  };

  Iterable<_Table> tables(int field) sync* {
    final far = _far(field);
    if (far == null) return;
    for (var i = far.u32(); i > 0; i--) {
      final at = far.at;
      yield _Table(_bytes, _checked(at + far.u32()));
    }
  }
}

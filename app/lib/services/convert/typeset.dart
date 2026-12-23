import 'dart:async';
import 'dart:convert';
import 'dart:io' show ZLibEncoder;
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:butterfly/services/convert/font_file.dart';
import 'package:butterfly/services/convert/model.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';

/// Sets documents as PDF pages with real text, so that they stay sharp at every
/// zoom and can be searched.
Future<Uint8List> typeset(
  Pages pages, {
  void Function(double progress)? onProgress,
}) => _Typesetter(pages, onProgress).run();

const _families = ['Roboto', 'Roboto', 'RobotoMono', 'Roboto', 'RobotoMono'];
const _files = [
  'fonts/Roboto-Variable.ttf',
  'fonts/Roboto-Italic-Variable.ttf',
  'fonts/RobotoMono-Variable.ttf',
  // A PDF cannot make the variable ones bold.
  'fonts/Roboto-Bold.ttf',
  'fonts/RobotoMono-Bold.ttf',
];

String _n(double value) {
  if (!value.isFinite) return '0';
  final text = value.toStringAsFixed(2);
  return text.endsWith('.00') ? text.substring(0, text.length - 3) : text;
}

String _rgb(int color) => [
  for (final shift in [16, 8, 0]) _n(((color >> shift) & 255) / 255),
].join(' ');

class _Font(final FontFile file, final int number) {
  final used = <int, int>{};
}

/// A picture that is already part of the PDF.
class _Image(final int id, final double width, final double height);

class _Sheet {
  final ops = StringBuffer();
  final images = <int>{};

  /// Pieces that no font can draw. They follow as pictures.
  final late = <(ui.Image, Rect)>[];
}

/// The smallest piece that is not divided between two pages.
class _Strip {
  final double height;
  final void Function(_Sheet sheet, double x, double y)? paint;
  final bool keep;

  /// Room between paragraphs, which vanishes at the top of a page.
  bool get isSpace => paint == null;
  const _Strip(this.height, this.paint, {this.keep = false});
}

class _Row extends _Strip {
  final List<
    ({double x, double width, List<_Strip> strips, int? fill, bool merged})
  >
  cells;
  final double padding, width;
  final bool lines;
  final _Typesetter setter;

  _Row(
    this.setter,
    this.cells, {
    required this.width,
    required this.padding,
    required this.lines,
    double? height,
  }) : super(
         height ??
             2 * padding +
                 cells
                     .map((e) => e.strips.fold(0.0, (sum, s) => sum + s.height))
                     .fold(0.0, max),
         null,
       );

  @override
  bool get isSpace => false;

  void draw(_Sheet sheet, double x, double y) {
    for (final cell in cells) {
      if (cell.fill case final fill?) {
        setter.box(sheet, x + cell.x, y, cell.width, height, fill: fill);
      }
    }
    for (final cell in cells) {
      var top = y + padding;
      for (final strip in cell.strips) {
        setter.place(sheet, strip, x + cell.x + padding, top);
        top += strip.height;
      }
      if (!lines) continue;
      final right = x + cell.x + cell.width;
      sheet.ops.write(
        '.6 G .5 w ${_n(x + cell.x)} ${setter.up(y)} m '
        '${_n(x + cell.x)} ${setter.up(y + height)} l '
        '${_n(right)} ${setter.up(y + height)} l ${_n(right)} ${setter.up(y)} l '
        '${cell.merged ? '' : 's'}${cell.merged ? 'S' : ''}\n',
      );
    }
  }

  /// What fits into [room], and the rest. Null if not a single line does.
  (_Row, _Row)? split(double room) {
    final heads = <List<_Strip>>[], tails = <List<_Strip>>[];
    var any = false;
    for (final cell in cells) {
      var used = 2 * padding, count = 0;
      while (count < cell.strips.length &&
          used + cell.strips[count].height <= room) {
        used += cell.strips[count++].height;
      }
      any |= count > 0;
      heads.add(cell.strips.sublist(0, count));
      tails.add(cell.strips.sublist(count));
    }
    if (!any) return null;
    _Row part(List<List<_Strip>> strips) => _Row(
      setter,
      [
        for (final (i, e) in cells.indexed)
          (
            x: e.x,
            width: e.width,
            strips: strips[i],
            fill: e.fill,
            merged: e.merged,
          ),
      ],
      width: width,
      padding: padding,
      lines: lines,
    );
    return (part(heads), part(tails));
  }
}

class _Typesetter {
  final Pages pages;
  final void Function(double)? onProgress;
  final _objects = <Uint8List?>[];
  final _fonts = <_Font>[];
  final _images = <Picture, _Image?>{};
  late final double _height = pages.height;

  _Typesetter(this.pages, this.onProgress);

  int _reserve() {
    _objects.add(null);
    return _objects.length;
  }

  int _add(String text) {
    _objects.add(latin1.encode(text));
    return _objects.length;
  }

  int _stream(String entries, List<int> data, {bool pack = true}) {
    final body = pack ? ZLibEncoder().convert(data) : data;
    final out = BytesBuilder()
      ..add(
        latin1.encode(
          '<<$entries/Length ${body.length}'
          '${pack ? '/Filter/FlateDecode' : ''}>>stream\n',
        ),
      )
      ..add(body)
      ..add(latin1.encode('\nendstream'));
    _objects.add(out.takeBytes());
    return _objects.length;
  }

  String up(double y) => _n(_height - y);

  Future<Uint8List> run() async {
    for (final (i, file) in _files.indexed) {
      final data = await rootBundle.load(file);
      _fonts.add(_Font(FontFile(data), i));
    }
    // The mono font is only needed here.
    await _loadMono;
    await _loadPictures(pages.blocks);
    for (final box in pages.sheets?.expand((e) => e) ?? const <Box>[]) {
      if (box.picture case final picture?) await _picture(picture);
      await _loadPictures(box.blocks);
    }

    final root = _reserve(), resources = _reserve(), kids = <int>[];
    Future<void> finish(_Sheet sheet) async {
      for (final (image, rect) in sheet.late) {
        final id = await _embed(image);
        sheet
          ..images.add(id)
          ..ops.write(
            'q ${_n(rect.width)} 0 0 ${_n(rect.height)} ${_n(rect.left)} '
            '${up(rect.bottom)} cm /I$id Do Q\n',
          );
      }
      final content = _stream('', latin1.encode(sheet.ops.toString()));
      kids.add(
        _add(
          '<</Type/Page/Parent $root 0 R/Resources $resources 0 R'
          '/MediaBox[0 0 ${_n(pages.width)} ${_n(_height)}]'
          '/Contents $content 0 R>>',
        ),
      );
    }

    if (pages.sheets case final sheets?) {
      for (final (i, boxes) in sheets.indexed) {
        final sheet = _Sheet();
        for (final box in boxes) {
          _drawBox(sheet, box);
        }
        await finish(sheet);
        onProgress?.call(i / sheets.length);
        await Future<void>.delayed(Duration.zero);
      }
    } else {
      await _flow(finish);
    }

    final fonts = [for (final font in _fonts) _embedFont(font)];
    final images = _images.values.nonNulls.map((e) => e.id).toSet()
      ..addAll(_lateImages);
    _objects[root - 1] = latin1.encode(
      '<</Type/Pages/Count ${kids.length}'
      '/Kids[${kids.map((e) => '$e 0 R').join(' ')}]>>',
    );
    _objects[resources - 1] = latin1.encode(
      '<</Font<<${[for (final (i, e) in fonts.indexed) '/F$i $e 0 R'].join()}>>'
      '/XObject<<${images.map((e) => '/I$e $e 0 R').join()}>>>>',
    );
    final catalog = _add('<</Type/Catalog/Pages $root 0 R>>');
    final out = BytesBuilder(copy: false)
      ..add(latin1.encode('%PDF-1.5\n%\u00e2\u00e3\u00cf\u00d3\n'));
    final offsets = <int>[];
    for (final (i, object) in _objects.indexed) {
      offsets.add(out.length);
      out
        ..add(latin1.encode('${i + 1} 0 obj\n'))
        ..add(object!)
        ..add(latin1.encode('\nendobj\n'));
    }
    final xref = out.length;
    out.add(
      latin1.encode(
        'xref\n0 ${offsets.length + 1}\n0000000000 65535 f \n'
        '${offsets.map((e) => '${'$e'.padLeft(10, '0')} 00000 n \n').join()}'
        'trailer<</Size ${offsets.length + 1}/Root $catalog 0 R>>\n'
        'startxref\n$xref\n%%EOF\n',
      ),
    );
    return out.takeBytes();
  }

  static final _loadMono = () async {
    await ui.loadFontFromList(
      Uint8List.sublistView(await rootBundle.load(_files[2])),
      fontFamily: 'RobotoMono',
    );
  }();

  Future<void> _flow(Future<void> Function(_Sheet) finish) async {
    final room = pages.height - pages.bottom;
    final width = pages.width - pages.left - pages.right;
    var sheet = _Sheet(), y = pages.top, empty = true, count = 0;
    Future<void> next() async {
      await finish(sheet);
      if (++count > 3000) throw StateError('Das Dokument hat zu viele Seiten.');
      sheet = _Sheet();
      y = pages.top;
      empty = true;
    }

    for (final (i, block) in pages.blocks.indexed) {
      if (block is PageBreak) {
        if (!empty) await next();
        continue;
      }
      final strips = _layout([block], width);
      final heads = block is Grid
          ? strips.whereType<_Row>().take(block.head).toList()
          : const <_Row>[];
      // A heading does not stay alone at the bottom of a page.
      if (block is Para && block.keep && !empty) {
        final own = strips.fold(0.0, (sum, e) => sum + e.height);
        if (y + own + 36 > room) await next();
      }
      for (var strip in strips) {
        while (true) {
          if (strip.isSpace) {
            if (!empty) y += strip.height;
            break;
          }
          if (y + strip.height <= room + .5 || empty && strip is! _Row) {
            place(sheet, strip, pages.left, y);
            y += strip.height;
            empty = false;
            break;
          }
          if (strip is _Row &&
              (empty || strip.height > (room - pages.top) * .6)) {
            if (strip.split(room - y) case (final head, final tail)?) {
              place(sheet, head, pages.left, y);
              strip = tail;
              await next();
              continue;
            }
            if (empty) {
              place(sheet, strip, pages.left, y);
              y += strip.height;
              empty = false;
              break;
            }
          }
          await next();
          for (final head in heads) {
            if (identical(head, strip) || head.height > 120) break;
            place(sheet, head, pages.left, y);
            y += head.height;
          }
        }
      }
      if (i % 12 == 0) {
        onProgress?.call(i / pages.blocks.length);
        await Future<void>.delayed(Duration.zero);
      }
    }
    if (!empty || count == 0) await finish(sheet);
  }

  void place(_Sheet sheet, _Strip strip, double x, double y) =>
      strip is _Row ? strip.draw(sheet, x, y) : strip.paint?.call(sheet, x, y);

  void box(
    _Sheet sheet,
    double x,
    double y,
    double width,
    double height, {
    int? fill,
    int? border,
    bool round = false,
  }) {
    if (fill == null && border == null) return;
    final ops = sheet.ops..write('q ');
    if (fill != null) ops.write('${_rgb(fill)} rg ');
    if (border != null) ops.write('${_rgb(border)} RG 1 w ');
    if (round) {
      // Four curves instead of a circle.
      const k = .5523;
      final cx = x + width / 2, cy = _height - y - height / 2;
      final a = width / 2, b = height / 2;
      String p(double dx, double dy) => '${_n(cx + dx * a)} ${_n(cy + dy * b)}';
      ops.write(
        '${p(1, 0)} m ${p(1, k)} ${p(k, 1)} ${p(0, 1)} c '
        '${p(-k, 1)} ${p(-1, k)} ${p(-1, 0)} c '
        '${p(-1, -k)} ${p(-k, -1)} ${p(0, -1)} c '
        '${p(k, -1)} ${p(1, -k)} ${p(1, 0)} c h ',
      );
    } else {
      ops.write('${_n(x)} ${up(y + height)} ${_n(width)} ${_n(height)} re ');
    }
    ops.write(
      '${fill != null && border != null
          ? 'B'
          : fill != null
          ? 'f'
          : 'S'} Q\n',
    );
  }

  void _drawBox(_Sheet sheet, Box e) {
    if (e.line != 0) {
      sheet.ops.write(
        'q ${_rgb(e.border ?? 0)} RG 1.2 w ${_n(e.x)} '
        '${up(e.line == 1 ? e.y : e.y + e.height)} m ${_n(e.x + e.width)} '
        '${up(e.line == 1 ? e.y + e.height : e.y)} l S Q\n',
      );
      return;
    }
    box(
      sheet,
      e.x,
      e.y,
      e.width,
      e.height,
      fill: e.fill,
      border: e.border,
      round: e.round,
    );
    if (e.picture case final picture?) {
      _drawPicture(sheet, picture, Rect.fromLTWH(e.x, e.y, e.width, e.height));
    }
    if (e.blocks.isEmpty) return;
    final width = max(8.0, e.width - 2 * e.inset);
    final strips = _layout(e.blocks, width);
    final used = strips.fold(0.0, (sum, s) => sum + s.height);
    final spare = e.height - 2 * e.inset - used;
    var y = e.y + e.inset;
    // Too much text grows evenly out of its box, but never off the slide.
    if (e.anchor == 1) y += spare / 2;
    if (e.anchor == 2) y += spare;
    y = max(0, min(y, max(0, _height - used)));
    for (final strip in strips) {
      place(sheet, strip, e.x + e.inset, y);
      y += strip.height;
    }
  }

  void _drawPicture(_Sheet sheet, Picture picture, Rect rect) {
    final image = _images[picture];
    if (image == null) {
      box(sheet, rect.left, rect.top, rect.width, rect.height, fill: 0xEDEFF3);
      return;
    }
    sheet
      ..images.add(image.id)
      ..ops.write(
        'q ${_n(rect.width)} 0 0 ${_n(rect.height)} ${_n(rect.left)} '
        '${up(rect.bottom)} cm /I${image.id} Do Q\n',
      );
  }

  // ---- Lines ----------------------------------------------------------------

  List<_Strip> _layout(List<Block> blocks, double width) => [
    for (final block in blocks)
      ...switch (block) {
        PageBreak() => const <_Strip>[],
        Para() => _para(block, width),
        Grid() => _grid(block, width),
      },
  ];

  List<_Strip> _grid(Grid grid, double width) {
    final sum = grid.columns.fold(0.0, (a, b) => a + b);
    if (sum <= 0) return const [];
    final scale = min(1.0, width / sum);
    final edges = <double>[0];
    for (final column in grid.columns) {
      edges.add(edges.last + column * scale);
    }
    return [
      for (final row in grid.rows)
        () {
          int column = 0;
          final cells =
              <
                ({
                  double x,
                  double width,
                  List<_Strip> strips,
                  int? fill,
                  bool merged,
                })
              >[];
          for (final cell in row) {
            final to = min<int>(
              edges.length - 1,
              column + max<int>(1, cell.span),
            );
            if (to <= column) break;
            final wide = edges[to] - edges[column];
            cells.add((
              x: edges[column],
              width: wide,
              strips: _layout(cell.blocks, max(4, wide - 2 * grid.padding)),
              fill: cell.fill,
              merged: cell.merged,
            ));
            column = to;
          }
          return _Row(
            this,
            cells,
            width: edges.last,
            padding: grid.padding,
            lines: grid.lines,
          );
        }(),
    ];
  }

  ui.TextStyle _style(Span span, double line) => ui.TextStyle(
    color: Color(0xFF000000 | (span.color ?? 0)),
    fontFamily: span.mono ? 'RobotoMono' : 'Roboto',
    fontSize: span.shift == 0 ? span.size : span.size * .66,
    fontWeight: span.bold ? FontWeight.w700 : FontWeight.w400,
    fontVariations: [ui.FontVariation('wght', span.bold ? 700 : 400)],
    fontStyle: span.italic && !span.mono ? FontStyle.italic : FontStyle.normal,
    height: 1.2 * line / (span.shift == 0 ? 1 : .66),
  );

  List<_Strip> _para(Para para, double width) {
    final wide = max(4.0, width - para.left - para.right);
    final builder = ui.ParagraphBuilder(
      ui.ParagraphStyle(
        textAlign: switch (para.side) {
          TextSide.left => TextAlign.left,
          TextSide.center => TextAlign.center,
          TextSide.right => TextAlign.right,
          TextSide.justify => TextAlign.justify,
        },
        textDirection: TextDirection.ltr,
      ),
    );
    final indent = para.bullet == null && para.first > 0
        ? min(para.first, wide / 2)
        : 0.0;
    final ranges = <(int, Span)>[];
    final text = StringBuffer();
    if (indent > 0) {
      builder.addPlaceholder(
        indent,
        1,
        ui.PlaceholderAlignment.baseline,
        baseline: TextBaseline.alphabetic,
      );
      text.write('\uFFFC');
    }
    final pictures = <(int, Picture)>[];
    final spans = para.spans.isEmpty ? const [Span('')] : para.spans;
    for (final span in spans) {
      if (span.picture case final picture?) {
        final own = _images[picture];
        var w = picture.width > 0 ? picture.width : own?.width ?? 120;
        var h = picture.height > 0 ? picture.height : own?.height ?? 40;
        final fit = min(
          1.0,
          min(wide / w, (pages.height - pages.top - pages.bottom) * .95 / h),
        );
        (w, h) = (w * fit, h * fit);
        pictures.add((text.length, picture));
        builder.addPlaceholder(w, h, ui.PlaceholderAlignment.bottom);
        text.write('\uFFFC');
        continue;
      }
      final part = span.text
          .replaceAll('\uFFFC', '')
          .replaceAll('\t', '    ')
          // Points of the symbol fonts of Windows.
          .replaceAll(RegExp('[\uE000-\uF8FF]'), '•');
      ranges.add((text.length, span));
      builder
        ..pushStyle(_style(span, para.line))
        ..addText(part.isEmpty && spans.length == 1 ? '\u200B' : part)
        ..pop();
      text.write(part.isEmpty && spans.length == 1 ? '\u200B' : part);
    }
    final paragraph = builder.build()
      ..layout(ui.ParagraphConstraints(width: wide));
    final all = text.toString();
    final lines = paragraph.computeLineMetrics();
    final chunks = _chunks(paragraph, all, ranges);
    final boxes = paragraph.getBoxesForPlaceholders();
    final placed = <int, List<(Picture, Rect)>>{};
    for (final (i, (at, picture)) in pictures.indexed) {
      final box = boxes.elementAtOrNull(i + (indent > 0 ? 1 : 0));
      if (box == null) continue;
      (placed[paragraph.getLineNumberAt(at) ?? 0] ??= []).add((
        picture,
        box.toRect(),
      ));
    }
    List<_Chunk>? bullet;
    if (para.bullet case final mark?) {
      final first = para.spans.where((e) => e.picture == null).firstOrNull;
      final span = Span(
        mark,
        size: first?.size ?? 11,
        // The numbers of lines of code stay in the background.
        color: first?.mono ?? false ? 0x9AA2B0 : first?.color,
        bold: (first?.bold ?? false) && !(first?.mono ?? false),
        mono: first?.mono ?? false,
      );
      final small =
          (ui.ParagraphBuilder(ui.ParagraphStyle())
                ..pushStyle(_style(span, para.line))
                ..addText(mark))
              .build()
            ..layout(const ui.ParagraphConstraints(width: 400));
      bullet = _chunks(small, mark, [(0, span)])[0];
    }
    return [
      if (para.before > 0) _Strip(para.before, null),
      for (final (i, line) in lines.indexed)
        _Strip(line.height, (sheet, x, y) {
          final top = line.baseline - line.ascent;
          if (para.fill case final fill?) {
            box(sheet, x + para.left - 3, y, wide + 6, line.height, fill: fill);
          }
          if (i == 0 && bullet != null) {
            for (final chunk in bullet) {
              _drawChunk(
                sheet,
                chunk,
                x + para.left + min(para.first, -4 - chunk.width * .2),
                y + line.ascent,
              );
            }
          }
          for (final chunk in chunks[i] ?? const <_Chunk>[]) {
            _drawChunk(sheet, chunk, x + para.left, y + line.ascent);
          }
          for (final (picture, rect)
              in placed[i] ?? const <(Picture, Rect)>[]) {
            _drawPicture(
              sheet,
              picture,
              rect.shift(Offset(x + para.left, y - top)),
            );
          }
        }, keep: para.keep),
      if (para.after > 0) _Strip(para.after, null),
    ];
  }

  /// The words of a paragraph with their places, for each line.
  Map<int, List<_Chunk>> _chunks(
    ui.Paragraph paragraph,
    String text,
    List<(int, Span)> ranges,
  ) {
    final result = <int, List<_Chunk>>{};
    _Chunk? open;
    var range = 0, openLine = -1;
    for (var i = 0; i < text.length;) {
      final unit = text.codeUnitAt(i);
      if (unit == 0xFFFC || unit == 10 || unit == 0x200B) {
        open = null;
        i++;
        continue;
      }
      while (range + 1 < ranges.length && ranges[range + 1].$1 <= i) {
        range++;
        open = null;
      }
      final info = paragraph.getGlyphInfoAt(i);
      if (info == null) {
        i++;
        continue;
      }
      final to = max(i + 1, info.graphemeClusterCodeUnitRange.end);
      final cluster = text.substring(i, min(to, text.length));
      i = to;
      final bounds = info.graphemeClusterLayoutBounds;
      final span = ranges[range].$2;
      final blank = cluster.trim().isEmpty;
      // Blanks are only seen when something is drawn along them.
      if (blank && !span.underline && !span.strike && span.mark == null) {
        open = null;
        continue;
      }
      final line = paragraph.getLineNumberAt(i - cluster.length) ?? 0;
      final font =
          _fonts[span.mono
              ? (span.bold ? 4 : 2)
              : span.bold
              ? 3
              : span.italic
              ? 1
              : 0];
      final glyphs = [
        for (final rune in cluster.runes) font.file.glyph(rune) ?? -1,
      ];
      final known = !glyphs.contains(-1) || blank;
      if (open == null ||
          line != openLine ||
          open.known != known ||
          open.blank != blank ||
          bounds.left < open.left - .01) {
        open = _Chunk(span, font, bounds.left, known, blank);
        openLine = line;
        (result[line] ??= []).add(open);
      }
      open
        ..right = bounds.right
        ..text += cluster;
      if (known && !blank) {
        open.glyphs.addAll(glyphs);
        for (final (j, rune) in cluster.runes.indexed) {
          font.used[glyphs[j]] = rune;
        }
      }
    }
    return result;
  }

  void _drawChunk(_Sheet sheet, _Chunk chunk, double x, double baseline) {
    final span = chunk.span, ops = sheet.ops;
    final size = span.shift == 0 ? span.size : span.size * .66;
    final left = x + chunk.left;
    final y = baseline - span.shift * span.size * (span.shift > 0 ? .36 : .16);
    if (span.mark case final mark?) {
      box(
        sheet,
        left,
        baseline - span.size * .95,
        chunk.width,
        span.size * 1.2,
        fill: mark,
      );
    }
    final color = _rgb(span.color ?? 0);
    if (!chunk.blank && chunk.known) {
      final natural = chunk.glyphs.fold(
        0.0,
        (sum, e) => sum + chunk.font.file.advance(e) * size / 1000,
      );
      final stretch = natural <= 0 ? 100.0 : chunk.width / natural * 100;
      final slant = span.italic && (span.mono || span.bold) ? .2 : 0.0;
      ops.write(
        'q BT /F${chunk.font.number} ${_n(size)} Tf ${_n(stretch)} Tz '
        '$color rg '
        '1 0 ${_n(slant)} 1 ${_n(left)} ${up(y)} Tm '
        '<${chunk.glyphs.map((e) => e.toRadixString(16).padLeft(4, '0')).join()}>'
        ' Tj ET Q\n',
      );
    } else if (!chunk.blank) {
      final paragraph =
          (ui.ParagraphBuilder(ui.ParagraphStyle())
                ..pushStyle(_style(span, 1))
                ..addText(chunk.text))
              .build()
            ..layout(const ui.ParagraphConstraints(width: 2000));
      final metrics = paragraph.computeLineMetrics().firstOrNull;
      if (metrics != null && chunk.width > 0) {
        const scale = 4.0;
        final recorder = ui.PictureRecorder();
        ui.Canvas(recorder)
          ..scale(scale)
          ..drawParagraph(paragraph, Offset.zero);
        final picture = recorder.endRecording();
        final w = max(chunk.width, paragraph.longestLine);
        sheet.late.add((
          picture.toImageSync(
            (w * scale).ceil().clamp(1, 4000),
            (metrics.height * scale).ceil().clamp(1, 2000),
          ),
          Rect.fromLTWH(left, y - metrics.ascent, w, metrics.height),
        ));
        picture.dispose();
      }
    }
    for (final (on, offset) in [(span.underline, .12), (span.strike, -.28)]) {
      if (!on) continue;
      ops.write(
        '$color RG ${_n(max(.4, size * .05))} w ${_n(left)} '
        '${up(y + size * offset)} m ${_n(left + chunk.width)} '
        '${up(y + size * offset)} l S\n',
      );
    }
  }

  // ---- Pictures and fonts ---------------------------------------------------

  Future<void> _loadPictures(List<Block> blocks) async {
    for (final block in blocks) {
      switch (block) {
        case Para(:final spans):
          for (final span in spans) {
            if (span.picture case final picture?) await _picture(picture);
          }
        case Grid(:final rows):
          for (final cell in rows.expand((e) => e)) {
            await _loadPictures(cell.blocks);
          }
        case PageBreak():
      }
    }
  }

  final _byBytes = <Uint8List, _Image?>{};
  final _lateImages = <int>{};

  Future<void> _picture(Picture picture) async {
    if (_images.containsKey(picture)) return;
    if (_byBytes.containsKey(picture.bytes)) {
      _images[picture] = _byBytes[picture.bytes];
      return;
    }
    _Image? result;
    try {
      final buffer = await ui.ImmutableBuffer.fromUint8List(picture.bytes);
      final descriptor = await ui.ImageDescriptor.encoded(buffer);
      final (w, h) = (descriptor.width, descriptor.height);
      if (w > 0 && h > 0 && w * h <= 400000000) {
        // No page shows more than this.
        final scale = min(1.0, 2200 / max(w, h));
        final codec = await descriptor.instantiateCodec(
          targetWidth: scale < 1 ? (w * scale).round() : null,
          targetHeight: scale < 1 ? (h * scale).round() : null,
        );
        final image = (await codec.getNextFrame()).image;
        codec.dispose();
        final jpeg = picture.bytes;
        final id = scale == 1 && _isPlainJpeg(jpeg)
            ? _stream(
                '/Type/XObject/Subtype/Image/Width $w/Height $h'
                '/ColorSpace/DeviceRGB/BitsPerComponent 8/Filter/DCTDecode',
                jpeg,
                pack: false,
              )
            : await _embed(image);
        if (scale == 1 && _isPlainJpeg(jpeg)) image.dispose();
        _lateImages.add(id);
        result = _Image(id, w * .75, h * .75);
      }
      descriptor.dispose();
      buffer.dispose();
    } catch (_) {
      // Drawings of Windows, for example. An empty box shows the place.
    }
    _byBytes[picture.bytes] = _images[picture] = result;
  }

  /// Three colours and not turned by its camera.
  static bool _isPlainJpeg(Uint8List b) {
    if (b.length < 4 || b[0] != 0xFF || b[1] != 0xD8) return false;
    for (var i = 2; i + 9 < b.length && b[i] == 0xFF;) {
      final marker = b[i + 1];
      if (marker == 0xE1 || marker == 0xEE) return false;
      if (marker >= 0xC0 && marker <= 0xC2) return b[i + 9] == 3;
      i += 2 + (b[i + 2] << 8 | b[i + 3]);
    }
    return false;
  }

  Future<int> _embed(ui.Image image) async {
    final (w, h) = (image.width, image.height);
    final data = (await image.toByteData(
      format: ui.ImageByteFormat.rawStraightRgba,
    ))!.buffer.asUint8List();
    image.dispose();
    final rgb = Uint8List(w * h * 3), alpha = Uint8List(w * h);
    var clear = false;
    for (var i = 0, j = 0; i < alpha.length; i++, j += 3) {
      rgb[j] = data[4 * i];
      rgb[j + 1] = data[4 * i + 1];
      rgb[j + 2] = data[4 * i + 2];
      clear |= (alpha[i] = data[4 * i + 3]) != 255;
    }
    final size = '/Type/XObject/Subtype/Image/Width $w/Height $h';
    final mask = clear
        ? _stream('$size/ColorSpace/DeviceGray/BitsPerComponent 8', alpha)
        : null;
    final id = _stream(
      '$size/ColorSpace/DeviceRGB/BitsPerComponent 8'
      '${mask == null ? '' : '/SMask $mask 0 R'}',
      rgb,
    );
    _lateImages.add(id);
    return id;
  }

  int _embedFont(_Font font) {
    final used = font.used.keys.toList()..sort();
    final name = 'INKARO+${_families[font.number]}${font.number}';
    final file = font.file.subset(used.toSet());
    final program = _stream('/Length1 ${file.length}', file);
    final descriptor = _add(
      '<</Type/FontDescriptor/FontName/$name/Flags 4/FontBBox[-700 -300 2000 1100]'
      '/ItalicAngle 0/Ascent 930/Descent -245/CapHeight 711/StemV 80'
      '/FontFile2 $program 0 R>>',
    );
    final widths = used.map((e) => '$e[${_n(font.file.advance(e))}]').join();
    final child = _add(
      '<</Type/Font/Subtype/CIDFontType2/BaseFont/$name'
      '/CIDSystemInfo<</Registry(Adobe)/Ordering(Identity)/Supplement 0>>'
      '/CIDToGIDMap/Identity/FontDescriptor $descriptor 0 R/DW 500'
      '/W[$widths]>>',
    );
    String hex(int value) => value.toRadixString(16).padLeft(4, '0');
    final map = StringBuffer(
      '/CIDInit /ProcSet findresource begin 12 dict begin begincmap\n'
      '/CMapName /Inkaro def /CMapType 2 def\n'
      '1 begincodespacerange <0000> <FFFF> endcodespacerange\n',
    );
    for (var i = 0; i < used.length; i += 100) {
      final part = used.skip(i).take(100).toList();
      map.write('${part.length} beginbfchar\n');
      for (final glyph in part) {
        final units = String.fromCharCode(font.used[glyph]!).codeUnits;
        map.write('<${hex(glyph)}> <${units.map(hex).join()}>\n');
      }
      map.write('endbfchar\n');
    }
    map.write('endcmap end end');
    final unicode = _stream('', latin1.encode(map.toString()));
    return _add(
      '<</Type/Font/Subtype/Type0/BaseFont/$name/Encoding/Identity-H'
      '/DescendantFonts[$child 0 R]/ToUnicode $unicode 0 R>>',
    );
  }
}

class _Chunk {
  final Span span;
  final _Font font;
  final double left;
  final bool known, blank;
  final glyphs = <int>[];
  double right = 0;
  String text = '';
  _Chunk(this.span, this.font, this.left, this.known, this.blank);

  double get width => right - left;
}

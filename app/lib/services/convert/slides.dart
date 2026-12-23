import 'dart:math';

import 'package:butterfly/services/convert/file_check.dart';
import 'package:butterfly/services/convert/model.dart';
import 'package:butterfly/services/convert/word.dart';
import 'package:butterfly/services/convert/xml_tools.dart';
import 'package:xml/xml.dart';

/// PowerPoint, one page for every slide.
Pages readSlides(SafeZip zip) => _Slides(zip).read();

typedef _Place = ({double x, double y, double w, double h});

/// A part of the file with everything that it refers to.
class _Part(final XmlElement root, final Map<String, String> links) {
  _Part? above;
}

/// How a group moves and scales what is in it.
class _Map(final double sx, final double sy, final double dx, final double dy) {
  static final none = _Map(1, 1, 0, 0);
  _Place call(_Place e) =>
      (x: e.x * sx + dx, y: e.y * sy + dy, w: e.w * sx, h: e.h * sy);
}

class _Slides {
  final SafeZip zip;
  final missing = <String>{};
  final _parts = <String, _Part?>{};
  final _theme = <String, int>{};
  final _pictures = <String, Picture?>{};
  XmlElement? _texts;

  _Slides(this.zip);

  Pages read() {
    final show = zip.xml('ppt/presentation.xml');
    if (show == null) throw const ImportRefused('Die Präsentation ist leer.');
    final links = zip.links('ppt/presentation.xml');
    final size = show.child('sldSz');
    final width = (_emu(size?.at('cx')) ?? 960).clamp(100.0, 4000.0);
    final height = (_emu(size?.at('cy')) ?? 540).clamp(100.0, 4000.0);
    final sheets = <List<Box>>[];
    for (final e
        in show.child('sldIdLst')?.childElements ?? const <XmlElement>[]) {
      // Both the number of the slide and its reference are called id.
      final id = e.attributes
          .where((a) => a.name.local == 'id' && a.name.prefix != null)
          .firstOrNull
          ?.value;
      final path = links[id];
      final slide = path == null ? null : _part(path);
      if (slide == null || slide.root.at('show') == '0') continue;
      if (sheets.length >= 2000) break;
      sheets.add(_slide(slide, width, height));
    }
    if (sheets.isEmpty) throw const ImportRefused('Die Präsentation ist leer.');
    return Pages(
      const [],
      width: width,
      height: height,
      sheets: sheets,
      missing: missing,
    );
  }

  double? _emu(String? value) => switch (double.tryParse(value ?? '')) {
    final value? => value / 12700,
    null => null,
  };

  _Part? _part(String path, [int deep = 0]) {
    if (_parts.containsKey(path)) return _parts[path];
    final root = zip.xml(path);
    if (root == null) return _parts[path] = null;
    final part = _Part(root, zip.links(path));
    _parts[path] = part;
    for (final to in part.links.values) {
      if (deep < 2 &&
          (path.startsWith('ppt/slides/') && to.contains('slideLayouts/') ||
              path.startsWith('ppt/slideLayouts/') &&
                  to.contains('slideMasters/'))) {
        part.above = _part(to, deep + 1);
      }
      if (path.contains('slideMasters/') &&
          to.contains('/theme/') &&
          _theme.isEmpty) {
        final colors = zip.xml(to)?.path(['themeElements', 'clrScheme']);
        for (final e in colors?.childElements ?? const <XmlElement>[]) {
          final value = e.childElements.firstOrNull;
          final color = hexColor(value?.at('lastClr') ?? value?.at('val'));
          if (color != null) _theme[e.tag] = color;
        }
      }
    }
    return part;
  }

  List<Box> _slide(_Part slide, double width, double height) {
    final boxes = <Box>[];
    final layout = slide.above, master = layout?.above;
    _texts = master?.root.child('txStyles');
    for (final part in [slide, layout, master].nonNulls) {
      final back = part.root.path(['cSld', 'bg']);
      if (back == null) continue;
      final own = back.child('bgPr');
      final picture = _picture(own?.child('blipFill'), part);
      final color = own == null ? _color(back.child('bgRef')) : _fill(own);
      if (picture != null || color != null) {
        boxes.add(Box(0, 0, width, height, fill: color, picture: picture));
        break;
      }
    }
    final parts = [
      if (slide.root.at('showMasterSp') != '0') ...[
        if (layout?.root.at('showMasterSp') != '0') master,
        layout,
      ],
      slide,
    ].nonNulls;
    for (final part in parts) {
      final tree = part.root.path(['cSld', 'spTree']);
      if (tree == null) continue;
      _shapes(tree, part, part == slide, _Map.none, boxes, 0);
    }
    return boxes;
  }

  void _shapes(
    XmlElement tree,
    _Part part,
    bool own,
    _Map map,
    List<Box> out,
    int deep,
  ) {
    if (deep > 12) return;
    for (final e in tree.childElements) {
      if (out.length > 4000) return;
      if (e.find('cNvPr')?.at('hidden') == '1') continue;
      final holder = _holder(e);
      // The empty places of the layout are only there to be filled.
      if (!own && holder != null) continue;
      switch (e.tag) {
        case 'sp' || 'cxnSp':
          _shape(e, part, map, out);
        case 'pic':
          final place = _place(e, part);
          final picture = _picture(e.child('blipFill'), part);
          if (place == null) continue;
          final at = map(place);
          if (picture == null) {
            missing.add('Videos und besondere Bilder');
            continue;
          }
          out.add(Box(at.x, at.y, at.w, at.h, picture: picture));
        case 'grpSp':
          final frame = e.path(['grpSpPr', 'xfrm']);
          final outside = _frame(frame);
          final inside = _frame(frame, 'chOff', 'chExt');
          var next = map;
          if (outside != null &&
              inside != null &&
              inside.w > 0 &&
              inside.h > 0) {
            final sx = outside.w / inside.w, sy = outside.h / inside.h;
            next = _Map(
              map.sx * sx,
              map.sy * sy,
              map.dx + map.sx * (outside.x - inside.x * sx),
              map.dy + map.sy * (outside.y - inside.y * sy),
            );
          }
          _shapes(e, part, own, next, out, deep + 1);
        case 'graphicFrame':
          final table = e.find('tbl');
          final place = _frame(e.child('xfrm')) ?? _place(e, part);
          if (table == null || place == null) {
            missing.add('Diagramme und SmartArt');
            continue;
          }
          final at = map(place);
          out.add(
            Box(at.x, at.y, at.w, at.h, blocks: [_table(table)], inset: 0),
          );
        case 'AlternateContent':
          final use = e.child('Fallback') ?? e.child('Choice');
          if (use != null) _shapes(use, part, own, map, out, deep + 1);
      }
    }
  }

  XmlElement? _holder(XmlElement e) {
    for (final child in e.childElements) {
      if (child.tag.startsWith('nv')) {
        return child.path(['nvPr', 'ph']);
      }
    }
    return null;
  }

  /// The same place in the layout and the master.
  Iterable<XmlElement> _above(XmlElement e, _Part part) sync* {
    final holder = _holder(e);
    if (holder == null) return;
    final type = holder.at('type') ?? 'body', index = holder.at('idx');
    for (var up = part.above; up != null; up = up.above) {
      final shapes = up.root.path(['cSld', 'spTree'])?.every('sp') ?? const [];
      XmlElement? best;
      for (final shape in shapes) {
        final other = _holder(shape);
        if (other == null) continue;
        final kind = other.at('type') ?? 'body';
        if (index != null && other.at('idx') == index) {
          best = shape;
          break;
        }
        if (_kind(kind) == _kind(type)) best ??= shape;
      }
      if (best != null) yield best;
    }
  }

  static String _kind(String type) => switch (type) {
    'ctrTitle' => 'title',
    'subTitle' || 'obj' || 'tbl' || 'chart' || 'pic' => 'body',
    _ => type,
  };

  _Place? _frame(XmlElement? e, [String off = 'off', String ext = 'ext']) {
    final at = e?.child(off), size = e?.child(ext);
    if (at == null || size == null) return null;
    return (
      x: _emu(at.at('x')) ?? 0,
      y: _emu(at.at('y')) ?? 0,
      w: max(0, _emu(size.at('cx')) ?? 0),
      h: max(0, _emu(size.at('cy')) ?? 0),
    );
  }

  _Place? _place(XmlElement e, _Part part) {
    for (final shape in [e, ..._above(e, part)]) {
      if (_frame(shape.path(['spPr', 'xfrm'])) case final place?) return place;
    }
    return null;
  }

  void _shape(XmlElement e, _Part part, _Map map, List<Box> out) {
    final place = _place(e, part);
    if (place == null) return;
    final at = map(place);
    final look = e.child('spPr'), style = e.child('style');
    final line = look?.child('ln');
    var fill = look == null ? null : _fill(look);
    if (fill == null && look?.child('noFill') == null) {
      final index = style?.child('fillRef')?.at('idx');
      if (index != null && index != '0') fill = _color(style!.child('fillRef'));
    }
    int? border;
    if (line?.child('noFill') == null) {
      border = line == null ? null : _fill(line);
      final index = style?.child('lnRef')?.at('idx');
      if (border == null && index != null && index != '0') {
        border = _color(style!.child('lnRef'));
      }
    }
    final shape = look?.child('prstGeom')?.at('prst');
    if (e.tag == 'cxnSp' || shape == 'line') {
      final frame = look?.child('xfrm');
      out.add(
        Box(
          at.x,
          at.y,
          at.w,
          at.h,
          border: border ?? 0x444444,
          line: (frame?.at('flipH') == '1') == (frame?.at('flipV') == '1')
              ? 1
              : 2,
        ),
      );
      return;
    }
    final picture = _picture(look?.child('blipFill'), part);
    final body = e.child('txBody');
    final above = _above(e, part).toList();
    final type = _holder(e)?.at('type') ?? (_holder(e) == null ? null : 'body');
    final base = style?.child('fontRef') == null
        ? const Look()
        : Look(color: _color(style!.child('fontRef')));
    final blocks = body == null
        ? const <Block>[]
        : _body(body, type, above, base);
    String? anchor;
    for (final shape in [e, ...above]) {
      anchor ??= shape.path(['txBody', 'bodyPr'])?.at('anchor');
    }
    if (shape != null &&
        !const {'rect', 'roundRect', 'ellipse', 'snip1Rect'}.contains(shape) &&
        (fill != null || border != null)) {
      missing.add('Besondere Formen (als Rechteck gezeigt)');
    }
    out.add(
      Box(
        at.x,
        at.y,
        at.w,
        at.h,
        blocks: blocks,
        fill: picture == null ? fill : null,
        border: border,
        picture: picture,
        round: shape == 'ellipse',
        anchor: switch (anchor) {
          'ctr' => 1,
          'b' => 2,
          _ => 0,
        },
      ),
    );
  }

  Look _look(XmlElement? e) {
    if (e == null) return const Look();
    final size = double.tryParse(e.at('sz') ?? '');
    final rise = double.tryParse(e.at('baseline') ?? '');
    bool? on(String name) => switch (e.at(name)) {
      null => null,
      '1' || 'true' => true,
      _ => false,
    };
    return Look(
      bold: on('b'),
      italic: on('i'),
      underline: e.at('u') == null ? null : e.at('u') != 'none',
      strike: e.at('strike') == null ? null : e.at('strike') != 'noStrike',
      size: size == null ? null : size / 100,
      color: _fill(e),
      mark: _color(e.child('highlight')),
      mono: e.child('latin') == null
          ? null
          : Look.isMono(e.child('latin')!.at('typeface')),
      shift: rise?.sign.toInt(),
    );
  }

  List<Block> _body(
    XmlElement body,
    String? type,
    List<XmlElement> above,
    Look base,
  ) {
    final texts = switch (type) {
      null => null,
      'title' || 'ctrTitle' => _texts?.child('titleStyle'),
      'body' || 'subTitle' || 'obj' => _texts?.child('bodyStyle'),
      _ => _texts?.child('otherStyle'),
    };
    final fit =
        (double.tryParse(
              body
                      .path(['bodyPr', 'normAutofit'])
                      ?.at('fontScale')
                      ?.replaceAll('%', '000') ??
                  '',
            ) ??
            100000) /
        100000;
    final counts = List.filled(10, 0);
    final result = <Block>[];
    for (final e in body.every('p')) {
      final own = e.child('pPr');
      final level = (int.tryParse(own?.at('lvl') ?? '') ?? 0).clamp(0, 8);
      final chain = [
        ?own,
        ?body.path(['lstStyle', 'lvl${level + 1}pPr']),
        for (final shape in above)
          ?shape.path(['txBody', 'lstStyle', 'lvl${level + 1}pPr']),
        ?texts?.child('lvl${level + 1}pPr'),
      ];
      String? first(String name) {
        for (final e in chain) {
          if (e.at(name) case final value?) return value;
        }
        return null;
      }

      XmlElement? firstChild(Set<String> tags) {
        for (final e in chain) {
          for (final child in e.childElements) {
            if (tags.contains(child.tag)) return child;
          }
        }
        return null;
      }

      var look = const Look();
      for (final e in chain) {
        look = look.over(_look(e.child('defRPr')));
      }
      look = look.over(base).over(const Look(size: 18));
      look = Look(size: (look.size ?? 18) * fit).over(look);
      final spans = <Span>[];
      for (final run in e.childElements) {
        final own = _look(run.child('rPr'));
        final scaled = Look(size: own.size == null ? null : own.size! * fit)
            .over(own);
        switch (run.tag) {
          case 'r' || 'fld':
            spans.add(scaled.over(look).span(run.child('t')?.innerText ?? ''));
          case 'br':
            spans.add(look.span('\n'));
          case 'm' || 'oMath' || 'AlternateContent':
            final math = run.tag == 'oMath' ? run : run.find('oMath');
            if (math != null) spans.addAll(readFormula(math, look));
        }
      }
      final sign = firstChild(const {'buNone', 'buChar', 'buAutoNum'});
      String? bullet;
      if (spans.any((e) => e.text.trim().isNotEmpty)) {
        if (sign?.tag == 'buChar') {
          final mark = sign!.at('char') ?? '•';
          bullet = const {'•', '–', '-', '›', '»', '→', '○'}.contains(mark)
              ? mark
              : '•';
        } else if (sign?.tag == 'buAutoNum') {
          final format = sign!.at('type') ?? 'arabicPeriod';
          final start = int.tryParse(sign.at('startAt') ?? '') ?? 1;
          final value = start + counts[level]++;
          bullet =
              listNumber(value, format) +
              (format.contains('Paren') ? ')' : '.');
        }
      }
      if (sign?.tag != 'buAutoNum') counts[level] = 0;
      counts.fillRange(level + 1, 10, 0);
      final size = spans.firstOrNull?.size ?? look.size ?? 18;
      double space(String name) {
        final e = firstChild({name});
        final percent = double.tryParse(
          e?.child('spcPct')?.at('val')?.replaceAll('%', '000') ?? '',
        );
        final points = double.tryParse(e?.child('spcPts')?.at('val') ?? '');
        return percent != null
            ? size * percent / 100000
            : (points ?? 0) / 100 * fit;
      }

      final line = double.tryParse(
        firstChild(const {'lnSpc'})
                ?.child('spcPct')
                ?.at('val')
                ?.replaceAll('%', '000') ??
            '',
      );
      final left = _emu(first('marL')) ?? 0,
          indent = _emu(first('indent')) ?? 0;
      result.add(
        Para(
          spans.isEmpty
              ? [_look(e.child('endParaRPr')).over(look).span('')]
              : spans,
          side: switch (first('algn')) {
            'ctr' => TextSide.center,
            'r' => TextSide.right,
            'just' => TextSide.justify,
            _ => TextSide.left,
          },
          left: bullet == null ? max(0, left + min(0, indent)) : max(14, left),
          first: bullet == null ? max(0, indent) : min(-12, indent),
          before: result.isEmpty ? 0 : space('spcBef'),
          after: space('spcAft'),
          line: ((line ?? 100000) / 100000).clamp(.6, 3),
          bullet: bullet,
        ),
      );
    }
    // An empty text only makes its shape higher.
    return result.every(
          (e) => e is Para && e.spans.every((s) => s.text.trim().isEmpty),
        )
        ? const []
        : result;
  }

  Grid _table(XmlElement e) {
    final columns = [
      for (final column
          in e.child('tblGrid')?.every('gridCol') ?? const <XmlElement>[])
        max(1.0, _emu(column.at('w')) ?? 60),
    ];
    final styled =
        e.path(['tblPr', 'tableStyleId']) != null &&
        e.child('tblPr')?.at('firstRow') == '1';
    final accent = _theme['accent1'] ?? 0x4472C4;
    return Grid(columns, [
      for (final (i, row) in e.every('tr').take(2000).indexed)
        [
          for (final cell in row.every('tc'))
            if (cell.at('hMerge') != '1')
              () {
                final own = cell.child('tcPr');
                final fill = own == null ? null : _fill(own);
                final head = styled && i == 0;
                final body = cell.child('txBody');
                return Cell(
                  body == null
                      ? const []
                      : _body(
                          body,
                          null,
                          const [],
                          Look(
                            color: head && fill == null ? 0xFFFFFF : null,
                            bold: head ? true : null,
                          ),
                        ),
                  span: (int.tryParse(cell.at('gridSpan') ?? '') ?? 1).clamp(
                    1,
                    100,
                  ),
                  fill: fill ?? (head ? accent : null),
                  merged: cell.at('vMerge') == '1',
                );
              }(),
        ],
    ], padding: 5);
  }

  int? _fill(XmlElement e) {
    if (e.child('solidFill') case final fill?) return _color(fill);
    if (e.child('gradFill') case final fill?) {
      final stops = fill.child('gsLst')?.every('gs').toList() ?? const [];
      if (stops.isNotEmpty) return _color(stops[stops.length ~/ 2]);
    }
    return null;
  }

  int? _color(XmlElement? parent) {
    final e = parent?.childElements.firstOrNull;
    if (e == null) return null;
    var color = switch (e.tag) {
      'srgbClr' => hexColor(e.at('val')),
      'sysClr' => hexColor(e.at('lastClr')),
      'prstClr' => const {
        'black': 0, 'white': 0xFFFFFF, 'red': 0xFF0000, 'blue': 0x0000FF, //
        'green': 0x008000, 'yellow': 0xFFFF00, 'gray': 0x808080,
        'orange': 0xFFA500,
      }[e.at('val')],
      'schemeClr' =>
        _theme[const {
              'tx1': 'dk1', 'tx2': 'dk2', 'bg1': 'lt1', 'bg2': 'lt2', //
            }[e.at('val')] ??
            e.at('val')],
      _ => null,
    };
    if (color == null) return null;
    // Nearly invisible shapes would cover what is below them.
    final alpha = double.tryParse(e.child('alpha')?.at('val') ?? '');
    if (alpha != null && alpha < 100000) {
      color = _mix(0xFFFFFF, color, alpha / 100000);
    }
    double? value(String name) {
      final value = double.tryParse(e.child(name)?.at('val') ?? '');
      return value == null ? null : value / 100000;
    }

    if (value('lumMod') case final mod?) {
      final off = value('lumOff') ?? 0;
      color = off > 0
          ? _mix(0xFFFFFF, color, mod.clamp(0, 1))
          : _mix(0, color, mod.clamp(0, 1));
    }
    if (value('tint') case final tint?) color = _mix(0xFFFFFF, color, tint);
    if (value('shade') case final shade?) color = _mix(0, color, shade);
    return color;
  }

  static int _mix(int from, int to, double part) {
    var result = 0;
    for (final shift in [16, 8, 0]) {
      final a = (from >> shift) & 255, b = (to >> shift) & 255;
      result |= (a + (b - a) * part).round().clamp(0, 255) << shift;
    }
    return result;
  }

  Picture? _picture(XmlElement? fill, _Part part) {
    final id = fill?.child('blip')?.at('embed');
    final path = part.links[id];
    if (path == null) return null;
    if (RegExp(r'\.(emf|wmf)$', caseSensitive: false).hasMatch(path)) {
      missing.add('Zeichnungen im Windows-Format (EMF, WMF)');
    }
    return _pictures.putIfAbsent(path, () {
      final bytes = zip.read(path);
      return bytes == null ? null : Picture(bytes);
    });
  }
}

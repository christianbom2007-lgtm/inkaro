import 'dart:math';
import 'dart:ui';

import 'package:butterfly/cubits/transform.dart';
import 'package:butterfly/models/ai_answer.dart';
import 'package:butterfly/models/defaults.dart';
import 'package:butterfly/renderers/renderer.dart';
import 'package:butterfly/services/asset.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:pdfrx/pdfrx.dart';

/// A quote that was found, with one box for each of its lines.
class FoundMark {
  /// The id of the page and its number, counted from 1.
  final String page;
  final int number;
  final List<Rect> lines;
  const FoundMark(this.page, this.number, this.lines);
}

/// The letters and digits of a text and where each of them stood. Blanks,
/// hyphens, quotation marks and ligatures differ too often between a PDF and
/// what an AI makes of it.
class _Letters {
  final String text;
  final List<int> places;
  const _Letters(this.text, this.places);

  static final _letter = RegExp(r'[\p{L}\p{N}]', unicode: true);
  static const _same = {
    'ä': 'a', 'ö': 'o', 'ü': 'u', 'ß': 'ss', 'é': 'e', 'è': 'e', 'ê': 'e', //
    'à': 'a', 'á': 'a', 'â': 'a', 'ç': 'c', 'ñ': 'n', 'ô': 'o', 'ó': 'o',
    'ﬁ': 'fi', 'ﬂ': 'fl', 'ﬀ': 'ff', 'ﬃ': 'ffi', 'ﬄ': 'ffl', 'ſ': 's',
    '²': '2', '³': '3', '¹': '1',
  };

  factory _Letters.of(String source) {
    final text = StringBuffer(), places = <int>[];
    for (var i = 0; i < source.length; i++) {
      final unit = source.codeUnitAt(i);
      if (unit < 0x80) {
        final lower = unit >= 0x41 && unit <= 0x5a ? unit + 32 : unit;
        if (lower >= 0x61 && lower <= 0x7a || lower >= 0x30 && lower <= 0x39) {
          text.writeCharCode(lower);
          places.add(i);
        }
        continue;
      }
      final sign = source[i].toLowerCase();
      final plain = _same[sign] ?? (_letter.hasMatch(sign) ? sign : '');
      for (var j = 0; j < plain.length; j++) {
        text.write(plain[j]);
        places.add(i);
      }
    }
    return _Letters('$text', places);
  }

  /// From the first to behind the last sign of [wanted] in the source.
  (int, int)? find(String wanted, String source) {
    bool letterAt(int i) =>
        i >= 0 && i < source.length && _letter.hasMatch(source[i]);
    for (
      var at = text.indexOf(wanted);
      at >= 0;
      at = text.indexOf(wanted, at + 1)
    ) {
      final start = places[at], end = places[at + wanted.length - 1] + 1;
      // Not in the middle of another word.
      if (!letterAt(start - 1) && !letterAt(end)) return (start, end);
    }
    return null;
  }
}

/// Something on a page that can be read, and where its signs stand.
class _Readable {
  final String text;
  final List<Rect> Function(int start, int end) boxes;
  late final letters = _Letters.of(text);
  _Readable(this.text, this.boxes);
}

/// Finds quotes in the imported PDFs and the typed text of a notebook.
class MarkFinder {
  final NoteData note;
  final AssetService assets;
  late final List<String> _pages = [
    for (final (_, id) in note.getPagesWithNames()) id,
  ];
  final _read = <int, Future<List<_Readable>>>{};
  final _transform = TransformCubit(1);

  /// Closes [assets] with [dispose].
  MarkFinder(this.note, [AssetService? assets])
    : assets = assets ?? AssetService();

  Future<void> dispose() async {
    await _transform.close();
    await assets.dispose();
  }

  Future<FoundMark?> find(AiMark mark) async {
    // Some shorten a quote although they were asked not to.
    final parts = [
      for (final part in mark.quote.split(RegExp(r'\[?(?:…|\.{3,})\]?')))
        if (_Letters.of(part).text case final letters when letters.length >= 3)
          letters,
    ];
    if (parts.isEmpty) return null;
    final named = switch (mark.page) {
      final page? when page >= 1 && page <= _pages.length => page - 1,
      _ => null,
    };
    // A short quote is found on many pages, then only the named one counts.
    final short = parts.first.length < 10;
    if (named == null && short) return null;
    final order = [
      ?named,
      if (!short)
        // The number is often off by a few pages.
        ...([
          for (var i = 0; i < _pages.length; i++)
            if (i != named) i,
        ]..sort((a, b) {
          final near = named ?? 0;
          return (a - near).abs().compareTo((b - near).abs());
        })),
    ];
    for (final index in order) {
      for (final readable in await (_read[index] ??= _readPage(index))) {
        final lines = <Rect>[];
        for (final part in parts) {
          final place = readable.letters.find(part, readable.text);
          if (place == null) {
            // All of it, or none.
            lines.clear();
            break;
          }
          lines.addAll(joinLines(readable.boxes(place.$1, place.$2)));
        }
        if (lines.isNotEmpty) {
          return FoundMark(_pages[index], index + 1, lines);
        }
      }
    }
    return null;
  }

  Future<List<_Readable>> _readPage(int index) async {
    final page = note.getPage(_pages[index]);
    final result = <_Readable>[];
    if (page == null) return result;
    for (final element in page.content) {
      // Strokes are straight, turned text would need turned ones.
      if (element.rotation != 0) continue;
      try {
        if (element is PdfElement) {
          final document = await assets.getPdfDocument(element.source, note);
          final sheet = document?.pages.elementAtOrNull(element.page);
          final text = await sheet?.loadText();
          final place = PdfRenderer(element).rect;
          if (sheet == null || text == null) continue;
          result.add(
            _Readable(
              text.fullText,
              (start, end) => [
                for (var i = start; i < end && i < text.charRects.length; i++)
                  if (text.fullText[i].trim().isNotEmpty)
                    _onPage(
                      text.charRects[i].toRect(page: sheet),
                      sheet,
                      place,
                    ),
              ],
            ),
          );
        } else if (element is TextElement || element is MarkdownElement) {
          final renderer = Renderer<PadElement>.fromInstance(element);
          await renderer.setup(_transform, note, assets, page);
          if (renderer is! GenericTextRenderer) continue;
          final typed = renderer as GenericTextRenderer;
          result.add(_Readable(typed.laidOutText, typed.boxesOf));
        }
      } catch (error, stackTrace) {
        // The other pages can still be marked.
        talker.warning('KI-Hilfe, Seite ${index + 1}', error, stackTrace);
      }
    }
    return result;
  }

  static Rect _onPage(Rect rect, PdfPage page, Rect place) => Rect.fromLTRB(
    place.left + rect.left / page.width * place.width,
    place.top + rect.top / page.height * place.height,
    place.left + rect.right / page.width * place.width,
    place.top + rect.bottom / page.height * place.height,
  );
}

/// One box for each line instead of one for each letter.
List<Rect> joinLines(Iterable<Rect> boxes) {
  final lines = <Rect>[];
  for (final box in boxes) {
    if (box.isEmpty) continue;
    final last = lines.lastOrNull;
    if (last != null) {
      final shared = min(last.bottom, box.bottom) - max(last.top, box.top);
      final lower = min(last.height, box.height);
      // Another column begins far away on the same height.
      final near = box.left - last.right < 4 * max(last.height, box.height);
      if (shared > lower * .4 && box.right > last.left && near) {
        lines.last = last.expandToInclude(box);
        continue;
      }
    }
    lines.add(box);
  }
  return lines;
}

bool _marks(PenTool tool) =>
    PenRenderer(PenElement(property: tool.property)).isHighlighter;

/// Strokes with the marker of the notebook, one on each line.
List<PadElement> markerStrokes(FoundMark mark, Iterable<Tool> tools) {
  final marker =
      tools.whereType<PenTool>().where(_marks).firstOrNull ??
      DocumentDefaults.highlighter;
  return [
    for (final line in mark.lines)
      PadElement.pen(
        id: createUniqueId(),
        property: PenProperty(
          strokeWidth: line.height * 1.15,
          thinning: 0,
          // It would let the end lag behind.
          streamline: 0,
          paint: marker.property.paint,
        ),
        points: [
          // The outline reaches further than the first point, but only up to
          // the last one.
          for (final x
              in line.width > line.height
                  ? [line.left + line.height * .35, line.right]
                  : [line.center.dx - .5, line.center.dx + .5])
            PathPoint(x, line.center.dy),
        ],
      ),
  ];
}

import 'dart:math';
import 'dart:ui';

import 'package:butterfly/cubits/transform.dart';
import 'package:butterfly/helpers/brightness.dart';
import 'package:butterfly/models/ai_answer.dart';
import 'package:butterfly/models/flashcards.dart';
import 'package:butterfly/models/paper.dart';
import 'package:butterfly/models/writing_lines.dart';
import 'package:butterfly/renderers/renderer.dart';
import 'package:butterfly/services/asset.dart';
import 'package:butterfly/services/day_page.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:butterfly_api/butterfly_text.dart' as text;
import 'package:dart_leap/dart_leap.dart';

/// The paper of [page], if text can be set on it, or the usual one in the same
/// tone.
Paper paperLike(DocumentPage page) {
  final source = page.backgrounds.whereType<SvgBackground>().firstOrNull;
  for (final paper in source == null ? const <Paper>[] : Paper.all) {
    final fits = switch (paper.ruling) {
      PaperRuling.squared ||
      PaperRuling.lined ||
      PaperRuling.dotted ||
      PaperRuling.millimetre ||
      PaperRuling.blank => true,
      _ => false,
    };
    if (fits &&
        (paper.toBackground() as SvgBackground).source == source!.source) {
      return paper;
    }
  }
  return isDarkGround(page.backgrounds) ? Paper.standardDark : Paper.standard;
}

/// Sets text on as many sheets as it needs, each line on a line of the paper.
class _Setter {
  final Paper paper;
  final String name;
  final NoteData _note;
  final AssetService _assets;
  final TransformCubit _transform;

  late final _lines =
      WritingLines.ofPaper(paper) ??
      WritingLines(start: 0, spacing: 5 * unitsPerMm, end: _height);
  late final _height = paper.heightMm * unitsPerMm;
  late final double size = _lines.fontSize;
  double get spacing => _lines.spacing;

  /// Text never touches the edge or a margin line.
  late final double left = ((paper.marginLeft ?? 10) + 2) * unitsPerMm;
  late final double right =
      (paper.widthMm - (paper.marginRight ?? 10) - 2) * unitsPerMm;

  /// The first and the last line to write on.
  late final int first = max(
    1,
    ((12 * unitsPerMm - _lines.start) / spacing).ceil(),
  );
  late final int last =
      ((min(_lines.end, _height - 8 * unitsPerMm) - _lines.start) / spacing +
              1e-6)
          .floor();

  late int row = first;
  final sheets = <List<PadElement>>[[]];

  _Setter(this.paper, this.name, this._note, this._assets, this._transform);

  bool get isAtTop => row == first;
  int get room => last - row + 1;

  void newSheet() {
    sheets.add([]);
    row = first;
  }

  void skip(int rows) {
    if (!isAtTop) row += rows;
  }

  /// [spans] at the left edge [x], and how many lines they take.
  Future<({TextElement element, double baseline, int rows, Size size})> set(
    List<AiSpan> spans, {
    required double x,
    required double width,
    required SRGBColor color,
    double scale = 1,
  }) async {
    final element = PadElement.text(
      id: createUniqueId(),
      position: Point(x, 0),
      constraint: ElementConstraint(size: width),
      foreground: color,
      extra: {kLineSpacingKey: spacing},
      area: text.TextArea(
        paragraph: text.TextParagraph(
          textSpans: [
            for (final span in spans)
              text.InlineSpan.text(
                text: span.text,
                property: text.SpanProperty.defined(
                  size: size * scale,
                  color: color,
                  fontWeight: span.bold ? text.kFontWeightBold : null,
                  italic: span.italic ? true : null,
                ),
              ),
          ],
        ),
      ),
    ) as TextElement;
    final renderer = TextRenderer(element);
    try {
      await renderer.setup(_transform, _note, _assets, const DocumentPage());
      return (
        element: element,
        baseline: renderer.firstBaseline,
        rows: max(1, (renderer.rect.height / spacing).round()),
        size: renderer.rect.size,
      );
    } finally {
      renderer.dispose();
    }
  }

  /// Puts something set before onto the sheet, its first line on [row].
  TextElement place(TextElement element, double baseline, int row) {
    final placed = element.copyWith(
      position: Point(
        element.position.x,
        _lines.start + row * spacing - WritingLines.gap - baseline,
      ),
    );
    sheets.last.add(placed);
    return placed;
  }

  List<DocumentPage> finish() => [
    for (final content in sheets)
      if (content.isNotEmpty)
        DocumentPage(
          backgrounds: [paper.toBackground()],
          areas: [paper.toArea(name)],
          layers: [DocumentLayer(id: createUniqueId(), content: content)],
        ),
  ];
}

Future<T> _setting<T>(
  Paper paper,
  String name,
  NoteData note,
  Future<T> Function(_Setter setter) build,
) async {
  final assets = AssetService(), transform = TransformCubit(1);
  try {
    return await build(_Setter(paper, name, note, assets, transform));
  } finally {
    await transform.close();
    await assets.dispose();
  }
}

/// Cuts [spans] about in the middle, between two words.
(List<AiSpan>, List<AiSpan>)? _halves(List<AiSpan> spans) {
  final whole = spans.map((e) => e.text).join();
  final cut = whole.lastIndexOf(' ', whole.length ~/ 2);
  if (cut <= 0) return null;
  final head = <AiSpan>[], tail = <AiSpan>[];
  var at = 0;
  for (final span in spans) {
    final here = (cut - at).clamp(0, span.text.length);
    AiSpan part(String text) =>
        AiSpan(text, bold: span.bold, italic: span.italic);
    if (here > 0) head.add(part(span.text.substring(0, here)));
    if (here < span.text.length) {
      final rest = span.text.substring(here);
      tail.add(part(tail.isEmpty ? rest.trimLeft() : rest));
    }
    at += span.text.length;
  }
  return (head, tail);
}

/// A study sheet on [paper]. Beside the text there is room for own notes if
/// the paper is wide enough.
Future<List<DocumentPage>> buildStudySheet(
  List<AiBlock> blocks,
  Paper paper, {
  required NoteData note,
  String name = 'Lernzettel',
}) => _setting(paper, name, note, (setter) async {
  final (:ink, soft: _, :accent) = inksFor(paper);
  // Longer lines are hard to read.
  final width = min(setter.right - setter.left, setter.size * 46);

  Future<void> write(AiBlock block) async {
    final indent = block.depth == null
        ? 0.0
        : (block.depth! * 1.4 + 1.4) * setter.size;
    final x = setter.left + indent;
    final scale = switch (block.heading) {
      1 => 1.55,
      2 => 1.25,
      _ => 1.0,
    };
    final set = await setter.set(
      block.spans,
      x: x,
      width: width - indent,
      color: block.heading > 0 ? accent : ink,
      scale: scale,
    );
    // A heading does not stay alone at the end of a sheet.
    final needed = set.rows + (block.heading > 0 ? 3 : 0);
    if (needed > setter.room) {
      final whole = setter.last - setter.first + 1;
      if (set.rows > whole) {
        if (_halves(block.spans) case (final head, final tail)?) {
          await write(AiBlock(head, depth: block.depth, bullet: block.bullet));
          await write(AiBlock(tail, depth: block.depth));
          return;
        }
      }
      if (!setter.isAtTop) setter.newSheet();
    }
    // Large letters fill the line above as well.
    final row = setter.row + (scale > 1.3 ? 1 : 0);
    if (block.bullet.isNotEmpty) {
      final sign = await setter.set(
        [AiSpan(block.bullet)],
        x: x - setter.size * (block.bullet.length > 2 ? 1.75 : 1.2),
        width: setter.size * 3,
        color: accent,
      );
      setter.place(sign.element, sign.baseline, row);
    }
    setter
      ..place(set.element, set.baseline, row)
      ..row = row + set.rows;
  }

  for (final (index, block) in blocks.indexed) {
    final before = index == 0 ? null : blocks[index - 1];
    if (before != null && before.heading == 0) {
      if (block.heading > 0 || block.depth == null || before.depth == null) {
        setter.skip(1);
      }
    }
    await write(block);
  }
  return setter.finish();
});

typedef CardPages = ({
  List<DocumentPage> pages,

  /// What the notebook has to remember, by the id of the card. See [newCard].
  Map<String, Map<String, dynamic>> cards,
});

/// Questions on the left and answers on the right. The answers are parts of
/// the page like those of every other card, so correcting them there corrects
/// the card.
Future<CardPages> buildCardPages(
  List<AiCard> cards,
  Paper paper, {
  required NoteData note,
  required int today,
  String name = 'Karteikarten',
}) => _setting(paper, name, note, (setter) async {
  final (:ink, :soft, :accent) = inksFor(paper);
  final known = <String, Map<String, dynamic>>{};
  final width = min(setter.right - setter.left, setter.size * 62);
  // The picture of an answer shows a little of what is around it, which must
  // not be the question or the next answer.
  const around = 32.0;
  final asked = (width - around) * .4, x = setter.left + asked + around;
  final gap = (around / setter.spacing).ceil();

  final title = await setter.set(
    const [AiSpan('Karteikarten', bold: true)],
    x: setter.left,
    width: width,
    color: accent,
    scale: 1.55,
  );
  setter
    ..place(title.element, title.baseline, setter.row + 1)
    ..row += title.rows + 1 + gap;

  for (final card in cards) {
    final question = await setter.set(
      [AiSpan(card.question)],
      x: setter.left,
      width: asked,
      color: soft,
    );
    final answer = await setter.set(
      [
        for (final (index, block) in AiAnswer.blocksOf(
          card.answer,
        ).indexed) ...[
          if (index > 0) const AiSpan('\n'),
          if (block.bullet.isNotEmpty) AiSpan('${block.bullet} '),
          ...block.spans,
        ],
      ],
      x: x,
      width: width - asked - around,
      color: ink,
    );
    final rows = max(question.rows, answer.rows);
    if (rows > setter.room && !setter.isAtTop) setter.newSheet();
    setter.place(question.element, question.baseline, setter.row);
    final placed = setter.place(answer.element, answer.baseline, setter.row);
    known[createUniqueId()] = newCard(
      page: name,
      elements: [placed],
      rect: (Offset(placed.position.x, placed.position.y) & answer.size)
          .inflate(6),
      question: card.question.length <= 300
          ? card.question
          : '${card.question.substring(0, 299)}…',
      today: today,
    );
    setter.row += rows + gap;
  }
  return (pages: setter.finish(), cards: known);
});

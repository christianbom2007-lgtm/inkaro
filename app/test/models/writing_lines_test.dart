import 'package:butterfly/models/defaults.dart';
import 'package:butterfly/models/label.dart';
import 'package:butterfly/models/paper.dart';
import 'package:butterfly/models/writing_lines.dart';
import 'package:butterfly/renderers/renderer.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:butterfly_api/butterfly_text.dart' as txt;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  DocumentPage page(Paper paper) =>
      DocumentPage(backgrounds: [paper.toBackground()]);

  double row(double value, WritingLines lines) =>
      (value + WritingLines.gap - lines.start) / lines.spacing;

  test('trifft die Linien, die auf dem Papier gezeichnet sind', () {
    final yOfLine = RegExp(r'M([\d.]+) ([\d.]+)L([\d.]+) ([\d.]+)');
    for (final paper in Paper.all) {
      final lines = WritingLines.of(page(paper));
      if (paper.ruling == PaperRuling.blank ||
          paper.ruling == PaperRuling.month ||
          paper.ruling == PaperRuling.music) {
        expect(lines, isNull);
        continue;
      }
      expect(lines, isNotNull, reason: paper.name);
      if (paper.ruling == PaperRuling.dotted) continue;
      final drawn = {
        for (final m in yOfLine.allMatches(paper.toSvg()))
          if (m[2] == m[4]) double.parse(m[2]!),
      };
      for (var y = lines!.start + 1; y < lines.end; y += 37) {
        final line = (lines.baselineAt(y) + WritingLines.gap) / unitsPerMm;
        expect(
          drawn.any((e) => (e - line).abs() < .01),
          isTrue,
          reason: '${paper.name}: $line of ${drawn.length} $drawn',
        );
      }
    }
  });

  test('jede Zeile steht auf einer Linie, auch bei anderer Größe', () {
    final document = DocumentDefaults.createDocument();
    for (final paper in [
      Paper.standardDark,
      Paper.all.firstWhere((e) => e.ruling == PaperRuling.lined),
      const Paper(ruling: PaperRuling.dotted),
    ]) {
      final sheet = page(paper);
      final lines = WritingLines.of(sheet)!;
      for (final (scale, wide) in [(1.0, 1), (.6, 1), (2.0, 2)]) {
        final painter = TextPainter();
        addTearDown(painter.dispose);
        final element = TextElement(
          scale: lines.fontSize / 12 * scale,
          extra: {kLineSpacingKey: lines.spacing},
          constraint: const ElementConstraint(size: 500),
          area: txt.TextArea(
            paragraph: txt.TextParagraph(
              textSpans: [
                txt.InlineSpan.text(text: 'Ein längerer Text ' * 12),
                const txt.InlineSpan.text(
                  text: '\n\nGroß\n',
                  property: txt.SpanProperty.defined(size: 30),
                ),
                const txt.InlineSpan.text(text: 'und weiter 😀 im Text'),
              ],
            ),
          ),
        );
        final label = LabelContext.text(
          tool: LabelTool(),
          textPainter: painter,
          element: element,
        );
        TextRenderer(
          element,
          null,
          label as TextContext,
        ).layoutForEditing(document, sheet);
        final metrics = painter.computeLineMetrics();
        expect(metrics.length, greaterThan(4));
        final first = metrics.first.baseline;
        for (final line in metrics) {
          final rows =
              (line.baseline - first) * painter.stretch / lines.spacing;
          expect(rows, closeTo(rows.round(), .01), reason: paper.name);
        }
        final step =
            (metrics[1].baseline - metrics[0].baseline) *
            painter.stretch /
            lines.spacing;
        expect(
          step,
          closeTo(
            paper.ruling == PaperRuling.lined && scale == 2 ? 2 : wide,
            .01,
          ),
        );
      }
    }
  });

  test('Blätter aus älteren Notizbüchern werden auch erkannt', () {
    for (final paper in [Paper.standard, Paper.standardDark]) {
      final now = paper.toBackground() as SvgBackground;
      final old = now.copyWith(extra: {'papier': 'hell'});
      expect(
        WritingLines.of(DocumentPage(backgrounds: [old]))!.toList(),
        WritingLines.of(page(paper))!.toList(),
      );
    }
  });

  test('Tippen wählt die Zeile unter dem Finger und den Rand', () {
    final lines = WritingLines.of(page(Paper.standard))!;
    final y = lines.start + 10 * lines.spacing;
    expect(row(lines.baselineAt(y - 1), lines), closeTo(10, 1e-6));
    expect(row(lines.baselineAt(y + 1), lines), closeTo(11, 1e-6));
    expect(lines.baselineAt(-500), closeTo(lines.start - .5, 1e-6));
    expect(lines.baselineAt(1e6), lessThan(lines.end));
    final x = lines.startAt(lines.left! + 5);
    expect(x, closeTo(lines.left! + 2 * unitsPerMm, 1e-6));
    expect(x + lines.widthFrom(x)!, lessThan(lines.right!));
    expect(lines.startAt(lines.left! - 40), lines.left! - 40);
  });

  test('gilt auch für karierte Whiteboards', () {
    final lines = WritingLines.of(
      DocumentPage(
        backgrounds: [
          Background.texture(texture: PatternTemplate.quad.create()),
        ],
      ),
    )!;
    expect(lines.baselineAt(-70), closeTo(-40.5, 1e-6));
    expect(lines.baselineAt(1001), closeTo(1040 - .5, 1e-6));
  });
}

import 'package:butterfly/models/notes_column.dart';
import 'package:butterfly/models/paper.dart';
import 'package:material_ui/material_ui.dart';

/// Chooses how much room for notes there is beside a PDF page.
class NotesColumnPicker extends StatelessWidget {
  final NotesColumn value;
  final bool dark;
  final ValueChanged<NotesColumn> onChanged;

  const NotesColumnPicker({
    super.key,
    required this.value,
    required this.onChanged,
    this.dark = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context), text = TextTheme.of(context);
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        Text('Notizspalte rechts', style: text.titleSmall),
        const SizedBox(height: 8),
        Row(
          spacing: 8,
          children: [
            for (final width in ColumnWidth.values)
              Expanded(
                child: Semantics(
                  button: true,
                  selected: width == value.width,
                  child: Material(
                    color: width == value.width
                        ? colors.primaryContainer
                        : colors.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(12),
                    clipBehavior: .antiAlias,
                    child: InkWell(
                      onTap: () => onChanged(value.copyWith(width: width)),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(6, 10, 6, 8),
                        child: Column(
                          children: [
                            SizedBox(
                              height: 34,
                              width: 50,
                              child: CustomPaint(
                                painter: _SheetPainter(
                                  value.copyWith(width: width),
                                  dark,
                                  colors.outline,
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            FittedBox(
                              fit: .scaleDown,
                              child: Text(
                                width.label,
                                style: text.labelMedium?.copyWith(
                                  color: width == value.width
                                      ? colors.onPrimaryContainer
                                      : colors.onSurface,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        if (value.width != ColumnWidth.none) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final ruling in NotesColumn.rulings)
                ChoiceChip(
                  label: Text(ruling.label),
                  showCheckmark: false,
                  selected: ruling == value.ruling,
                  onSelected: (_) => onChanged(value.copyWith(ruling: ruling)),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _SheetPainter(final NotesColumn column, final bool dark, final Color edge)
    extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    const page = Size(24, 34);
    final extra = page.width * column.width.part;
    final left = (size.width - page.width - extra) / 2;
    final sheet = Rect.fromLTWH(left, 0, page.width + extra, page.height);
    final paper = Paint()
      ..color = dark ? const Color(0xFF1F2126) : const Color(0xFFFFFFFF);
    final line = Paint()
      ..color = dark ? const Color(0xFF7A818E) : const Color(0xFFA9B0BD)
      ..strokeWidth = .7;
    canvas.drawRect(sheet, paper);
    // The page that was printed.
    for (var i = 0; i < 6; i++) {
      final y = 5.0 + i * 4.5;
      canvas.drawLine(
        Offset(left + 4, y),
        Offset(left + (i % 3 == 2 ? 14 : 20), y),
        line..strokeWidth = 1.4,
      );
    }
    line.strokeWidth = .7;
    final from = left + page.width;
    if (extra > 0) {
      for (var y = 4.25; y < page.height; y += 4.25) {
        switch (column.ruling) {
          case PaperRuling.dotted:
            for (var x = from + 4; x < sheet.right - 1; x += 4) {
              canvas.drawCircle(Offset(x, y), .6, line);
            }
          case PaperRuling.blank:
            break;
          default:
            canvas.drawLine(Offset(from, y), Offset(sheet.right, y), line);
        }
      }
      if (column.ruling == PaperRuling.squared) {
        for (var x = from + 4; x < sheet.right - 1; x += 4) {
          canvas.drawLine(Offset(x, 0), Offset(x, page.height), line);
        }
      }
      canvas.drawLine(
        Offset(from, 0),
        Offset(from, page.height),
        Paint()
          ..color = const Color(0xFFD97373)
          ..strokeWidth = 1,
      );
    }
    canvas.drawRect(
      sheet,
      Paint()
        ..color = edge
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(_SheetPainter old) =>
      old.column.width != column.width ||
      old.column.ruling != column.ruling ||
      old.dark != dark ||
      old.edge != edge;
}

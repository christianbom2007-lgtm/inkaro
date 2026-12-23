import 'dart:typed_data';

/// What the readers of the different formats have in common. All sizes are in
/// points. There is nothing of Flutter in here, so that files can be read
/// beside the interface.
enum TextSide { left, center, right, justify }

class Span {
  final String text;
  final bool bold, italic, underline, strike, mono;
  final double size;
  final int? color, mark;

  /// 1 above and -1 below the line.
  final int shift;
  final Picture? picture;

  const Span(
    this.text, {
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.strike = false,
    this.mono = false,
    this.size = 11,
    this.color,
    this.mark,
    this.shift = 0,
  }) : picture = null;

  const Span.picture(Picture this.picture)
    : text = '\uFFFC',
      bold = false,
      italic = false,
      underline = false,
      strike = false,
      mono = false,
      size = 11,
      color = null,
      mark = null,
      shift = 0;
}

class Picture {
  final Uint8List bytes;

  /// Zero if the picture has to be measured first.
  final double width, height;
  const Picture(this.bytes, {this.width = 0, this.height = 0});
}

sealed class Block {
  const Block();
}

class Para extends Block {
  final List<Span> spans;
  final TextSide side;
  final double before, after, left, right;

  /// Where the first line begins, counted from [left].
  final double first;

  /// Multiple of the usual distance of lines.
  final double line;

  /// Number or point in front of the first line.
  final String? bullet;
  final int? fill;

  /// Stays with the block below it.
  final bool keep;

  const Para(
    this.spans, {
    this.side = TextSide.left,
    this.before = 0,
    this.after = 0,
    this.left = 0,
    this.right = 0,
    this.first = 0,
    this.line = 1,
    this.bullet,
    this.fill,
    this.keep = false,
  });
}

class Cell {
  final List<Block> blocks;
  final int span;
  final int? fill;

  /// Continues the cell above.
  final bool merged;
  const Cell(this.blocks, {this.span = 1, this.fill, this.merged = false});
}

class Grid extends Block {
  /// Widths in points, or only their ratio.
  final List<double> columns;
  final List<List<Cell>> rows;
  final bool lines;
  final double padding;

  /// Rows repeated on every page.
  final int head;
  const Grid(
    this.columns,
    this.rows, {
    this.lines = true,
    this.padding = 4,
    this.head = 0,
  });
}

class PageBreak extends Block {
  const PageBreak();
}

/// A box with a fixed place, as on slides.
class Box {
  final double x, y, width, height;
  final List<Block> blocks;
  final int? fill, border;
  final Picture? picture;
  final bool round;

  /// A line through the box: 1 falling, 2 rising.
  final int line;

  /// 0 at the top, 1 in the middle, 2 at the bottom.
  final int anchor;
  final double inset;
  const Box(
    this.x,
    this.y,
    this.width,
    this.height, {
    this.blocks = const [],
    this.fill,
    this.border,
    this.picture,
    this.round = false,
    this.line = 0,
    this.anchor = 0,
    this.inset = 6,
  });
}

/// A document that flows over its pages, or one with fixed [sheets].
class Pages {
  final double width, height;
  final double left, top, right, bottom;
  final List<Block> blocks;
  final List<List<Box>>? sheets;

  /// What could not be taken over, for a hint after the import.
  final Set<String> missing;

  const Pages(
    this.blocks, {
    this.width = 595.3,
    this.height = 841.9,
    this.left = 56,
    this.top = 56,
    this.right = 56,
    this.bottom = 56,
    this.sheets,
    this.missing = const {},
  });
}

import 'dart:math';

import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter/painting.dart';
import 'package:material_leap/material_leap.dart';

/// Colors of the main branches. They work on white and on dark paper.
const mindmapColors = [
  SRGBColor(0xFF3B82F6),
  SRGBColor(0xFFEF4444),
  SRGBColor(0xFF22A861),
  SRGBColor(0xFFF59E0B),
  SRGBColor(0xFF8B5CF6),
  SRGBColor(0xFF06A6B8),
  SRGBColor(0xFFEC4899),
  SRGBColor(0xFF84A817),
];

const _maxTextWidth = 260.0;
const _siblingGap = 16.0;
const _levelGap = 64.0;

/// A thought with its place, relative to the center of the first one.
class MindmapBox {
  final MindmapNode node;
  final MindmapBox? parent;
  final int depth;
  final Color color;
  final TextPainter text;
  final Size size;
  Offset center = Offset.zero;

  /// 1 to the right, -1 to the left. Always 1 if the map grows downwards.
  final int side;

  MindmapBox._(
    this.node,
    this.parent,
    this.depth,
    this.color,
    this.text,
    this.size,
    this.side,
  );

  Rect get rect =>
      Rect.fromCenter(center: center, width: size.width, height: size.height);

  int get hidden => node.collapsed ? node.all.length - 1 : 0;
}

double mindmapFontSize(int depth) => switch (depth) {
  0 => 26,
  1 => 20,
  _ => 17,
};

EdgeInsets mindmapPadding(int depth) => switch (depth) {
  0 => const EdgeInsets.symmetric(horizontal: 28, vertical: 16),
  1 => const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
  _ => const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
};

/// Works out where every thought of a map goes. Branches never overlap.
class MindmapPlan {
  final MindmapLayout direction;
  final Map<String, MindmapBox> boxes = {};
  final Color foreground;
  late final Rect bounds;

  MindmapPlan(MindmapNode root, this.direction, this.foreground) {
    final top = _create(root, null, 0, foreground, 1);
    final right = <MindmapBox>[], left = <MindmapBox>[];
    if (!root.collapsed) {
      for (final (i, child) in root.children.indexed) {
        final onLeft = direction == MindmapLayout.both && child.left;
        final box = _create(
          child,
          top,
          1,
          (child.color ?? mindmapColors[i % mindmapColors.length]).toColor(),
          onLeft ? -1 : 1,
        );
        (onLeft ? left : right).add(box);
      }
    }
    _place(top, right);
    _place(top, left);
    bounds = boxes.values
        .map((e) => e.rect)
        .reduce((a, b) => a.expandToInclude(b))
        .inflate(3);
  }

  final _children = <MindmapBox, List<MindmapBox>>{};
  final _extents = <MindmapBox, double>{};

  bool get _down => direction == MindmapLayout.down;

  MindmapBox _create(
    MindmapNode node,
    MindmapBox? parent,
    int depth,
    Color color,
    int side,
  ) {
    final textColor = switch (depth) {
      0 =>
        foreground.computeLuminance() > .4
            ? const Color(0xFF14161A)
            : const Color(0xFFFFFFFF),
      1 =>
        color.computeLuminance() > .42
            ? const Color(0xFF14161A)
            : const Color(0xFFFFFFFF),
      _ => foreground,
    };
    final text = TextPainter(
      text: TextSpan(
        text: node.text.isEmpty ? ' ' : node.text,
        style: TextStyle(
          color: textColor,
          fontSize: mindmapFontSize(depth),
          fontWeight: depth < 2 ? FontWeight.w600 : FontWeight.w400,
          height: 1.25,
        ),
      ),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: _maxTextWidth);
    final padding = mindmapPadding(depth);
    final box = MindmapBox._(
      node,
      parent,
      depth,
      color,
      text,
      padding.inflateSize(Size(max(text.width, 24), text.height)),
      side,
    );
    boxes[node.id] = box;
    if (depth > 0 && !node.collapsed) {
      _children[box] = [
        for (final child in node.children)
          _create(child, box, depth + 1, child.color?.toColor() ?? color, side),
      ];
    }
    return box;
  }

  double _across(MindmapBox box) => _down ? box.size.width : box.size.height;

  double _extent(MindmapBox box) =>
      _extents[box] ??= max(_across(box), _sum(_children[box] ?? const []));

  double _sum(List<MindmapBox> list) => list.isEmpty
      ? 0
      : list.fold(0.0, (sum, box) => sum + _extent(box)) +
            _siblingGap * (list.length - 1);

  void _place(MindmapBox parent, List<MindmapBox> children) {
    var position =
        (_down ? parent.center.dx : parent.center.dy) - _sum(children) / 2;
    for (final child in children) {
      final extent = _extent(child);
      final across = position + extent / 2;
      child.center = _down
          ? Offset(
              across,
              parent.rect.bottom + _levelGap * .8 + child.size.height / 2,
            )
          : Offset(
              child.side > 0
                  ? parent.rect.right + _levelGap + child.size.width / 2
                  : parent.rect.left - _levelGap - child.size.width / 2,
              across,
            );
      position += extent + _siblingGap;
      _place(child, _children[child] ?? const []);
    }
  }

  /// The curve from a thought to the one it hangs on.
  (Offset, Offset, Offset, Offset) connection(MindmapBox box) {
    final parent = box.parent!;
    if (_down) {
      final from = parent.rect.bottomCenter, to = box.rect.topCenter;
      final middle = (from.dy + to.dy) / 2;
      return (from, Offset(from.dx, middle), Offset(to.dx, middle), to);
    }
    final from = box.side > 0
        ? parent.rect.centerRight
        : parent.rect.centerLeft;
    final to = box.side > 0 ? box.rect.centerLeft : box.rect.centerRight;
    final middle = (from.dx + to.dx) / 2;
    return (from, Offset(middle, from.dy), Offset(middle, to.dy), to);
  }

  Radius radius(MindmapBox box) =>
      Radius.circular(min(box.size.height / 2, box.depth == 0 ? 22 : 14));

  /// Where the number of folded thoughts stands.
  Offset badge(MindmapBox box) => _down
      ? box.rect.bottomCenter
      : box.depth == 0 || box.side > 0
      ? box.rect.centerRight
      : box.rect.centerLeft;

  /// Draws everything, or only the branch below [branch].
  void paint(Canvas canvas, {String? branch}) {
    final only = branch == null
        ? null
        : boxes[branch]?.node.all.map((e) => e.id).toSet() ?? const <String>{};
    final shown = boxes.values
        .where((e) => only?.contains(e.node.id) ?? true)
        .toList();
    for (final box in shown) {
      if (box.parent == null || box.node.id == branch) continue;
      final (from, first, second, to) = connection(box);
      canvas.drawPath(
        Path()
          ..moveTo(from.dx, from.dy)
          ..cubicTo(first.dx, first.dy, second.dx, second.dy, to.dx, to.dy),
        Paint()
          ..color = box.color
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = box.depth == 1 ? 3 : 2,
      );
    }
    for (final box in shown) {
      final shape = RRect.fromRectAndRadius(box.rect, radius(box));
      if (box.depth < 2) {
        canvas.drawRRect(shape, Paint()..color = box.color);
      } else {
        canvas
          ..drawRRect(shape, Paint()..color = box.color.withValues(alpha: .1))
          ..drawRRect(
            shape.deflate(.75),
            Paint()
              ..color = box.color
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.5,
          );
      }
      box.text.paint(
        canvas,
        box.center - Offset(box.text.width / 2, box.text.height / 2),
      );
      if (box.hidden > 0) {
        final center = badge(box);
        final count = TextPainter(
          text: TextSpan(
            text: '${box.hidden}',
            style: const TextStyle(
              color: Color(0xFFFFFFFF),
              fontSize: 12,
              fontWeight: FontWeight.w600,
              height: 1,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        canvas.drawCircle(
          center,
          max(11, count.width / 2 + 5),
          Paint()..color = const Color(0xFF4B5563),
        );
        count.paint(canvas, center - Offset(count.width / 2, count.height / 2));
        count.dispose();
      }
    }
  }

  void dispose() {
    for (final box in boxes.values) {
      box.text.dispose();
    }
  }
}

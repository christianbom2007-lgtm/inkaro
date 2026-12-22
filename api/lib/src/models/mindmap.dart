import 'package:butterfly_api/src/converter/color.dart';
import 'package:dart_leap/dart_leap.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'mindmap.freezed.dart';
part 'mindmap.g.dart';

/// Where the branches grow: to both sides of the middle, to one side like an
/// outline, or downwards like a family tree.
enum MindmapLayout { both, right, down }

/// A thought and everything that hangs on it. Nodes never change, every
/// operation returns a new tree, so that undo and syncing stay simple.
@freezed
sealed class MindmapNode with _$MindmapNode {
  const MindmapNode._();

  const factory MindmapNode({
    required String id,
    @Default('') String text,
    @ColorJsonConverter() SRGBColor? color,
    @Default(false) bool collapsed,

    /// Side of a main branch if the map grows to both sides.
    @Default(false) bool left,
    @Default([]) List<MindmapNode> children,
  }) = _MindmapNode;

  factory MindmapNode.fromJson(Map<String, dynamic> json) =>
      _$MindmapNodeFromJson(json);

  Iterable<MindmapNode> get all sync* {
    yield this;
    for (final child in children) {
      yield* child.all;
    }
  }

  MindmapNode? find(String id) {
    for (final node in all) {
      if (node.id == id) return node;
    }
    return null;
  }

  MindmapNode? parentOf(String id) {
    for (final node in all) {
      if (node.children.any((child) => child.id == id)) return node;
    }
    return null;
  }

  /// This tree with the node [id] replaced.
  MindmapNode update(String id, MindmapNode Function(MindmapNode) change) {
    if (this.id == id) return change(this);
    if (find(id) == null) return this;
    return copyWith(
      children: [for (final child in children) child.update(id, change)],
    );
  }

  /// Hangs [node] on [parent], at [index] or at the end.
  MindmapNode insert(String parent, MindmapNode node, [int? index]) =>
      update(parent, (current) {
        final list = [...current.children];
        list.insert((index ?? list.length).clamp(0, list.length), node);
        return current.copyWith(children: list, collapsed: false);
      });

  /// Without the node [id] and its branch. The root stays.
  MindmapNode remove(String id) => copyWith(
    children: [
      for (final child in children)
        if (child.id != id) child.remove(id),
    ],
  );

  /// Moves a branch below [parent]. A branch cannot hang on itself.
  MindmapNode move(String id, String parent, [int? index, bool? left]) {
    final branch = find(id);
    if (branch == null || id == this.id || branch.find(parent) != null) {
      return this;
    }
    final old = parentOf(id);
    var target = index;
    if (old != null && old.id == parent && target != null) {
      final from = old.children.indexWhere((child) => child.id == id);
      if (from < target) target--;
    }
    return remove(id)
        .insert(parent, branch.copyWith(left: left ?? branch.left), target);
  }

  /// The side with less on it, for a new main branch.
  bool get lighterSideIsLeft {
    var right = 0, left = 0;
    for (final child in children) {
      child.left ? left += child.all.length : right += child.all.length;
    }
    return left < right;
  }

  /// The map as indented lines, for copying and for other apps.
  String toOutline([int depth = 0]) => [
    '${'\t' * depth}- $text',
    for (final child in children) child.toOutline(depth + 1),
  ].join('\n');
}

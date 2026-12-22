import 'dart:math';

import 'package:freezed_annotation/freezed_annotation.dart';

import '../converter/core.dart';

part 'diagram.freezed.dart';
part 'diagram.g.dart';

/// The symbols of an entity relationship model in the notation of Chen.
enum DiagramShape {
  entity,
  weakEntity,
  relationship,
  weakRelationship,
  attribute,
  keyAttribute,
  multiAttribute,
  derivedAttribute,
  generalization;

  bool get isEntity => this == entity || this == weakEntity;
  bool get isRelationship => this == relationship || this == weakRelationship;
  bool get isAttribute =>
      this == attribute ||
      this == keyAttribute ||
      this == multiAttribute ||
      this == derivedAttribute;
}

/// A symbol with its center, relative to the position of the diagram.
@freezed
sealed class DiagramNode with _$DiagramNode {
  const factory DiagramNode({
    required String id,
    @Default(DiagramShape.entity) DiagramShape shape,
    @Default('') String text,
    @DoublePointJsonConverter() @Default(Point(0.0, 0.0)) Point<double> center,
  }) = _DiagramNode;

  factory DiagramNode.fromJson(Map<String, dynamic> json) =>
      _$DiagramNodeFromJson(json);
}

/// A line between two symbols, for example with the cardinality "n".
@freezed
sealed class DiagramEdge with _$DiagramEdge {
  const DiagramEdge._();

  const factory DiagramEdge({
    required String from,
    required String to,
    @Default('') String text,

    /// Drawn as a double line: everything has to take part.
    @Default(false) bool total,
  }) = _DiagramEdge;

  factory DiagramEdge.fromJson(Map<String, dynamic> json) =>
      _$DiagramEdgeFromJson(json);

  bool joins(String a, String b) =>
      from == a && to == b || from == b && to == a;
}

/// Symbols and lines never change, every operation returns a new diagram, so
/// that undo and syncing stay simple.
@freezed
sealed class DiagramContent with _$DiagramContent {
  const DiagramContent._();

  const factory DiagramContent({
    @Default([]) List<DiagramNode> nodes,
    @Default([]) List<DiagramEdge> edges,
  }) = _DiagramContent;

  factory DiagramContent.fromJson(Map<String, dynamic> json) =>
      _$DiagramContentFromJson(json);

  DiagramNode? find(String id) {
    for (final node in nodes) {
      if (node.id == id) return node;
    }
    return null;
  }

  DiagramEdge? edge(String a, String b) {
    for (final edge in edges) {
      if (edge.joins(a, b)) return edge;
    }
    return null;
  }

  Iterable<String> neighbours(String id) => [
    for (final edge in edges)
      if (edge.from == id) edge.to else if (edge.to == id) edge.from,
  ];

  DiagramContent add(DiagramNode node, {String? to}) {
    final next = copyWith(nodes: [...nodes, node]);
    return to == null ? next : next.connect(to, node.id);
  }

  DiagramContent update(String id, DiagramNode Function(DiagramNode) change) =>
      copyWith(
        nodes: [for (final node in nodes) node.id == id ? change(node) : node],
      );

  /// Without the symbol [id] and the lines that lead to it.
  DiagramContent remove(String id) => DiagramContent(
    nodes: [
      for (final node in nodes)
        if (node.id != id) node,
    ],
    edges: [
      for (final edge in edges)
        if (edge.from != id && edge.to != id) edge,
    ],
  );

  /// Two symbols share one line at most.
  DiagramContent connect(String from, String to) =>
      from == to ||
          edge(from, to) != null ||
          find(from) == null ||
          find(to) == null
      ? this
      : copyWith(
          edges: [
            ...edges,
            DiagramEdge(from: from, to: to),
          ],
        );

  DiagramContent updateEdge(
    String a,
    String b,
    DiagramEdge Function(DiagramEdge) change,
  ) => copyWith(
    edges: [for (final edge in edges) edge.joins(a, b) ? change(edge) : edge],
  );

  DiagramContent disconnect(String a, String b) => copyWith(
    edges: [
      for (final edge in edges)
        if (!edge.joins(a, b)) edge,
    ],
  );

  /// The model as text, for copying and for other apps.
  String toOutline() {
    String name(String id) {
      final text = find(id)?.text.trim() ?? '';
      return text.isEmpty ? '…' : text;
    }

    return [
      for (final node in nodes)
        if (node.shape.isEntity)
          '- ${name(node.id)}${_attributes(node.id, name)}',
      for (final node in nodes)
        if (node.shape.isRelationship || node.shape == .generalization)
          '- ${node.shape == .generalization && node.text.isEmpty ? 'ist' : name(node.id)}: '
              '${[for (final edge in edges)
                if (edge.from == node.id || edge.to == node.id)
                  if (find(edge.from == node.id ? edge.to : edge.from) case final other? when !other.shape.isAttribute) '${name(other.id)}${edge.text.isEmpty ? '' : ' [${edge.text}]'}'].join(', ')}${_attributes(node.id, name)}',
    ].join('\n');
  }

  String _attributes(String id, String Function(String) name) {
    final list = [
      for (final other in neighbours(id))
        if (find(other) case final node? when node.shape.isAttribute)
          node.shape == .keyAttribute
              ? '${name(other)} (Schlüssel)'
              : name(other),
    ];
    return list.isEmpty ? '' : ' (${list.join(', ')})';
  }
}

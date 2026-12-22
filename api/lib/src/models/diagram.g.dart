// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'diagram.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_DiagramNode _$DiagramNodeFromJson(Map json) => _DiagramNode(
  id: json['id'] as String,
  shape:
      $enumDecodeNullable(_$DiagramShapeEnumMap, json['shape']) ??
      DiagramShape.entity,
  text: json['text'] as String? ?? '',
  center: json['center'] == null
      ? const Point(0.0, 0.0)
      : const DoublePointJsonConverter().fromJson(json['center'] as Map),
);

Map<String, dynamic> _$DiagramNodeToJson(_DiagramNode instance) =>
    <String, dynamic>{
      'id': instance.id,
      'shape': _$DiagramShapeEnumMap[instance.shape]!,
      'text': instance.text,
      'center': const DoublePointJsonConverter().toJson(instance.center),
    };

const _$DiagramShapeEnumMap = {
  DiagramShape.entity: 'entity',
  DiagramShape.weakEntity: 'weakEntity',
  DiagramShape.relationship: 'relationship',
  DiagramShape.weakRelationship: 'weakRelationship',
  DiagramShape.attribute: 'attribute',
  DiagramShape.keyAttribute: 'keyAttribute',
  DiagramShape.multiAttribute: 'multiAttribute',
  DiagramShape.derivedAttribute: 'derivedAttribute',
  DiagramShape.generalization: 'generalization',
};

_DiagramEdge _$DiagramEdgeFromJson(Map json) => _DiagramEdge(
  from: json['from'] as String,
  to: json['to'] as String,
  text: json['text'] as String? ?? '',
  total: json['total'] as bool? ?? false,
);

Map<String, dynamic> _$DiagramEdgeToJson(_DiagramEdge instance) =>
    <String, dynamic>{
      'from': instance.from,
      'to': instance.to,
      'text': instance.text,
      'total': instance.total,
    };

_DiagramContent _$DiagramContentFromJson(Map json) => _DiagramContent(
  nodes:
      (json['nodes'] as List<dynamic>?)
          ?.map(
            (e) => DiagramNode.fromJson(Map<String, dynamic>.from(e as Map)),
          )
          .toList() ??
      const [],
  edges:
      (json['edges'] as List<dynamic>?)
          ?.map(
            (e) => DiagramEdge.fromJson(Map<String, dynamic>.from(e as Map)),
          )
          .toList() ??
      const [],
);

Map<String, dynamic> _$DiagramContentToJson(_DiagramContent instance) =>
    <String, dynamic>{
      'nodes': instance.nodes.map((e) => e.toJson()).toList(),
      'edges': instance.edges.map((e) => e.toJson()).toList(),
    };

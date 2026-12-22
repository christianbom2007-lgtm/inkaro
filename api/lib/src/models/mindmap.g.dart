// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'mindmap.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_MindmapNode _$MindmapNodeFromJson(Map json) => _MindmapNode(
  id: json['id'] as String,
  text: json['text'] as String? ?? '',
  color: _$JsonConverterFromJson<int, SRGBColor>(
    json['color'],
    const ColorJsonConverter().fromJson,
  ),
  collapsed: json['collapsed'] as bool? ?? false,
  left: json['left'] as bool? ?? false,
  children:
      (json['children'] as List<dynamic>?)
          ?.map(
            (e) => MindmapNode.fromJson(Map<String, dynamic>.from(e as Map)),
          )
          .toList() ??
      const [],
);

Map<String, dynamic> _$MindmapNodeToJson(_MindmapNode instance) =>
    <String, dynamic>{
      'id': instance.id,
      'text': instance.text,
      'color': _$JsonConverterToJson<int, SRGBColor>(
        instance.color,
        const ColorJsonConverter().toJson,
      ),
      'collapsed': instance.collapsed,
      'left': instance.left,
      'children': instance.children.map((e) => e.toJson()).toList(),
    };

Value? _$JsonConverterFromJson<Json, Value>(
  Object? json,
  Value? Function(Json json) fromJson,
) => json == null ? null : fromJson(json as Json);

Json? _$JsonConverterToJson<Json, Value>(
  Value? value,
  Json? Function(Value value) toJson,
) => value == null ? null : toJson(value);

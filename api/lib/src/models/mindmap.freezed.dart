// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'mindmap.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$MindmapNode {

 String get id; String get text;@ColorJsonConverter() SRGBColor? get color; bool get collapsed;/// Side of a main branch if the map grows to both sides.
 bool get left; List<MindmapNode> get children;
/// Create a copy of MindmapNode
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$MindmapNodeCopyWith<MindmapNode> get copyWith => _$MindmapNodeCopyWithImpl<MindmapNode>(this as MindmapNode, _$identity);

  /// Serializes this MindmapNode to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as MindmapNode;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is MindmapNode&&(identical(other.id, _this.id) || other.id == _this.id)&&(identical(other.text, _this.text) || other.text == _this.text)&&(identical(other.color, _this.color) || other.color == _this.color)&&(identical(other.collapsed, _this.collapsed) || other.collapsed == _this.collapsed)&&(identical(other.left, _this.left) || other.left == _this.left)&&const DeepCollectionEquality().equals(other.children, _this.children));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as MindmapNode;
  return Object.hash(runtimeType,_this.id,_this.text,_this.color,_this.collapsed,_this.left,const DeepCollectionEquality().hash(_this.children));
}

@override
String toString() {
  final _this = this as MindmapNode;
  return 'MindmapNode(id: ${_this.id}, text: ${_this.text}, color: ${_this.color}, collapsed: ${_this.collapsed}, left: ${_this.left}, children: ${_this.children})';
}


}

/// @nodoc
abstract mixin class $MindmapNodeCopyWith<$Res>  {
  factory $MindmapNodeCopyWith(MindmapNode value, $Res Function(MindmapNode) _then) = _$MindmapNodeCopyWithImpl;
@useResult
$Res call({
 String id, String text,@ColorJsonConverter() SRGBColor? color, bool collapsed, bool left, List<MindmapNode> children
});




}
/// @nodoc
class _$MindmapNodeCopyWithImpl<$Res>
    implements $MindmapNodeCopyWith<$Res> {
  _$MindmapNodeCopyWithImpl(this._self, this._then);

  final MindmapNode _self;
  final $Res Function(MindmapNode) _then;

/// Create a copy of MindmapNode
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? id = null,Object? text = null,Object? color = freezed,Object? collapsed = null,Object? left = null,Object? children = null,}) {
  return _then(MindmapNode(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,text: null == text ? _self.text : text // ignore: cast_nullable_to_non_nullable
as String,color: freezed == color ? _self.color : color // ignore: cast_nullable_to_non_nullable
as SRGBColor?,collapsed: null == collapsed ? _self.collapsed : collapsed // ignore: cast_nullable_to_non_nullable
as bool,left: null == left ? _self.left : left // ignore: cast_nullable_to_non_nullable
as bool,children: null == children ? _self.children : children // ignore: cast_nullable_to_non_nullable
as List<MindmapNode>,
  ));
}

}



/// @nodoc
@JsonSerializable()

class _MindmapNode extends MindmapNode {
  const _MindmapNode({required this.id, this.text = '', @ColorJsonConverter() this.color, this.collapsed = false, this.left = false,  List<MindmapNode> children = const []}): _children = children,super._();
  factory _MindmapNode.fromJson(Map<String, dynamic> json) => _$MindmapNodeFromJson(json);

@override final  String id;
@override@JsonKey() final  String text;
@override@ColorJsonConverter() final  SRGBColor? color;
@override@JsonKey() final  bool collapsed;
/// Side of a main branch if the map grows to both sides.
@override@JsonKey() final  bool left;
 final  List<MindmapNode> _children;
@override@JsonKey() List<MindmapNode> get children {
  if (_children is EqualUnmodifiableListView) return _children;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_children);
}


/// Create a copy of MindmapNode
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$MindmapNodeCopyWith<_MindmapNode> get copyWith => __$MindmapNodeCopyWithImpl<_MindmapNode>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$MindmapNodeToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _MindmapNode&&(identical(other.id, id) || other.id == id)&&(identical(other.text, text) || other.text == text)&&(identical(other.color, color) || other.color == color)&&(identical(other.collapsed, collapsed) || other.collapsed == collapsed)&&(identical(other.left, left) || other.left == left)&&const DeepCollectionEquality().equals(other.children, _children));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,id,text,color,collapsed,left,const DeepCollectionEquality().hash(_children));
}

@override
String toString() {
    return 'MindmapNode(id: $id, text: $text, color: $color, collapsed: $collapsed, left: $left, children: $children)';
}


}

/// @nodoc
abstract mixin class _$MindmapNodeCopyWith<$Res> implements $MindmapNodeCopyWith<$Res> {
  factory _$MindmapNodeCopyWith(_MindmapNode value, $Res Function(_MindmapNode) _then) = __$MindmapNodeCopyWithImpl;
@override @useResult
$Res call({
 String id, String text,@ColorJsonConverter() SRGBColor? color, bool collapsed, bool left, List<MindmapNode> children
});




}
/// @nodoc
class __$MindmapNodeCopyWithImpl<$Res>
    implements _$MindmapNodeCopyWith<$Res> {
  __$MindmapNodeCopyWithImpl(this._self, this._then);

  final _MindmapNode _self;
  final $Res Function(_MindmapNode) _then;

/// Create a copy of MindmapNode
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? id = null,Object? text = null,Object? color = freezed,Object? collapsed = null,Object? left = null,Object? children = null,}) {
  return _then(_MindmapNode(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,text: null == text ? _self.text : text // ignore: cast_nullable_to_non_nullable
as String,color: freezed == color ? _self.color : color // ignore: cast_nullable_to_non_nullable
as SRGBColor?,collapsed: null == collapsed ? _self.collapsed : collapsed // ignore: cast_nullable_to_non_nullable
as bool,left: null == left ? _self.left : left // ignore: cast_nullable_to_non_nullable
as bool,children: null == children ? _self._children : children // ignore: cast_nullable_to_non_nullable
as List<MindmapNode>,
  ));
}


}

// dart format on

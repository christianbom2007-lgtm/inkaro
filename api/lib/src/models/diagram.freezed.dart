// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'diagram.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$DiagramNode {

 String get id; DiagramShape get shape; String get text;@DoublePointJsonConverter() Point<double> get center;
/// Create a copy of DiagramNode
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$DiagramNodeCopyWith<DiagramNode> get copyWith => _$DiagramNodeCopyWithImpl<DiagramNode>(this as DiagramNode, _$identity);

  /// Serializes this DiagramNode to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as DiagramNode;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is DiagramNode&&(identical(other.id, _this.id) || other.id == _this.id)&&(identical(other.shape, _this.shape) || other.shape == _this.shape)&&(identical(other.text, _this.text) || other.text == _this.text)&&(identical(other.center, _this.center) || other.center == _this.center));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as DiagramNode;
  return Object.hash(runtimeType,_this.id,_this.shape,_this.text,_this.center);
}

@override
String toString() {
  final _this = this as DiagramNode;
  return 'DiagramNode(id: ${_this.id}, shape: ${_this.shape}, text: ${_this.text}, center: ${_this.center})';
}


}

/// @nodoc
abstract mixin class $DiagramNodeCopyWith<$Res>  {
  factory $DiagramNodeCopyWith(DiagramNode value, $Res Function(DiagramNode) _then) = _$DiagramNodeCopyWithImpl;
@useResult
$Res call({
 String id, DiagramShape shape, String text,@DoublePointJsonConverter() Point<double> center
});




}
/// @nodoc
class _$DiagramNodeCopyWithImpl<$Res>
    implements $DiagramNodeCopyWith<$Res> {
  _$DiagramNodeCopyWithImpl(this._self, this._then);

  final DiagramNode _self;
  final $Res Function(DiagramNode) _then;

/// Create a copy of DiagramNode
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? id = null,Object? shape = null,Object? text = null,Object? center = null,}) {
  return _then(DiagramNode(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,shape: null == shape ? _self.shape : shape // ignore: cast_nullable_to_non_nullable
as DiagramShape,text: null == text ? _self.text : text // ignore: cast_nullable_to_non_nullable
as String,center: null == center ? _self.center : center // ignore: cast_nullable_to_non_nullable
as Point<double>,
  ));
}

}



/// @nodoc
@JsonSerializable()

class _DiagramNode implements DiagramNode {
  const _DiagramNode({required this.id, this.shape = DiagramShape.entity, this.text = '', @DoublePointJsonConverter() this.center = const Point(0.0, 0.0)});
  factory _DiagramNode.fromJson(Map<String, dynamic> json) => _$DiagramNodeFromJson(json);

@override final  String id;
@override@JsonKey() final  DiagramShape shape;
@override@JsonKey() final  String text;
@override@JsonKey()@DoublePointJsonConverter() final  Point<double> center;

/// Create a copy of DiagramNode
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$DiagramNodeCopyWith<_DiagramNode> get copyWith => __$DiagramNodeCopyWithImpl<_DiagramNode>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$DiagramNodeToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _DiagramNode&&(identical(other.id, id) || other.id == id)&&(identical(other.shape, shape) || other.shape == shape)&&(identical(other.text, text) || other.text == text)&&(identical(other.center, center) || other.center == center));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,id,shape,text,center);
}

@override
String toString() {
    return 'DiagramNode(id: $id, shape: $shape, text: $text, center: $center)';
}


}

/// @nodoc
abstract mixin class _$DiagramNodeCopyWith<$Res> implements $DiagramNodeCopyWith<$Res> {
  factory _$DiagramNodeCopyWith(_DiagramNode value, $Res Function(_DiagramNode) _then) = __$DiagramNodeCopyWithImpl;
@override @useResult
$Res call({
 String id, DiagramShape shape, String text,@DoublePointJsonConverter() Point<double> center
});




}
/// @nodoc
class __$DiagramNodeCopyWithImpl<$Res>
    implements _$DiagramNodeCopyWith<$Res> {
  __$DiagramNodeCopyWithImpl(this._self, this._then);

  final _DiagramNode _self;
  final $Res Function(_DiagramNode) _then;

/// Create a copy of DiagramNode
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? id = null,Object? shape = null,Object? text = null,Object? center = null,}) {
  return _then(_DiagramNode(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,shape: null == shape ? _self.shape : shape // ignore: cast_nullable_to_non_nullable
as DiagramShape,text: null == text ? _self.text : text // ignore: cast_nullable_to_non_nullable
as String,center: null == center ? _self.center : center // ignore: cast_nullable_to_non_nullable
as Point<double>,
  ));
}


}


/// @nodoc
mixin _$DiagramEdge {

 String get from; String get to; String get text;/// Drawn as a double line: everything has to take part.
 bool get total;
/// Create a copy of DiagramEdge
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$DiagramEdgeCopyWith<DiagramEdge> get copyWith => _$DiagramEdgeCopyWithImpl<DiagramEdge>(this as DiagramEdge, _$identity);

  /// Serializes this DiagramEdge to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as DiagramEdge;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is DiagramEdge&&(identical(other.from, _this.from) || other.from == _this.from)&&(identical(other.to, _this.to) || other.to == _this.to)&&(identical(other.text, _this.text) || other.text == _this.text)&&(identical(other.total, _this.total) || other.total == _this.total));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as DiagramEdge;
  return Object.hash(runtimeType,_this.from,_this.to,_this.text,_this.total);
}

@override
String toString() {
  final _this = this as DiagramEdge;
  return 'DiagramEdge(from: ${_this.from}, to: ${_this.to}, text: ${_this.text}, total: ${_this.total})';
}


}

/// @nodoc
abstract mixin class $DiagramEdgeCopyWith<$Res>  {
  factory $DiagramEdgeCopyWith(DiagramEdge value, $Res Function(DiagramEdge) _then) = _$DiagramEdgeCopyWithImpl;
@useResult
$Res call({
 String from, String to, String text, bool total
});




}
/// @nodoc
class _$DiagramEdgeCopyWithImpl<$Res>
    implements $DiagramEdgeCopyWith<$Res> {
  _$DiagramEdgeCopyWithImpl(this._self, this._then);

  final DiagramEdge _self;
  final $Res Function(DiagramEdge) _then;

/// Create a copy of DiagramEdge
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? from = null,Object? to = null,Object? text = null,Object? total = null,}) {
  return _then(DiagramEdge(
from: null == from ? _self.from : from // ignore: cast_nullable_to_non_nullable
as String,to: null == to ? _self.to : to // ignore: cast_nullable_to_non_nullable
as String,text: null == text ? _self.text : text // ignore: cast_nullable_to_non_nullable
as String,total: null == total ? _self.total : total // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}

}



/// @nodoc
@JsonSerializable()

class _DiagramEdge extends DiagramEdge {
  const _DiagramEdge({required this.from, required this.to, this.text = '', this.total = false}): super._();
  factory _DiagramEdge.fromJson(Map<String, dynamic> json) => _$DiagramEdgeFromJson(json);

@override final  String from;
@override final  String to;
@override@JsonKey() final  String text;
/// Drawn as a double line: everything has to take part.
@override@JsonKey() final  bool total;

/// Create a copy of DiagramEdge
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$DiagramEdgeCopyWith<_DiagramEdge> get copyWith => __$DiagramEdgeCopyWithImpl<_DiagramEdge>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$DiagramEdgeToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _DiagramEdge&&(identical(other.from, from) || other.from == from)&&(identical(other.to, to) || other.to == to)&&(identical(other.text, text) || other.text == text)&&(identical(other.total, total) || other.total == total));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,from,to,text,total);
}

@override
String toString() {
    return 'DiagramEdge(from: $from, to: $to, text: $text, total: $total)';
}


}

/// @nodoc
abstract mixin class _$DiagramEdgeCopyWith<$Res> implements $DiagramEdgeCopyWith<$Res> {
  factory _$DiagramEdgeCopyWith(_DiagramEdge value, $Res Function(_DiagramEdge) _then) = __$DiagramEdgeCopyWithImpl;
@override @useResult
$Res call({
 String from, String to, String text, bool total
});




}
/// @nodoc
class __$DiagramEdgeCopyWithImpl<$Res>
    implements _$DiagramEdgeCopyWith<$Res> {
  __$DiagramEdgeCopyWithImpl(this._self, this._then);

  final _DiagramEdge _self;
  final $Res Function(_DiagramEdge) _then;

/// Create a copy of DiagramEdge
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? from = null,Object? to = null,Object? text = null,Object? total = null,}) {
  return _then(_DiagramEdge(
from: null == from ? _self.from : from // ignore: cast_nullable_to_non_nullable
as String,to: null == to ? _self.to : to // ignore: cast_nullable_to_non_nullable
as String,text: null == text ? _self.text : text // ignore: cast_nullable_to_non_nullable
as String,total: null == total ? _self.total : total // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}


}


/// @nodoc
mixin _$DiagramContent {

 List<DiagramNode> get nodes; List<DiagramEdge> get edges;
/// Create a copy of DiagramContent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$DiagramContentCopyWith<DiagramContent> get copyWith => _$DiagramContentCopyWithImpl<DiagramContent>(this as DiagramContent, _$identity);

  /// Serializes this DiagramContent to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as DiagramContent;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is DiagramContent&&const DeepCollectionEquality().equals(other.nodes, _this.nodes)&&const DeepCollectionEquality().equals(other.edges, _this.edges));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as DiagramContent;
  return Object.hash(runtimeType,const DeepCollectionEquality().hash(_this.nodes),const DeepCollectionEquality().hash(_this.edges));
}

@override
String toString() {
  final _this = this as DiagramContent;
  return 'DiagramContent(nodes: ${_this.nodes}, edges: ${_this.edges})';
}


}

/// @nodoc
abstract mixin class $DiagramContentCopyWith<$Res>  {
  factory $DiagramContentCopyWith(DiagramContent value, $Res Function(DiagramContent) _then) = _$DiagramContentCopyWithImpl;
@useResult
$Res call({
 List<DiagramNode> nodes, List<DiagramEdge> edges
});




}
/// @nodoc
class _$DiagramContentCopyWithImpl<$Res>
    implements $DiagramContentCopyWith<$Res> {
  _$DiagramContentCopyWithImpl(this._self, this._then);

  final DiagramContent _self;
  final $Res Function(DiagramContent) _then;

/// Create a copy of DiagramContent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? nodes = null,Object? edges = null,}) {
  return _then(DiagramContent(
nodes: null == nodes ? _self.nodes : nodes // ignore: cast_nullable_to_non_nullable
as List<DiagramNode>,edges: null == edges ? _self.edges : edges // ignore: cast_nullable_to_non_nullable
as List<DiagramEdge>,
  ));
}

}



/// @nodoc
@JsonSerializable()

class _DiagramContent extends DiagramContent {
  const _DiagramContent({ List<DiagramNode> nodes = const [],  List<DiagramEdge> edges = const []}): _nodes = nodes,_edges = edges,super._();
  factory _DiagramContent.fromJson(Map<String, dynamic> json) => _$DiagramContentFromJson(json);

 final  List<DiagramNode> _nodes;
@override@JsonKey() List<DiagramNode> get nodes {
  if (_nodes is EqualUnmodifiableListView) return _nodes;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_nodes);
}

 final  List<DiagramEdge> _edges;
@override@JsonKey() List<DiagramEdge> get edges {
  if (_edges is EqualUnmodifiableListView) return _edges;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_edges);
}


/// Create a copy of DiagramContent
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$DiagramContentCopyWith<_DiagramContent> get copyWith => __$DiagramContentCopyWithImpl<_DiagramContent>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$DiagramContentToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _DiagramContent&&const DeepCollectionEquality().equals(other.nodes, _nodes)&&const DeepCollectionEquality().equals(other.edges, _edges));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,const DeepCollectionEquality().hash(_nodes),const DeepCollectionEquality().hash(_edges));
}

@override
String toString() {
    return 'DiagramContent(nodes: $nodes, edges: $edges)';
}


}

/// @nodoc
abstract mixin class _$DiagramContentCopyWith<$Res> implements $DiagramContentCopyWith<$Res> {
  factory _$DiagramContentCopyWith(_DiagramContent value, $Res Function(_DiagramContent) _then) = __$DiagramContentCopyWithImpl;
@override @useResult
$Res call({
 List<DiagramNode> nodes, List<DiagramEdge> edges
});




}
/// @nodoc
class __$DiagramContentCopyWithImpl<$Res>
    implements _$DiagramContentCopyWith<$Res> {
  __$DiagramContentCopyWithImpl(this._self, this._then);

  final _DiagramContent _self;
  final $Res Function(_DiagramContent) _then;

/// Create a copy of DiagramContent
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? nodes = null,Object? edges = null,}) {
  return _then(_DiagramContent(
nodes: null == nodes ? _self._nodes : nodes // ignore: cast_nullable_to_non_nullable
as List<DiagramNode>,edges: null == edges ? _self._edges : edges // ignore: cast_nullable_to_non_nullable
as List<DiagramEdge>,
  ));
}


}

// dart format on

import 'dart:convert';

import 'package:butterfly_api/butterfly_api.dart';
import 'package:test/test.dart';

const _model = DiagramContent(
  nodes: [
    DiagramNode(id: 'k', text: 'Kunde'),
    DiagramNode(id: 'b', text: 'bestellt', shape: DiagramShape.relationship),
    DiagramNode(id: 'a', text: 'Artikel'),
    DiagramNode(id: 'n', text: 'Nr', shape: DiagramShape.keyAttribute),
  ],
  edges: [
    DiagramEdge(from: 'k', to: 'b', text: 'n'),
    DiagramEdge(from: 'b', to: 'a', text: 'm', total: true),
    DiagramEdge(from: 'k', to: 'n'),
  ],
);

void main() {
  test('two symbols share one line at most', () {
    expect(_model.connect('b', 'k'), _model);
    expect(_model.connect('k', 'k'), _model);
    expect(_model.connect('k', 'gone'), _model);
    expect(_model.connect('k', 'a').edges, hasLength(4));
  });

  test('a removed symbol takes its lines along', () {
    final left = _model.remove('b');
    expect(left.nodes, hasLength(3));
    expect(left.edges.single.to, 'n');
  });

  test('a new symbol hangs on another one', () {
    final next = _model.add(const DiagramNode(id: 'x'), to: 'a');
    expect(next.edge('x', 'a'), isNotNull);
  });

  test('survives saving', () {
    final element = PadElement.diagram(id: 'd', content: _model);
    expect(
      PadElement.fromJson(jsonDecode(jsonEncode(element.toJson()))),
      element,
    );
    final tool = Tool.diagram(shape: DiagramShape.weakEntity);
    expect(Tool.fromJson(jsonDecode(jsonEncode(tool.toJson()))), tool);
  });

  test('reads as text', () {
    expect(
      _model.toOutline(),
      '- Kunde (Nr (Schlüssel))\n- Artikel\n- bestellt: Kunde [n], Artikel [m]',
    );
  });
}

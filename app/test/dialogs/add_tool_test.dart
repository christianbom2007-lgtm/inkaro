import 'package:butterfly/dialogs/import/add.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a tool that is there already is not added again', () {
    final tools = [
      Tool.pen(id: 'a', name: 'Füller'),
      Tool.mindmap(id: 'b'),
      Tool.table(id: 'c', columns: 5),
    ];
    expect(indexOfSameTool(tools, Tool.mindmap(id: 'x')), 1);
    expect(indexOfSameTool(tools, Tool.table(id: 'x', columns: 3)), 2);
    expect(indexOfSameTool(tools, Tool.pen(id: 'x')), 0);
    expect(
      indexOfSameTool(tools, Tool.pen(id: 'x', shapeDetectionTime: 9)),
      -1,
    );
    expect(indexOfSameTool(tools, Tool.hand(id: 'x')), -1);
  });
}

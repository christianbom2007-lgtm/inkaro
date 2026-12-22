import 'package:butterfly/handlers/handler.dart';
import 'package:butterfly/renderers/mindmap_layout.dart';
import 'package:butterfly/renderers/renderer.dart';
import 'package:butterfly/views/mindmap.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

MindmapNode _node(String id, [List<MindmapNode> children = const []]) =>
    MindmapNode(id: id, text: id, children: children);

final _root = _node('root', [
  _node('a', [_node('a1'), _node('a2'), _node('a3')]),
  _node('b', [
    _node('b1', [_node('b11'), _node('b12')]),
  ]).copyWith(left: true),
  _node('c').copyWith(left: true),
  _node('d'),
]);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final layout in MindmapLayout.values) {
    test('no thoughts overlap: ${layout.name}', () {
      final plan = MindmapPlan(_root, layout, const Color(0xFF000000));
      final boxes = plan.boxes.values.toList();
      expect(boxes, hasLength(_root.all.length));
      for (final (i, box) in boxes.indexed) {
        for (final other in boxes.skip(i + 1)) {
          expect(
            box.rect.overlaps(other.rect),
            isFalse,
            reason: '${box.node.id} and ${other.node.id}',
          );
        }
        expect(plan.bounds.contains(box.rect.topLeft), isTrue);
      }
    });
  }

  test('branches grow to their side', () {
    final plan = MindmapPlan(_root, .both, const Color(0xFF000000));
    expect(plan.boxes['a1']!.center.dx, greaterThan(0));
    expect(plan.boxes['b11']!.center.dx, lessThan(0));
  });

  test('folded branches are hidden and counted', () {
    final plan = MindmapPlan(
      _root.update('b', (e) => e.copyWith(collapsed: true)),
      .right,
      const Color(0xFF000000),
    );
    expect(plan.boxes.containsKey('b1'), isFalse);
    expect(plan.boxes['b']!.hidden, 3);
  });

  test('a branch moves, but never below itself', () {
    final moved = _root.move('b', 'a');
    expect(moved.parentOf('b')!.id, 'a');
    expect(moved.all.length, _root.all.length);
    expect(_root.move('b', 'b11'), _root);
    expect(_root.move('root', 'a'), _root);
  });

  test('order among neighbours', () {
    final moved = _root.move('a1', 'a', 3);
    expect(moved.find('a')!.children.map((e) => e.id), ['a2', 'a3', 'a1']);
    final back = moved.move('a1', 'a', 0);
    expect(back.find('a')!.children.map((e) => e.id), ['a1', 'a2', 'a3']);
  });

  test('dropping on a thought hangs the branch there', () {
    final plan = MindmapPlan(_root, .both, const Color(0xFF000000));
    final drop = findMindmapDrop(plan, 'a1', plan.boxes['d']!.center)!;
    expect(drop.parent, 'd');
    expect(
      findMindmapDrop(plan, 'b', plan.boxes['b11']!.center)?.parent,
      'root',
    );
  });

  test('dropping between neighbours changes the order', () {
    final plan = MindmapPlan(_root, .both, const Color(0xFF000000));
    final last = plan.boxes['a3']!;
    final drop = findMindmapDrop(
      plan,
      'a1',
      Offset(last.center.dx, last.rect.bottom + 30),
    )!;
    expect(drop, (parent: 'a', index: 3, left: null));
  });

  test('survives saving', () {
    final map = createMindmap(
      const Offset(10, 20),
      dark: true,
    ).copyWith(root: _root);
    expect(PadElement.fromJson(map.toJson()), map);
  });

  test('scaling keeps the place of the corner', () {
    final map = MindmapRenderer(
      createMindmap(const Offset(300, 200), dark: false).copyWith(root: _root),
    );
    final moved = map.transform(
      position: const Offset(50, 60),
      relative: false,
      scaleX: 2,
      scaleY: 2,
    )!;
    expect(moved.rect!.width, closeTo(map.rect.width * 2, 1e-3));
    expect(moved.rect!.left, closeTo(50, 1e-3));
    expect(moved.rect!.top, closeTo(60, 1e-3));
  });

  test('outline', () {
    expect(
      _node('x', [
        _node('y', [_node('z')]),
      ]).toOutline(),
      '- x\n\t- y\n\t\t- z',
    );
  });
}

import 'dart:io';
import 'dart:math';

import 'package:butterfly/dialogs/graph.dart';
import 'package:butterfly/models/cover.dart';
import 'package:butterfly/services/graph.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:xml/xml.dart';

String _svg(Graph graph) =>
    graph.toSvg(colors: const ['#8fb0ff', '#ff9d7a'], ink: '#dfe3ec');

void main() {
  Matcher near(double x, double y) => predicate<Point<double>>(
    (e) => (e.x - x).abs() < 1e-3 && (e.y - y).abs() < 1e-3,
    '($x|$y)',
  );

  test('findet Nullstellen und Extrempunkte, aber keine an Polen', () {
    const graph = Graph();
    expect(
      graph.pointsOf('x²-4'),
      unorderedEquals([near(-2, 0), near(2, 0), near(0, -4)]),
    );
    expect(graph.pointsOf('1/x'), isEmpty);
    expect(graph.pointsOf('x²'), [near(0, 0)]);
    expect(graph.pointsOf('x³-3x').length, 5);
    expect(const Graph(left: -1, right: 1).pointsOf('tan(2x)'), [near(0, 0)]);
  });

  test('sagt, was an einer Eingabe nicht stimmt', () {
    for (final good in ['x²', 'f(x) = sin(x)', 'y=1/x', 'ln(x)', '√(x-20)']) {
      expect(Graph.problemOf(good), isNull, reason: good);
    }
    for (final bad in ['', '2+', 'x)', 'quatsch(x)', 'x' * 200]) {
      expect(Graph.problemOf(bad), isNotNull, reason: bad);
    }
  });

  test('das Bild ist immer gültig und an Polen unterbrochen', () {
    for (final f in ['1/x', 'tan(x)', 'x²', '5', 'ln(x)', '<script>', 'e^x']) {
      final graph = Graph(functions: [f], marks: true);
      final svg = _svg(graph);
      expect(() => XmlDocument.parse(svg), returnsNormally, reason: f);
      expect(svg, isNot(contains('NaN')));
      expect(svg, isNot(contains('<script')));
    }
    // One piece on each side of the pole.
    final path = RegExp('d="([^"]*)" fill="none" stroke="#8fb0ff"')
        .firstMatch(_svg(const Graph(functions: ['1/x'])))![1]!;
    expect('M'.allMatches(path).length, 2);
  });

  test('gespeicherte Werte werden geprüft', () {
    const graph = Graph(functions: ['x', 'x²'], bottom: -1, top: 2);
    expect(Graph.fromJson(graph.toJson())!.toJson(), graph.toJson());
    for (final junk in [
      null,
      7,
      {},
      {'f': <String>[], 'l': 0, 'r': 1},
      {
        'f': ['x'],
        'l': 2,
        'r': 1,
      },
      {
        'f': ['x'],
        'l': double.nan,
        'r': 1,
      },
      {
        'f': [7],
        'l': 0,
        'r': 1,
      },
    ]) {
      expect(Graph.fromJson(junk), isNull, reason: '$junk');
    }
  });

  testWidgets('das Fenster zeichnet mit und sagt, was fehlt', (tester) async {
    tester.view
      ..physicalSize = const Size(1000, 1000)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Graph? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showDialog<Graph>(
              context: context,
              builder: (_) => const GraphDialog(start: Graph()),
            ),
            child: const Text('auf'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('auf'));
    await tester.pump(const Duration(seconds: 1));
    final done = find.widgetWithText(FilledButton, 'Auf das Blatt legen');
    expect(tester.widget<FilledButton>(done).onPressed, isNull);
    await tester.enterText(find.byType(TextField).first, 'x²-');
    await tester.pump(const Duration(seconds: 1));
    expect(tester.widget<FilledButton>(done).onPressed, isNull);
    await tester.enterText(find.byType(TextField).first, 'x²-1');
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(done);
    await tester.pump(const Duration(seconds: 1));
    expect(result?.functions, ['x²-1']);
    expect(tester.takeException(), isNull);
    if (Platform.environment['BILDER'] case final folder?) {
      await tester.runAsync(() async {
        for (final (name, graph) in [
          ('a', const Graph(functions: ['x²-4', 'sin(x)'], marks: true)),
          ('b', const Graph(functions: ['1/x', 'tan(x)'])),
        ]) {
          await File('$folder/graph_$name.png').writeAsBytes(
            await renderSvg(
              _svg(graph).replaceFirst(
                '><',
                '><rect width="560" height="400" fill="#1f2126"/><',
              ),
              1000,
            ),
          );
        }
      });
    }
  });
}

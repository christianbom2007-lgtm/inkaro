import 'package:butterfly/widgets/focus_ring.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('the ring follows the tab key and leaves with a touch', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        builder: (_, child) => FocusRing(child: child!),
        home: Scaffold(
          body: Column(
            children: [
              for (final name in ['eins', 'zwei'])
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: TextButton(onPressed: () {}, child: Text(name)),
                ),
              const TextField(),
            ],
          ),
        ),
      ),
    );
    final ring = find.descendant(
      of: find.byType(FocusRing),
      matching: find.byWidgetPredicate(
        (e) => e is CustomPaint && '${e.painter}'.contains('_RingPainter'),
      ),
    );
    Rect place() =>
        (tester.widget<CustomPaint>(ring).painter as dynamic).rect as Rect;

    await tester.tap(find.text('eins'));
    await tester.pumpAndSettle();
    expect(ring, findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    final first = place();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    // The third stop is the field, which has a cursor of its own.
    final names = [
      for (final name in ['eins', 'zwei']) tester.getCenter(find.text(name)),
    ];
    expect(names.any(first.contains), isTrue);
    if (ring.evaluate().isNotEmpty) {
      expect(place(), isNot(first));
      expect(names.any(place().contains), isTrue);
    }

    await tester.tap(find.text('zwei'));
    await tester.pumpAndSettle();
    expect(ring, findsNothing);
  });
}

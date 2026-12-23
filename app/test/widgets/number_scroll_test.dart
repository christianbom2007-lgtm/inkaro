import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_leap/widgets.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('das Mausrad rollt über Zahlen hinweg', (tester) async {
    var value = 5.0;
    final scroll = ScrollController();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => ListView(
              controller: scroll,
              children: [
                NumberInput(
                  value: value,
                  min: 0,
                  max: 10,
                  onChanged: (v) => setState(() => value = v),
                ),
                const SizedBox(height: 3000),
              ],
            ),
          ),
        ),
      ),
    );
    final mouse = TestPointer(1, PointerDeviceKind.mouse);
    final at = tester.getCenter(find.byType(TextField));
    await tester.sendEventToBinding(mouse.hover(at));
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, 20)));
    await tester.pumpAndSettle();
    expect(value, 5);
    expect(scroll.offset, 20);

    // In use, the wheel changes it.
    await tester.showKeyboard(find.byType(TextField));
    await tester.pumpAndSettle();
    await tester.sendEventToBinding(
      mouse.hover(tester.getCenter(find.byType(TextField))),
    );
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, -20)));
    await tester.pumpAndSettle();
    expect(value, greaterThan(5));
  });
}

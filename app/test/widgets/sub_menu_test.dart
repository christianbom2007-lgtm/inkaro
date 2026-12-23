import 'package:butterfly/widgets/feel.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'ein Klick lässt das Untermenü offen, das die Maus geöffnet hat',
    (tester) async {
      var chosen = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MenuAnchor(
              menuChildren: [
                SubMenu(
                  menuChildren: [
                    MenuItemButton(
                      onPressed: () => chosen++,
                      child: const Text('Ebenen'),
                    ),
                  ],
                  child: const Text('Ansicht'),
                ),
              ],
              builder: (context, controller, _) => TextButton(
                onPressed: controller.open,
                child: const Text('Menü'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Menü'));
      await tester.pumpAndSettle();
      // By finger it opens and closes.
      await tester.tap(find.text('Ansicht'));
      await tester.pumpAndSettle();
      expect(find.text('Ebenen'), findsOneWidget);
      await tester.tap(find.text('Ansicht'));
      await tester.pumpAndSettle();
      expect(find.text('Ebenen'), findsNothing);

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(tester.getCenter(find.text('Ansicht')));
      await tester.pumpAndSettle();
      expect(find.text('Ebenen'), findsOneWidget);
      await mouse.down(tester.getCenter(find.text('Ansicht')));
      await mouse.up();
      await tester.pumpAndSettle();
      expect(find.text('Ebenen'), findsOneWidget);
      await tester.tap(find.text('Ebenen'));
      await tester.pumpAndSettle();
      expect(chosen, 1);
      expect(find.text('Ansicht'), findsNothing);
      await mouse.removePointer();
    },
  );
}

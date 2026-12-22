import 'package:butterfly/views/calculator.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('rechnet mit Tasten und Tastatur und lässt sich ziehen', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    calculatorOpen.value = true;
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: CalculatorLayer())),
    );
    await tester.pumpAndSettle();

    for (final key in ['1', '÷', '3', '+', '1', '÷', '6']) {
      await tester.tap(find.widgetWithText(InkWell, key));
    }
    await tester.tap(find.text('a/b'));
    await tester.pump();
    expect(find.text('= 1/2'), findsOneWidget);
    await tester.tap(find.widgetWithText(InkWell, '='));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    expect(find.text('1÷3+1÷6'), findsOneWidget);

    // Goes on with the result.
    await tester.tap(find.widgetWithText(InkWell, '×'));
    await tester.enterText(find.byType(TextField), 'Ans×4');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    expect(find.text('= 2'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '1÷0');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Durch 0 lässt sich nicht teilen'), findsOneWidget);

    final before = tester.getTopLeft(find.byType(Calculator));
    await tester.drag(find.text('Taschenrechner'), const Offset(-200, 60));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byType(Calculator)).dx, lessThan(before.dx));

    await tester.tap(find.byTooltip('Taschenrechner schließen'));
    await tester.pumpAndSettle();
    expect(find.byType(Calculator), findsNothing);
  });
}

import 'dart:ui' show PointerDeviceKind;

import 'package:butterfly/views/calculator_tools.dart';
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

  testWidgets('jede Taste schreibt weiter statt zu ersetzen', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    calculatorOpen.value = true;
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: CalculatorLayer())),
    );
    await tester.pumpAndSettle();
    for (final key in ['AC', 'sin', '3', '0', ')']) {
      await tester.tap(
        find.widgetWithText(InkWell, key),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
    }
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller!.text, 'sin(30)');
    calculatorOpen.value = false;
    await tester.pumpAndSettle();
  }, variant: TargetPlatformVariant.all());

  for (final width in const [380.0, 1200.0]) {
    testWidgets('alle Funktionen bei $width', (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      calculatorOpen.value = true;
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: CalculatorLayer())),
      );
      await tester.pumpAndSettle();
      expect(find.byType(ChoiceChip), findsNothing);
      await tester.tap(find.byTooltip('Alle Funktionen'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.enterText(find.byType(TextField), 'Σ(x;1;10)');
      await tester.pump();
      expect(find.text('= 55'), findsOneWidget);
      await tester.ensureVisible(find.text('A'));
      await tester.longPress(find.text('A'));
      await tester.enterText(find.byType(TextField), '2A');
      await tester.pump();
      expect(find.text('= 110'), findsOneWidget);

      Future<void> open(CalculatorMode mode) async {
        final chip = find.widgetWithText(ChoiceChip, mode.title).first;
        await tester.ensureVisible(chip);
        await tester.pumpAndSettle();
        await tester.tap(chip);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: mode.title);
      }

      for (final mode in CalculatorMode.values) {
        await open(mode);
      }
      await open(.equation);
      await tester.tap(find.text('Gleichungssystem'));
      await tester.pumpAndSettle();
      final fields = find.byType(TextField);
      for (final (i, text) in const ['1', '1', '5', '1', '-1', '1'].indexed) {
        await tester.enterText(fields.at(i), text);
      }
      await tester.pumpAndSettle();
      expect(find.text('3'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      await tester.tap(find.text('Freie Gleichung'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'x³ = 27');
      await tester.pumpAndSettle();
      expect(find.text('3'), findsOneWidget);

      await open(.constants);
      final light = find.text('Lichtgeschwindigkeit');
      await tester.ensureVisible(light);
      await tester.tap(light);
      await tester.pumpAndSettle();
      expect(find.text('2A299792458'), findsOneWidget);

      await tester.ensureVisible(find.byTooltip('Einfacher Taschenrechner'));
      await tester.tap(find.byTooltip('Einfacher Taschenrechner'));
      await tester.pumpAndSettle();
      expect(find.byType(ChoiceChip), findsNothing);
      await tester.tap(find.byTooltip('Taschenrechner schließen'));
      await tester.pumpAndSettle();
    });
  }
}

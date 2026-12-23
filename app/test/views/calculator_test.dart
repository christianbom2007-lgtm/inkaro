import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'dart:ui' show PointerDeviceKind;

import 'package:butterfly/views/calculator_tools.dart';
import 'package:butterfly/views/calculator.dart';
import 'package:butterfly/widgets/textbook.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Shown like in a textbook, so it is no plain text.
Finder shown(String text) =>
    find.byWidgetPredicate((e) => e is TextbookText && e.text == text);

String typed(WidgetTester tester) =>
    tester.widget<TextField>(find.byType(TextField)).controller!.text;

Future<void> start(WidgetTester tester, {Size size = const Size(1200, 900)}) {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  calculatorOpen.value = true;
  return tester.pumpWidget(
    RepaintBoundary(
      key: _frame,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData.dark(),
        home: const Scaffold(body: CalculatorLayer()),
      ),
    ),
  );
}

final _frame = GlobalKey();

Future<void> picture(WidgetTester tester, String name) async {
  final folder = Platform.environment['BILDER'];
  if (folder == null) return;
  await tester.runAsync(() async {
    final boundary =
        _frame.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 1.5);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$folder/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    if (Platform.environment['BILDER'] == null) return;
    final fonts = jsonDecode(await rootBundle.loadString('FontManifest.json'));
    for (final family in fonts as List) {
      final loader = FontLoader(family['family'] as String);
      for (final font in family['fonts'] as List) {
        loader.addFont(rootBundle.load(font['asset'] as String));
      }
      await loader.load();
    }
  });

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
    await tester.pump();
    expect(shown('=(1)⁄(2)'), findsOneWidget);
    await tester.tap(find.text('S⇔D'));
    await tester.pump();
    expect(shown('=0,5'), findsOneWidget);
    await tester.tap(find.text('S⇔D'));
    await tester.tap(find.widgetWithText(InkWell, '='));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    // The calculation stays above its result.
    expect(typed(tester), '1÷3+1÷6');
    expect(shown('=(1)⁄(2)'), findsOneWidget);

    // Goes on with the result.
    await tester.tap(find.widgetWithText(InkWell, '×'));
    await tester.tap(find.widgetWithText(InkWell, '4'));
    await tester.pump();
    expect(typed(tester), 'Ans×4');
    expect(shown('1÷3+1÷6'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    expect(shown('=2'), findsOneWidget);

    // A number begins something new, also from a real keyboard.
    await tester.enterText(find.byType(TextField), 'Ans×47');
    expect(typed(tester), '7');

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

  testWidgets('Brüche, Wurzeln, SHIFT und Pfeile', (tester) async {
    await start(tester);
    await tester.pumpAndSettle();
    Future<void> press(List<String> keys) async {
      for (final key in keys) {
        final tooltip = const {
          '<': 'Nach links',
          '>': 'Nach rechts',
          'auf': 'Nach oben',
          'ab': 'Nach unten',
          'DEL': 'Zeichen löschen',
          'Bruch': 'Bruch',
        }[key];
        await tester.tap(
          tooltip == null
              ? find.widgetWithText(InkWell, key).first
              : find.byTooltip(tooltip),
        );
        await tester.pump();
      }
    }

    await picture(tester, 'rechner_leer');
    await press(['AC', '1', 'Bruch', '2', '>', '+', '√', '2', '>', '=']);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    expect(typed(tester), '(1)⁄(2)+√(2)');
    expect(shown('=1,914213562'), findsOneWidget);
    await picture(tester, 'rechner_fertig');
    // An arrow opens it again, up and down change the part of the fraction.
    await press(['>', '>', 'ab', '>', 'DEL', '4']);
    expect(typed(tester), '(1)⁄(4)+√(2)');
    await press(['auf', '0']);
    expect(typed(tester), '(10)⁄(4)+√(2)');

    // SHIFT is for one key only.
    await press(['AC', '8', 'SHIFT', 'x³', '3']);
    expect(typed(tester), '8³3');
    await press(['AC', 'SHIFT', 'ʸ√', '3', '>', '2', '7']);
    expect(typed(tester), 'ʸ√(3;27)');
    await picture(tester, 'rechner_wurzel');
    expect(shown('=3'), findsOneWidget);
    await press(['AC', 'auf']);
    expect(typed(tester), '(1)⁄(2)+√(2)');
    await press(['AC']);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(Calculator), findsNothing);
  });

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
      expect(shown('=55'), findsOneWidget);
      await tester.ensureVisible(find.text('A'));
      await tester.longPress(find.text('A'));
      await tester.enterText(find.byType(TextField), '2A');
      await tester.pump();
      expect(shown('=110'), findsOneWidget);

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

import 'package:butterfly/theme.dart';
import 'package:butterfly/widgets/feel.dart';
import 'package:butterfly/widgets/motion.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<void> show(WidgetTester tester, Widget child, {bool still = false}) =>
      tester.pumpWidget(
        MaterialApp(
          theme: getThemeData('', true),
          builder: (context, page) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: still),
            child: TapOrigin(child: page!),
          ),
          home: Scaffold(
            body: Align(alignment: Alignment.bottomRight, child: child),
          ),
        ),
      );

  Widget opener() => Builder(
    builder: (context) => TextButton(
      onPressed: () => openDialog<void>(
        context: context,
        builder: (_) => const Dialog(
          child: SizedBox(width: 300, height: 200, child: Text('Fenster')),
        ),
      ),
      child: const Text('los'),
    ),
  );

  testWidgets('ein Fenster wächst aus dem Knopf und lässt sich unterbrechen', (
    tester,
  ) async {
    await show(tester, opener());
    await tester.tap(find.text('los'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    final early = tester.getCenter(find.byType(Dialog));
    // Closed again while it still grows.
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    await tester.tap(find.text('los'));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(Dialog)).center.dx, closeTo(400, 1));
    expect(early.dx, greaterThan(400));
    expect(early.dy, greaterThan(300));
  });

  testWidgets('mit weniger Bewegung steht das Fenster sofort', (tester) async {
    await show(tester, opener(), still: true);
    await tester.tap(find.text('los'));
    await tester.pump();
    await tester.pump();
    final now = tester.getRect(find.text('Fenster'));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.getRect(find.text('Fenster')), now);
  });

  testWidgets('kurzes Laden zeigt keinen Ring', (tester) async {
    await show(tester, const Loading());
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('ein grauer Knopf sagt, was fehlt', (tester) async {
    var pressed = 0;
    await show(
      tester,
      SaysWhy(
        reason: 'Wähle zuerst ein Papier',
        child: FilledButton(onPressed: null, child: const Text('Weiter')),
      ),
    );
    await tester.tap(find.text('Weiter'), warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Wähle zuerst ein Papier'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 1));
    await show(
      tester,
      SaysWhy(
        reason: null,
        child: FilledButton(
          onPressed: () => pressed++,
          child: const Text('Weiter'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Weiter'));
    expect(pressed, 1);
    await tester.pumpAndSettle();
  });

  testWidgets('ein grauer Knopf lässt sich noch halten', (tester) async {
    var held = 0;
    await show(
      tester,
      SaysWhy(
        reason: 'Nichts da',
        onLongPress: () => held++,
        child: IconButton(icon: const Icon(Icons.undo), onPressed: () {}),
      ),
    );
    await tester.longPress(find.byIcon(Icons.undo), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(held, 1);
  });

  testWidgets('Kopieren zeigt einen Haken und geht zurück', (tester) async {
    var copies = 0;
    await show(
      tester,
      CopyButton(icon: const Icon(Icons.copy), onCopy: () => copies++),
    );
    await tester.tap(find.byType(IconButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(copies, 1);
    expect(find.byKey(const ValueKey('kopiert')), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('kopiert')), findsNothing);
  });

  for (final still in [false, true]) {
    testWidgets('der Abschluss geht von selbst weg, ruhig: $still', (
      tester,
    ) async {
      await show(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => celebrate(context, 'Gesichert'),
            child: const Text('los'),
          ),
        ),
        still: still,
      );
      await tester.tap(find.text('los'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));
      expect(find.text('Gesichert'), findsOneWidget);
      // It never stands in the way.
      await tester.tap(find.text('los'));
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.text('Gesichert'), findsNothing);
    });
  }

  testWidgets('jeder Knopf gibt nach', (tester) async {
    await show(
      tester,
      IconButton(onPressed: () {}, icon: const Icon(Icons.add)),
    );
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(IconButton)),
    );
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump(const Duration(milliseconds: 150));
    expect(
      tester.widget<AnimatedScale>(find.byType(AnimatedScale).last).scale,
      lessThan(1),
    );
    await gesture.up();
    await tester.pumpAndSettle();
    expect(
      tester.widget<AnimatedScale>(find.byType(AnimatedScale).last).scale,
      1,
    );
  });
}

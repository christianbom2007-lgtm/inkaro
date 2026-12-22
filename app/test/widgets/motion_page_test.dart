import 'package:butterfly/widgets/motion.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _app({bool still = false}) => MaterialApp(
  theme: ThemeData(
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {TargetPlatform.android: GrowTransitionsBuilder()},
    ),
  ),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: still),
    child: TapOrigin(child: child!),
  ),
  home: Builder(
    builder: (context) => Align(
      alignment: Alignment.bottomRight,
      child: Press(
        child: TextButton(
          onPressed: () => Navigator.of(
            context,
          ).push(MaterialPageRoute<void>(builder: (_) => const Text('Seite'))),
          child: const Text('Auf'),
        ),
      ),
    ),
  ),
);

double _scale(WidgetTester tester) =>
    tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale;

void main() {
  testWidgets('a page grows out of the tapped place', (tester) async {
    await tester.pumpWidget(_app());
    await tester.tap(find.text('Auf'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    final grow = tester.widget<ScaleTransition>(
      find
          .ancestor(
            of: find.text('Seite'),
            matching: find.byType(ScaleTransition),
          )
          .first,
    );
    expect(grow.scale.value, inExclusiveRange(.86, 1));
    final at = grow.alignment;
    expect(at.x, greaterThan(.7));
    expect(at.y, greaterThan(.7));
    await tester.pumpAndSettle();
    expect(find.text('Seite'), findsOneWidget);
  });

  testWidgets('a page is there at once with less motion', (tester) async {
    await tester.pumpWidget(_app(still: true));
    await tester.tap(find.text('Auf'));
    await tester.pump();
    expect(
      find.ancestor(
        of: find.text('Seite'),
        matching: find.byType(ScaleTransition),
      ),
      findsNothing,
    );
    await tester.pumpAndSettle();
  });

  testWidgets('a button gives way and springs back', (tester) async {
    await tester.pumpWidget(_app());
    final finger = await tester.startGesture(
      tester.getCenter(find.text('Auf')),
    );
    await tester.pump();
    expect(_scale(tester), lessThan(1));
    await finger.cancel();
    await tester.pump();
    expect(_scale(tester), 1);
    await tester.pumpAndSettle();
  });

  testWidgets('late entries of a list do not wait', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Column(
          children: [
            Appear(index: 2, child: Text('früh')),
            Appear(index: 40, child: Text('spät')),
          ],
        ),
      ),
    );
    Finder fade(String text) => find.descendant(
      of: find.byWidgetPredicate((w) => w is Appear),
      matching: find.ancestor(
        of: find.text(text),
        matching: find.byType(FadeTransition),
      ),
    );
    expect(fade('früh'), findsOneWidget);
    expect(fade('spät'), findsNothing);
    await tester.pumpAndSettle();
    expect(tester.widget<FadeTransition>(fade('früh')).opacity.value, 1);
  });

  testWidgets('an error shakes once and then rests', (tester) async {
    Widget shake(String? error) => MaterialApp(
      home: Shake(trigger: error, child: const Text('Zeile')),
    );
    await tester.pumpWidget(shake(null));
    final rest = tester.getTopLeft(find.text('Zeile'));
    await tester.pumpWidget(shake('Fehler'));
    await tester.pump(const Duration(milliseconds: 30));
    expect(tester.getTopLeft(find.text('Zeile')), isNot(rest));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('Zeile')).dx, closeTo(rest.dx, .01));
  });
}

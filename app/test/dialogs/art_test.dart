import 'package:butterfly/dialogs/art.dart';
import 'package:butterfly/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_leap/material_leap.dart';
import 'package:material_ui/material_ui.dart';

Future<void> open(
  WidgetTester tester,
  Size size,
  Future<void> Function(BuildContext context) show,
) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: getThemeData('', true),
      localizationsDelegates: const [LeapLocalizations.delegate],
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => show(context),
            child: const Text('Los'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Los'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('passende Farben: wählen und in die Leiste', (tester) async {
    Color? chosen;
    final taken = <List<Color>>[];
    for (final size in const [Size(1280, 800), Size(400, 700)]) {
      await open(tester, size, (context) async {
        chosen = await showMatchingColors(
          context,
          const Color(0xFF2F6BFF),
          toBar: taken.add,
        );
      });
      expect(tester.takeException(), isNull);
      expect(find.text('Dreiklang'), findsOneWidget);
      await tester.tap(find.byTooltip('Alle in die Farbleiste').first);
      await tester.pumpAndSettle();
      expect(find.byTooltip('In der Farbleiste'), findsOneWidget);
      await tester.tap(find.byType(ColorButton).at(1));
      await tester.pumpAndSettle();
      expect(find.text('Dreiklang'), findsNothing);
    }
    expect(taken, hasLength(2));
    expect(taken.first, hasLength(2));
    expect(chosen, taken.first.last);
  });
}

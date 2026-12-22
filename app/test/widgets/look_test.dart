import 'package:butterfly/theme.dart';
import 'package:butterfly/widgets/look.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

double contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return x > y ? (x + .05) / (y + .05) : (y + .05) / (x + .05);
}

void main() {
  test('jede Hauptfarbe bleibt lesbar und kommt genau so zurück', () {
    for (final color in [
      for (final (_, color) in accents) color,
      Colors.white,
      Colors.black,
      const Color(0xFFFFE600),
    ]) {
      expect(
        accentOfDesign(designOfAccent(color)).toARGB32(),
        color.toARGB32(),
      );
      for (final dark in [false, true]) {
        final colors = getThemeData(designOfAccent(color), dark).colorScheme;
        expect(
          contrast(colors.primaryContainer, colors.onPrimaryContainer),
          greaterThan(2.9),
          reason: '$color $dark',
        );
        expect(
          contrast(colors.primary, colors.onPrimary),
          greaterThan(4),
          reason: '$color $dark',
        );
        expect(
          contrast(colors.surface, colors.onSurface),
          greaterThan(7),
          reason: '$color $dark',
        );
      }
    }
    // Designs that come from Butterfly keep working.
    expect(accentOfDesign('Classic'), isNot(inkaroBlue));
    expect(accentOfDesign('#kaputt'), isA<Color>());
  });

  testWidgets('Logo und Leisten folgen der Wahl', (tester) async {
    var pressed = 0;
    Widget app(Color accent, bool glass) => MaterialApp(
      home: Look(
        accent: accent,
        glass: glass,
        child: GlassGround(
          child: Column(
            children: [
              const AppLogo(size: 40),
              GlassCard(
                child: TextButton(
                  onPressed: () => pressed++,
                  child: const Text('Knopf'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpWidget(app(inkaroBlue, false));
    expect(find.byType(SvgPicture), findsNothing);
    expect(find.byType(BackdropFilter), findsNothing);
    final size = tester.getSize(find.byType(GlassCard));
    await tester.pumpWidget(app(const Color(0xFF2E8B57), true));
    await tester.pumpAndSettle();
    expect(find.byType(SvgPicture), findsOneWidget);
    expect(find.byType(BackdropFilter), findsOneWidget);
    expect(tester.getSize(find.byType(GlassCard)), size);
    await tester.tap(find.text('Knopf'));
    expect(pressed, 1);
    expect(tester.takeException(), isNull);
  });
}

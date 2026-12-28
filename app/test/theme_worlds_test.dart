import 'dart:math';

import 'package:butterfly/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

double _contrast(Color a, Color b) {
  final x = a.computeLuminance() + .05, y = b.computeLuminance() + .05;
  return max(x, y) / min(x, y);
}

void main() {
  test('jede Farbwelt ist eine eigene', () {
    expect(ColorWorld.values.map((e) => e.main).toSet(), hasLength(60));
    expect(ColorWorld.values.map((e) => e.label).toSet(), hasLength(60));
  });

  test('Überrasch mich bleibt immer lesbar', () {
    for (var seed = 0; seed < 300; seed++) {
      final trio = Trio.surprise(Random(seed));
      expect(trio.isReadable, isTrue);
      expect(Trio.of(trio.design)?.main, isNotNull);
    }
  });

  test('jeder Monat hat eine Farbwelt', () {
    expect({
      for (var month = 1; month <= 12; month++)
        ColorWorld.ofSeason(DateTime(2026, month)),
    }, hasLength(4));
  });

  test('in jeder Farbwelt bleibt alles lesbar, hell und dunkel', () {
    for (final world in ColorWorld.values) {
      expect(ColorWorld.of(world.design), world);
      expect(accentOfDesign(world.design), world.main);
      for (final dark in [true, false]) {
        final theme = getThemeData(world.design, dark);
        final colors = theme.colorScheme;
        final name = '${world.label} ${dark ? 'dunkel' : 'hell'}';
        for (final (text, ground) in [
          (colors.onSurface, colors.surface),
          (colors.onSurface, colors.surfaceContainerHigh),
          (colors.onSurfaceVariant, colors.surface),
          (colors.onSurfaceVariant, colors.surfaceContainerHigh),
          (colors.onPrimary, colors.primary),
          (colors.onPrimaryContainer, colors.primaryContainer),
          (colors.primary, colors.surface),
          (colors.primary, colors.surfaceContainerHigh),
        ]) {
          expect(_contrast(text, ground), greaterThan(4.5), reason: name);
        }
        final button = theme.filledButtonTheme.style!;
        expect(button.backgroundColor!.resolve({}), world.accent);
        expect(
          _contrast(
            button.foregroundColor!.resolve({})!,
            button.backgroundColor!.resolve({})!,
          ),
          greaterThan(4.5),
          reason: name,
        );
      }
    }
    expect(ColorWorld.of(''), isNull);
    expect(ColorWorld.of('#112233'), isNull);
  });
}

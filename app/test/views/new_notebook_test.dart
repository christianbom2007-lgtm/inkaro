import 'package:butterfly/dialogs/new_notebook.dart';
import 'package:butterfly/models/cover.dart';
import 'package:butterfly/services/favorites.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final (platform, open) in [
    (TargetPlatform.android, false),
    (TargetPlatform.windows, true),
  ]) {
    testWidgets('the keyboard waits on tablets: $platform', (tester) async {
      SharedPreferences.setMockInitialValues({});
      debugDefaultTargetPlatformOverride = platform;
      try {
        await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: NewNotebookDialog())),
        );
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.testTextInput.isVisible, open);
        await tester.tap(find.byType(TextField).first);
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.testTextInput.isVisible, isTrue);
        // The first letter replaces the suggested name.
        final field = tester.widget<TextField>(find.byType(TextField).first);
        if (!open) {
          expect(
            field.controller!.selection.textInside(field.controller!.text),
            'Neues Notizbuch',
          );
        }
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }

  testWidgets('eigene Farben sind gleich ausgewählt', (tester) async {
    SharedPreferences.setMockInitialValues({});
    addTearDown(() => Favorites.current.value = const Favorites());
    CoverPalette? chosen;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PaletteChips(
            selected: CoverPalette.inkaro,
            onSelected: (e) => chosen = e,
          ),
        ),
      ),
    );
    await tester.tap(find.text('Eigene Farben'));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Farben mischen'));
    await tester.enterText(find.byType(TextField), 'Meine');
    await tester.tap(find.text('Farben speichern'));
    await tester.pump(const Duration(seconds: 1));
    expect(chosen?.name, 'Meine');
    expect(chosen?.ground, isNot(CoverPalette.inkaro.ground));
    expect(find.text('Meine'), findsOneWidget);
    await tester.tap(find.byTooltip('Farben ändern'));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Löschen'));
    await tester.pump(const Duration(seconds: 1));
    expect(chosen, CoverPalette.inkaro);
    expect(find.text('Meine'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

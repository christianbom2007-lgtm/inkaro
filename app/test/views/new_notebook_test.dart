import 'package:butterfly/dialogs/new_notebook.dart';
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
}

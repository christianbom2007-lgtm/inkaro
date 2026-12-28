import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/settings/home.dart';
import 'package:butterfly/src/generated/i18n/app_localizations.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_leap/material_leap.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('die Suche behält den Cursor und findet auch Verborgenes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final cubit = SettingsCubit(await SharedPreferences.getInstance());
    expect(cubit.state.showsEverything, isFalse);
    await tester.pumpWidget(
      BlocProvider.value(
        value: cubit,
        child: const MaterialApp(
          locale: Locale('de'),
          localizationsDelegates: [
            ...AppLocalizations.localizationsDelegates,
            LeapLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Material(child: SettingsPage(inView: true)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Baukasten'), findsNothing);

    await tester.tap(find.byType(SearchBar));
    await tester.pump();
    // Like a keyboard: letter by letter into whatever has the cursor.
    for (var i = 1; i <= 'Verhalten'.length; i++) {
      expect(tester.testTextInput.hasAnyClients, isTrue);
      tester.testTextInput.updateEditingValue(
        TextEditingValue(
          text: 'Verhalten'.substring(0, i),
          selection: TextSelection.collapsed(offset: i),
        ),
      );
      await tester.pump();
      final field = tester.state<EditableTextState>(
        find.descendant(
          of: find.byType(SearchBar),
          matching: find.byType(EditableText),
        ),
      );
      expect(field.widget.focusNode.hasFocus, isTrue);
      expect(field.textEditingValue.text, hasLength(i));
    }
    await tester.pumpAndSettle();
    expect(find.text('Verhalten'), findsWidgets);
  });
}

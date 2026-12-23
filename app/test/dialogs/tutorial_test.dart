import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/dialogs/tutorial.dart';
import 'package:butterfly/services/page_effects.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final frame = GlobalKey();
  final folder = Platform.environment['BILDER'];

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    if (folder == null) return;
    final fonts = jsonDecode(await rootBundle.loadString('FontManifest.json'));
    for (final family in fonts as List) {
      final loader = FontLoader(family['family'] as String);
      for (final font in family['fonts'] as List) {
        loader.addFont(rootBundle.load(font['asset'] as String));
      }
      await loader.load();
    }
  });

  Future<SettingsCubit> open(
    WidgetTester tester,
    Size size, {
    Brightness brightness = Brightness.dark,
    bool still = false,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final settings = SettingsCubit(await SharedPreferences.getInstance());
    addTearDown(settings.close);
    await tester.pumpWidget(
      BlocProvider.value(
        value: settings,
        child: MaterialApp(
          theme: ThemeData(
            brightness: brightness,
            colorSchemeSeed: const Color(0xFF2F5FD0),
            fontFamily: folder == null ? null : 'Comfortaa',
          ),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: still),
            child: RepaintBoundary(key: frame, child: child),
          ),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showTutorial(context),
                child: const Text('auf'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('auf'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    return settings;
  }

  Future<void> picture(WidgetTester tester, String name) async {
    if (folder == null) return;
    await tester.runAsync(() async {
      final boundary =
          frame.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage();
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$folder/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  }

  for (final (name, size, brightness) in const [
    ('breit', Size(1100, 700), Brightness.dark),
    ('hell', Size(1100, 700), Brightness.light),
    ('schmal', Size(420, 800), Brightness.dark),
  ]) {
    testWidgets('jedes Kapitel lässt sich ansehen, $name', (tester) async {
      final settings = await open(tester, size, brightness: brightness);
      for (var i = 0; i < TutorialDialog.chapters; i++) {
        // Through the whole scene, so that no moment of it can fail.
        for (var part = 0; part < 12; part++) {
          await tester.pump(const Duration(milliseconds: 500));
          if (name == 'breit' ? part.isOdd : part == 5) {
            await picture(tester, 'tut_${name}_${i}_${part ~/ 2}');
          }
        }
        expect(tester.takeException(), isNull, reason: 'Kapitel $i');
        if (i < TutorialDialog.chapters - 1) {
          await tester.tap(find.text('Weiter'));
          await tester.pump();
        }
      }
      expect(PageEffect.areOn(settings.state), isTrue);
      await tester.ensureVisible(find.byType(Switch));
      await tester.tap(find.byType(Switch));
      await tester.pump(const Duration(milliseconds: 400));
      expect(PageEffect.areOn(settings.state), isFalse);
      await tester.tap(find.text('Fertig'));
      await tester.pumpAndSettle();
      expect(find.byType(TutorialDialog), findsNothing);
    });
  }

  testWidgets('Tasten blättern, und ohne Bewegung steht alles still', (
    tester,
  ) async {
    await open(tester, const Size(1100, 700), still: true);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(find.text('Verschrieben? Durchkritzeln.'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(find.text('Schreiben und blättern'), findsOneWidget);
    await tester.tap(find.text('Beenden'));
    await tester.pumpAndSettle();
    expect(find.byType(TutorialDialog), findsNothing);
  });
}

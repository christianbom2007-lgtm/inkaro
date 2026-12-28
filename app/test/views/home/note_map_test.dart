import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:butterfly/dialogs/tags.dart';
import 'package:butterfly/models/cover.dart';
import 'package:butterfly/services/note_map.dart';
import 'package:butterfly/views/home/note_map.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final frame = GlobalKey();

  /// Only when asked for, to look at it: BILDER=folder
  Future<void> picture(WidgetTester tester, String name) async {
    final folder = Platform.environment['BILDER'];
    if (folder == null) return;
    await tester.runAsync(() async {
      final boundary =
          frame.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$folder/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  }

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

  Future<void> show(
    WidgetTester tester,
    Widget child, [
    Size size = const Size(1280, 800),
  ]) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF2F5FD0),
            brightness: Brightness.dark,
          ),
          fontFamily: Platform.environment['BILDER'] == null
              ? null
              : 'Comfortaa',
        ),
        builder: (_, child) => RepaintBoundary(key: frame, child: child),
        home: Scaffold(body: child),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('names stay readable and apart in a wide sky', (tester) async {
    final stars = [
      for (var i = 0; i < 14; i++) NoteStar(path: '/Fach $i.bfly', pages: 3),
    ];
    String? opened;
    await show(
      tester,
      NoteMap(stars: Future.value(stars), onOpen: (path) => opened = path),
    );
    final names = [
      for (var i = 0; i < 14; i++) tester.getRect(find.text('Fach $i')),
    ];
    for (final (index, name) in names.indexed) {
      expect(name.height, greaterThan(11));
      for (final other in names.skip(index + 1)) {
        expect(name.overlaps(other), isFalse);
      }
    }
    // Also next to the name, where only the enlarged part reaches. The first
    // tap shows the preview, the second one opens the note.
    await tester.tapAt(names[3].centerLeft - const Offset(8, 0));
    await tester.pumpAndSettle();
    expect(opened, isNull);
    expect(find.text('Öffnen'), findsOneWidget);
    await tester.tapAt(names[3].centerLeft - const Offset(8, 0));
    expect(opened, '/Fach 3.bfly');
  });

  List<NoteStar> subject() {
    final now = DateTime.now();
    NoteStar note(
      String path,
      int pages,
      int age, {
      List<String> links = const [],
      List<String> bonds = const [],
      List<String> tags = const [],
      Set<String> words = const {},
    }) => NoteStar(
      path: '$path.bfly',
      pages: pages,
      created: now.subtract(Duration(days: age)),
      links: [for (final link in links) '$link.bfly'],
      bonds: [for (final bond in bonds) '$bond.bfly'],
      tags: tags,
      ownTags: tags.length,
      words: words,
    );
    return [
      note('Mathe/Analysis', 42, 90, tags: ['klausur', 'semester1']),
      note('Mathe/Statistik', 18, 60, links: ['Mathe/Analysis']),
      note('Mathe/Übungen', 9, 50, links: ['Mathe/Analysis']),
      note(
        'Informatik/Datenbanken',
        80,
        80,
        tags: ['klausur'],
        words: {'normalform', 'schlüssel', 'relation'},
      ),
      note(
        'Informatik/SQL',
        12,
        30,
        links: ['Informatik/Datenbanken'],
        words: {'relation', 'abfrage', 'verbund'},
      ),
      note('Informatik/Projekt/Plan', 4, 20, bonds: ['Informatik/SQL']),
      note(
        'Informatik/Projekt/Auswertung',
        6,
        10,
        words: {'statistik', 'mittelwert', 'relation'},
      ),
      note('BWL/Marketing', 25, 70, tags: ['semester1']),
      note('BWL/Kostenrechnung', 31, 40, links: ['BWL/Marketing']),
      note('Ideen', 2, 5),
    ];
  }

  testWidgets('Vorschau, Vorschläge, Schlagwörter und Zeitreise', (
    tester,
  ) async {
    final cover = await tester.runAsync(
      () => const Cover(CoverDesign.database, CoverPalette.inkaro).toImage(),
    );
    final calls = <(String, String, bool)>[], refused = <String>[];
    await show(
      tester,
      NoteMap(
        stars: Future.value(subject()),
        onOpen: (_) {},
        pictureOf: (_) async => cover,
        onConnect: (from, to, connect) async => calls.add((from, to, connect)),
        onTags: (_) {},
        onRefuse: refused.add,
      ),
    );
    await picture(tester, 'landkarte-galaxien');

    await tester.tap(find.text('Datenbanken'));
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Verbunden mit'), findsOneWidget);
    expect(find.textContaining('80 Seiten'), findsOneWidget);
    // What stands on a page as a link can only be erased there.
    expect(find.byTooltip('Verbindung lösen'), findsNothing);
    await picture(tester, 'landkarte-vorschau');
    await tester.tap(find.widgetWithText(InputChip, 'SQL'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Verbindung lösen'));
    expect(calls.removeLast(), (
      'Informatik/SQL.bfly',
      'Informatik/Projekt/Plan.bfly',
      false,
    ));
    await tester.tap(find.byTooltip('Vorschau schließen'));
    await tester.pumpAndSettle();

    await tester.tap(find.textContaining('Vorschl'));
    await tester.pumpAndSettle();
    await picture(tester, 'landkarte-vorschlaege');
    expect(find.text('„Statistik“ kommt in „Auswertung“ vor'), findsOneWidget);
    await tester.tap(find.text('Verbinden').first);
    expect(calls.removeLast().$3, isTrue);
    await tester.tap(find.text('Passt nicht').first);
    expect(refused, hasLength(1));
    await tester.tap(find.textContaining('Vorschl'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('#klausur'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('#klausur'));

    await tester.tap(find.text('Zeitreise'));
    await tester.pumpAndSettle();
    expect(find.textContaining('10 Notizen'), findsOneWidget);
    tester.widget<Slider>(find.byType(Slider)).onChanged!(.5);
    await tester.pumpAndSettle();
    expect(find.text('Ideen'), findsNothing);
    expect(find.text('Analysis'), findsOneWidget);
    await picture(tester, 'landkarte-zeitreise');
    await tester.tap(find.byTooltip('Abspielen'));
    await tester.pumpAndSettle();
    expect(find.text('Ideen'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('halten und ziehen verbindet zwei Notizen', (tester) async {
    final calls = <(String, String, bool)>[];
    await show(
      tester,
      NoteMap(
        stars: Future.value(subject()),
        onOpen: (_) {},
        onConnect: (from, to, connect) async => calls.add((from, to, connect)),
      ),
    );
    final from = tester.getCenter(find.text('Ideen')) - const Offset(0, 30);
    final to = tester.getCenter(find.text('Marketing')) - const Offset(0, 30);
    final finger = await tester.startGesture(from);
    await tester.pump(const Duration(milliseconds: 700));
    await finger.moveTo(Offset.lerp(from, to, .5)!);
    await tester.pump();
    await finger.moveTo(to);
    await tester.pump(const Duration(milliseconds: 300));
    await picture(tester, 'landkarte-ziehen');
    await finger.up();
    await tester.pumpAndSettle();
    expect(calls, [('Ideen.bfly', 'BWL/Marketing.bfly', true)]);
    // Into the empty sky it leads nowhere.
    final other = await tester.startGesture(from);
    await tester.pump(const Duration(milliseconds: 700));
    await other.moveTo(const Offset(4, 400));
    await other.up();
    await tester.pumpAndSettle();
    expect(calls, hasLength(1));
  });

  testWidgets('auf einem Handy passt die Vorschau auf den Bildschirm', (
    tester,
  ) async {
    await show(
      tester,
      NoteMap(
        stars: Future.value(subject()),
        onOpen: (_) {},
        onConnect: (_, _, _) async {},
      ),
      const Size(390, 700),
    );
    await tester.tap(find.text('Datenbanken'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.text('Öffnen'), findsOneWidget);
    await picture(tester, 'landkarte-handy');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Schlagwörter lassen sich tippen, übernehmen und entfernen', (
    tester,
  ) async {
    Object? result;
    await show(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () async => result = await showTagsDialog(
            context,
            name: 'Datenbanken',
            own: ['klausur', 'alt'],
            typed: ['sql'],
            known: ['klausur', 'semester1', 'projekt', 'sql'],
          ),
          child: const Text('los'),
        ),
      ),
    );
    await tester.tap(find.text('los'));
    await tester.pumpAndSettle();
    await picture(tester, 'schlagwoerter');
    await tester.enterText(find.byType(TextField), 'Sommer 27');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('#Sommer-27'), findsOneWidget);
    await tester.tap(find.widgetWithText(ActionChip, '#semester1'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.widgetWithText(InputChip, '#alt'),
        matching: find.byTooltip('Entfernen'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '#noch, 2027');
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(result, ['klausur', 'Sommer-27', 'semester1', 'noch']);
  });
}

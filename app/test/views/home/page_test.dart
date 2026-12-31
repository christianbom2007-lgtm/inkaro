import 'dart:async';

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:butterfly/api/file_system.dart';
import 'package:butterfly/models/cover.dart';
import 'package:butterfly/models/paper.dart';
import 'package:butterfly/services/page_effects.dart';
import 'package:butterfly/views/home/fan.dart';
import 'package:butterfly/views/home/shelf.dart';
import 'package:butterfly/widgets/app_style.dart';
import 'package:butterfly/widgets/look_picker.dart';
import 'package:butterfly/widgets/motion.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/dialogs/tutorial.dart';
import 'package:butterfly/dialogs/welcome.dart';
import 'package:butterfly/services/drive_sync.dart';
import 'package:butterfly/services/favorites.dart';
import 'package:butterfly/services/google_calendar.dart';
import 'package:butterfly/services/google_tasks.dart';
import 'package:butterfly/services/weather.dart';
import 'package:butterfly/services/google_mirror.dart';
import 'package:butterfly/services/other_calendars.dart';
import 'package:butterfly/services/day_log.dart';
import 'package:butterfly/services/own_events.dart';
import 'package:butterfly/services/own_tasks.dart';
import 'package:butterfly/services/pdf_copies.dart';
import 'package:butterfly/services/obsidian_sync.dart';
import 'package:butterfly/src/generated/i18n/app_localizations.dart';
import 'package:butterfly/theme.dart';
import 'package:butterfly/views/home/calendar.dart';
import 'package:butterfly/views/home/day.dart';
import 'package:butterfly/views/home/leaves.dart';
import 'package:butterfly/views/home/notes.dart';
import 'package:butterfly/views/home/page.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keybinder/keybinder.dart';
import 'package:lw_file_system/lw_file_system.dart';
import 'package:material_leap/l10n/leap_localizations.dart';
import 'package:butterfly/widgets/symbol.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart' show Mock;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/file_system.dart';
import '../../helpers/mocks.dart';

/// Lists what it holds, which the usual one does not do for the root.
class _Books extends Mock implements DocumentFileSystem {
  final notes = <String, NoteFile>{};

  @override
  Future<FileSystemEntity<NoteFile>?> getAsset(
    String path, {
    int listLevel = oneListLevel,
    bool readData = true,
    bool forceRemote = false,
    bool absolute = false,
  }) async => path.isEmpty
      ? FileSystemDirectory(
          const AssetLocation(path: '', remote: ''),
          assets: [
            for (final name in notes.keys)
              FileSystemFile(AssetLocation(path: name, remote: '')),
          ],
        )
      : FileSystemFile(
          AssetLocation(path: path, remote: ''),
          data: notes[path],
        );
}

class _FileSystem extends MockButterflyFileSystem {
  final books = _Books();
  _FileSystem({super.settingsCubit});

  @override
  DocumentFileSystem buildDocumentSystem([
    ExternalStorage? storage,
    bool forceRecreate = false,
  ]) => books;
}

void main() {
  final calendars = Directory.systemTemp.createTempSync('kalender');
  tearDownAll(() => calendars.deleteSync(recursive: true));
  final frame = GlobalKey();

  /// Only when asked for, to look at it: BILDER=folder
  Future<void> picture(WidgetTester tester, String name) async {
    final folder = Platform.environment['BILDER'];
    if (folder == null) return;
    await tester.runAsync(() async {
      final boundary =
          frame.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1.5);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$folder/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  }

  const books = {
    'Analysis': (Cover(CoverDesign.curve, CoverPalette.inkaro), 42),
    'Statistik': (Cover(CoverDesign.bell, CoverPalette.inkaro), 12),
    'Ideen': (Cover(CoverDesign.waves, CoverPalette.inkaro), 1),
    'Datenbanken': (Cover(CoverDesign.database, CoverPalette.inkaro), 80),
    'Physik': (Cover(CoverDesign.physics, CoverPalette.inkaro), 25),
    'Recht': (Cover(CoverDesign.law, CoverPalette.inkaro), 5),
    'Netzwerke': (Cover(CoverDesign.network, CoverPalette.inkaro), 18),
  };

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockStreamHandler(
          const EventChannel('inkaro/neigung'),
          MockStreamHandler.inline(onListen: (_, _) {}),
        );
    // Painted here, because the clock of a test would never finish them.
    for (final (cover, _) in books.values) {
      await cover.toImage();
    }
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

  setUp(() {
    WelcomeDialog.changesWindow = false;
    PackageInfo.setMockInitialValues(
      appName: 'Butterfly',
      packageName: 'butterfly',
      version: '2.0.0',
      buildNumber: '1',
      buildSignature: '',
    );
  });

  /// Pictures of paper and covers are drawn outside of the test clock.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<SharedPreferences> openHome(
    WidgetTester tester,
    Size size, {
    Map<String, Object> initialPreferences = const {},
    Map<String, (Cover, int)> books = const {},
    ColorWorld? world,
    bool dark = true,
    Map<String, List<String>> written = const {},
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({
      'inkaro_welcome_done': true,
      ...initialPreferences,
    });
    final prefs = await SharedPreferences.getInstance();
    final settings = SettingsCubit(prefs);
    addTearDown(settings.close);
    final fileSystem = books.isEmpty
        ? MockButterflyFileSystem(settingsCubit: settings)
        : _FileSystem(settingsCubit: settings);

    await tester.runAsync(() async {
      for (final MapEntry(key: name, value: (cover, pages)) in books.entries) {
        var note = NoteData(Archive())
            .setMetadata(FileMetadata(type: NoteFileType.document, name: name))
            .setThumbnail(await cover.toImage());
        final sheet = DocumentPage(
          backgrounds: [Paper.standardDark.toBackground()],
          areas: [Paper.standardDark.toArea('Blatt')],
        );
        for (var i = 1; i < pages; i++) {
          final text = written[name]?.elementAtOrNull(i - 1);
          (note, _) = note.addPage(
            text == null
                ? sheet
                : sheet.copyWith(
                    layers: [
                      DocumentLayer(content: [MarkdownElement(text: text)]),
                    ],
                  ),
            'Seite $i',
          );
        }
        (note, _) = note.addPage(cover.toPage(name), 'Titelblatt', index: 0);
        (fileSystem as _FileSystem).books.notes['/$name.bfly'] = note.toFile();
      }
    });

    await tester.pumpWidget(
      provideFileSystemTestServices(
        fileSystem: fileSystem,
        child: MultiBlocProvider(
          providers: [
            BlocProvider(create: (_) => DriveSync()),
            BlocProvider(create: (_) => ObsidianSync()),
            BlocProvider(create: (_) => OwnTasks()),
            BlocProvider(create: (_) => DayLog(folder: () async => calendars)),
            BlocProvider(
              create: (_) => OwnEvents(folder: () async => calendars),
            ),
            BlocProvider(
              create: (context) => OtherCalendars(
                secrets: context.read<DriveSync>().secrets,
                client: context.read<DriveSync>().client,
                folder: () async => calendars,
              ),
            ),
            BlocProvider(
              create: (context) => GoogleMirror(
                own: context.read<OwnEvents>(),
                secrets: context.read<DriveSync>().secrets,
                client: context.read<DriveSync>().client,
                googleClient: () => context.read<DriveSync>().googleClient,
              ),
            ),
            BlocProvider(
              create: (context) =>
                  Weather(client: context.read<DriveSync>().client),
            ),
            BlocProvider(
              create: (context) => GoogleCalendar(
                secrets: context.read<DriveSync>().secrets,
                client: context.read<DriveSync>().client,
                googleClient: () => context.read<DriveSync>().googleClient,
              ),
            ),
            BlocProvider(
              create: (context) => PdfCopies(context.read<DriveSync>()),
            ),
            BlocProvider(
              create: (context) => GoogleTasks(
                secrets: context.read<DriveSync>().secrets,
                client: context.read<DriveSync>().client,
                googleClient: () => context.read<DriveSync>().googleClient,
              ),
            ),
          ],
          child: MaterialApp(
            theme: world != null
                ? getThemeData(world.design, dark)
                : ThemeData(
                    colorScheme: ColorScheme.fromSeed(
                      seedColor: const Color(0xFF2F5FD0),
                      brightness: Brightness.dark,
                    ),
                    fontFamily: Platform.environment['BILDER'] == null
                        ? null
                        : 'Comfortaa',
                  ),
            builder: (_, child) => RepaintBoundary(key: frame, child: child),
            home: const HomePage(),
            locale: const Locale('en'),
            localizationsDelegates: const [
              ...AppLocalizations.localizationsDelegates,
              LeapLocalizations.delegate,
              KeybinderLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
          ),
        ),
      ),
    );
    await settle(tester);
    return prefs;
  }

  testWidgets('an empty start page has its first step in the middle', (
    tester,
  ) async {
    await openHome(tester, const Size(1280, 800));
    await settle(tester);
    final button = tester.getCenter(find.text('Erstes Notizbuch'));
    expect(button.dy, inInclusiveRange(250, 600));
    await tester.tap(find.text('Erstes Notizbuch'));
    await settle(tester);
    expect(find.text('Anlegen'), findsOneWidget);
  });

  Finder tab(String name) => find.descendant(
    of: find.byType(NavigationBar),
    matching: find.text(name),
  );

  testWidgets('am Handy führt die Leiste unten überall hin', (tester) async {
    await openHome(
      tester,
      const Size(390, 844),
      books: books,
      world: ColorWorld.velvet,
    );
    expect(tab('Notizen'), findsOneWidget);
    expect(find.text('Analysis'), findsWidgets);
    expect(tester.takeException(), isNull);
    await picture(tester, 'handy-notizen');

    await tester.tap(tab('Heute'));
    await settle(tester);
    expect(find.byType(DayView), findsOneWidget);
    expect(tester.takeException(), isNull);
    await picture(tester, 'handy-heute');

    await tester.tap(tab('Lernen'));
    await settle(tester);
    expect(find.text('Noch keine Karteikarten'), findsOneWidget);
    await picture(tester, 'handy-lernen-leer');

    await tester.tap(tab('Mehr'));
    await settle(tester);
    expect(find.text('Papierkorb'), findsOneWidget);
    await picture(tester, 'handy-mehr');
    await tester.tap(find.text('Kalender'));
    await settle(tester);
    expect(find.byType(CalendarView), findsOneWidget);
    expect(tester.takeException(), isNull);
    await picture(tester, 'handy-kalender');

    // Back goes the same way, and the app only closes at the notebooks.
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.text('Papierkorb'), findsOneWidget);
    await tester.tap(find.text('Aufgaben'));
    await settle(tester);
    expect(tester.takeException(), isNull);
    await picture(tester, 'handy-aufgaben');
    await tester.binding.handlePopRoute();
    await settle(tester);
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.text('Analysis'), findsWidgets);

    await tester.tap(tab('Neu'));
    await settle(tester);
    expect(find.text('Schnellnotiz'), findsOneWidget);
    expect(find.text('Foto ins Notizbuch'), findsOneWidget);
    await picture(tester, 'handy-neu');
    await tester.tap(find.text('Schnellnotiz'));
    await settle(tester);
    await tester.enterText(find.byType(TextField), 'Übungsblatt bis Freitag');
    await settle(tester);
    expect(find.text('Kommt in „Schnellnotizen“'), findsOneWidget);
    await picture(tester, 'handy-schnellnotiz');
    await tester.tap(find.byType(ActionChip));
    await settle(tester);
    await picture(tester, 'handy-wohin');
    await tester.tap(find.text('Statistik').last);
    await settle(tester);
    expect(find.text('Kommt in „Statistik“'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final size in const [Size(320, 568), Size(844, 390), Size(568, 320)]) {
    testWidgets('am Handy passt alles auf $size', (tester) async {
      await openHome(tester, size, books: books);
      expect(tester.takeException(), isNull);
      await picture(tester, 'handy-${size.width.round()}');
      final icons = [
        PhosphorIconsLight.sunHorizon,
        PhosphorIconsLight.cards,
        PhosphorIconsLight.list,
      ];
      for (final icon in icons) {
        await tester.tap(
          find.descendant(
            of: size.width > size.height
                ? find.byType(NavigationRail)
                : find.byType(NavigationBar),
            matching: find.byIcon(icon),
          ),
        );
        await settle(tester);
        expect(tester.takeException(), isNull);
      }
    });
  }

  testWidgets('reloading after the editor closed causes no error', (
    tester,
  ) async {
    await openHome(tester, const Size(1152, 1080));
    tester
        .element(find.byType(HomePage))
        .read<ButterflyFileSystem>()
        .notifyDocumentClosed();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  for (final width in [600.0, 660.0, 780.0, 800.0, 960.0, 1280.0]) {
    testWidgets('alle Knöpfe sind bei Breite $width erreichbar', (
      tester,
    ) async {
      await openHome(tester, Size(width, 1000));
      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.text('Inkaro').first).height, lessThan(40));
      for (final icon in [
        PhosphorIconsLight.arrowClockwise,
        PhosphorIconsLight.downloadSimple,
        PhosphorIconsLight.qrCode,
        PhosphorIconsLight.graph,
        PhosphorIconsLight.plus,
      ]) {
        final box = tester.getRect(find.byIcon(icon).first);
        expect(box.right, lessThan(width), reason: '$icon');
        expect(box.left, greaterThan(276), reason: '$icon');
      }
      await tester.tap(find.byIcon(PhosphorIconsLight.magnifyingGlass).first);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('ein Widget führt an seine Stelle in der App', (tester) async {
    await openHome(tester, const Size(1920, 1080));
    NotesHomeState.wanted.value = 'kalender';
    await settle(tester);
    expect(find.byType(CalendarView), findsOneWidget);
    expect(NotesHomeState.wanted.value, isNull);
    // An open window does not stay in the way.
    unawaited(
      showDialog<void>(
        context: tester.element(find.byType(NotesHome)),
        builder: (_) => const AlertDialog(title: Text('Fenster')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Fenster'), findsOneWidget);
    NotesHomeState.wanted.value = 'suchen';
    await settle(tester);
    expect(find.byType(CalendarView), findsNothing);
    final focus = FocusManager.instance.primaryFocus?.context;
    expect(focus?.findAncestorWidgetOfExactType<TextField>(), isNotNull);
    NotesHomeState.wanted.value = 'unbekannt';
    await settle(tester);
    NotesHomeState.wanted.value = 'neu';
    await settle(tester);
    expect(find.byType(Dialog), findsOneWidget);
  });

  testWidgets('Seitenleiste zeigt alle Bereiche', (tester) async {
    await openHome(tester, const Size(1920, 1080));
    for (final name in [
      'Favoriten',
      'Tagesseite',
      'Kalender',
      'Landkarte',
      'Schreibwaren',
      'Nur auf diesem Gerät',
    ]) {
      expect(find.text(name), findsOneWidget, reason: name);
    }
    // Only for those who want them.
    for (final name in ['Zuletzt bearbeitet', 'Ungeordnet', 'Hervorgehoben']) {
      expect(find.text(name), findsNothing, reason: name);
    }
    expect(find.text('Papierkorb'), findsWidgets);
    await tester.tap(find.text('Kalender'));
    await settle(tester);
    expect(find.byType(CalendarView), findsOneWidget);
    await tester.tap(find.text('Tagesseite'));
    await settle(tester);
    expect(find.byType(DayView), findsOneWidget);
    expect(find.text('Ort wählen'), findsOneWidget);
    expect(find.text('Mit Google verbinden'), findsOneWidget);
    await tester.tap(find.text('Alle ansehen'));
    await settle(tester);
    expect(find.byType(DayView), findsNothing);
  });

  testWidgets('Maus und Tastatur reichen für die Startseite', (tester) async {
    await openHome(tester, const Size(1280, 860), books: books);
    Future<void> press(LogicalKeyboardKey key, {bool control = false}) async {
      if (control) await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
      await tester.sendKeyEvent(key);
      if (control) await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
      await settle(tester);
    }

    // The right button opens what else belongs to a notebook.
    await tester.tap(find.text('Physik'), buttons: kSecondaryButton);
    await settle(tester);
    expect(find.text('Umbenennen'), findsOneWidget);
    await picture(tester, 'rechtsklick');
    await press(LogicalKeyboardKey.escape);
    expect(find.text('Umbenennen'), findsNothing);

    final card = find
        .ancestor(of: find.text('Physik'), matching: find.byType(Column))
        .at(1);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tester.tapAt(tester.getCenter(card) - const Offset(0, 30));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await settle(tester);
    expect(find.text('1 ausgewählt'), findsOneWidget);
    expect(find.byType(HomePage), findsOneWidget);
    await press(LogicalKeyboardKey.keyA, control: true);
    expect(find.text('${books.length} ausgewählt'), findsOneWidget);
    await picture(tester, 'auswahl');
    await press(LogicalKeyboardKey.escape);
    expect(find.text('${books.length} ausgewählt'), findsNothing);

    await press(LogicalKeyboardKey.keyF, control: true);
    await tester.enterText(find.byType(TextField), 'Recht');
    await settle(tester);
    expect(find.text('Physik'), findsNothing);
    await press(LogicalKeyboardKey.escape);
    expect(find.text('Physik'), findsOneWidget);

    await press(LogicalKeyboardKey.f1);
    expect(find.text('Im Notizbuch'), findsOneWidget);
    await picture(tester, 'kuerzel');
    // Below the dialog nothing may happen.
    await press(LogicalKeyboardKey.keyA, control: true);
    expect(find.textContaining('ausgewählt'), findsOneWidget);
    expect(find.text('0 ausgewählt'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Notizbücher stehen im Regal, dicke sind dicker', (tester) async {
    await openHome(tester, const Size(1280, 860), books: books);
    await settle(tester);
    // The shelf is there for those who ask for it.
    expect(find.byType(ShelfBook), findsNothing);
    await picture(tester, 'flach');
    BookView.shelf.choose(
      tester.element(find.byType(HomePage)).read<SettingsCubit>(),
    );
    await settle(tester);
    expect(find.byType(ShelfBook), findsNWidgets(books.length));
    expect(find.byType(ShelfPlace), findsAtLeastNWidgets(books.length));
    final pages = {
      for (final book in tester.widgetList<ShelfBook>(find.byType(ShelfBook)))
        book.title: book.pages,
    };
    expect(pages, {
      for (final MapEntry(:key, :value) in books.entries) key: value.$2,
    });
    expect(tester.takeException(), isNull);
    await picture(tester, 'regal');
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(find.byType(ShelfBook).at(1)));
    await settle(tester);
    await picture(tester, 'regal_maus');
  });

  testWidgets('die Auswahl des Aussehens zeigt Stile und Farbwelten', (
    tester,
  ) async {
    await openHome(
      tester,
      const Size(1100, 1500),
      books: books,
      world: ColorWorld.velvet,
    );
    final context = tester.element(find.byType(HomePage));
    final cubit = context.read<SettingsCubit>();
    showDialog<void>(
      context: context,
      builder: (_) => BlocBuilder<SettingsCubit, ButterflySettings>(
        bloc: cubit,
        builder: (_, state) => Dialog(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: SettingsLookPicker(state: state),
          ),
        ),
      ),
    ).ignore();
    await settle(tester);
    await picture(tester, 'auswahl');
    await tester.ensureVisible(find.text('Natur'));
    await tester.tap(find.text('Natur'));
    await settle(tester);
    await picture(tester, 'auswahl_natur');
    await tester.ensureVisible(find.text('Waldrand'));
    await tester.tap(find.text('Waldrand'));
    await settle(tester);
    expect(ColorWorld.of(cubit.state.design), ColorWorld.forest);
    await tester.ensureVisible(find.text('Bibliothek'));
    await tester.tap(find.text('Bibliothek'));
    await settle(tester);
    // A style changes the shelf and leaves the colours alone.
    expect(AppStyle.of(cubit.state), AppStyle.library);
    expect(ColorWorld.of(cubit.state.design), ColorWorld.forest);
    expect(tester.takeException(), isNull);
  });

  if (Platform.environment['BILDER'] != null) {
    for (final world in ColorWorld.values) {
      for (final dark in [true, false]) {
        testWidgets('Bild ${world.label} $dark', (tester) async {
          await openHome(
            tester,
            const Size(1100, 640),
            books: books,
            world: world,
            dark: dark,
          );
          await settle(tester);
          await picture(tester, 'welt_${world.name}_$dark');
        });
      }
    }
  }

  testWidgets('jeder Stil baut die Startseite um', (tester) async {
    await openHome(tester, const Size(1280, 860), books: books);
    final settings = tester
        .element(find.byType(HomePage))
        .read<SettingsCubit>();
    expect(AppStyle.of(settings.state), AppStyle.covers);
    for (final style in AppStyle.values) {
      style.choose(settings);
      await settle(tester);
      expect(AppStyle.of(settings.state), style);
      expect(BookView.of(settings.state), style.view);
      expect(tester.takeException(), isNull, reason: style.label);
      expect(
        find.byType(ShelfBook),
        style.view == BookView.shelf
            ? findsNWidgets(books.length)
            : findsNothing,
      );
      expect(find.text('Analysis'), findsWidgets);
      await picture(tester, 'stil_${style.name}');
    }
    // From the plain list back to the shelf without any other effect.
    await tester.tap(find.byTooltip('Ansicht'));
    await settle(tester);
    await tester.tap(find.text('Regal'));
    await settle(tester);
    expect(find.byType(ShelfBook), findsNWidgets(books.length));
    expect(PageEffect.sky.isOn(settings.state), isFalse);
  });

  testWidgets('jede Ansicht zeigt alle Notizbücher, auch groß und klein', (
    tester,
  ) async {
    await openHome(tester, const Size(1280, 860), books: books);
    final settings = tester
        .element(find.byType(HomePage))
        .read<SettingsCubit>();
    for (final view in BookView.values) {
      view.choose(settings);
      await settle(tester);
      expect(BookView.of(settings.state), view);
      expect(tester.takeException(), isNull, reason: view.label);
      expect(find.text('Analysis'), findsWidgets, reason: view.label);
      await picture(tester, 'ansicht_${view.name}');
    }
    expect(find.byType(Leaves), findsWidgets);
    BookView.time.choose(settings);
    await settle(tester);
    expect(find.text('Ohne Datum'), findsOneWidget);
    for (final size in CoverSize.values) {
      size.choose(settings);
      await settle(tester);
      expect(CoverSize.of(settings.state), size);
      expect(tester.takeException(), isNull, reason: size.name);
    }
    await tester.tap(find.byTooltip('Ansicht'));
    await settle(tester);
    expect(find.text('Größere Titelblätter'), findsNothing);
    await tester.tap(find.text('Kleinere Titelblätter'));
    await settle(tester);
    expect(CoverSize.of(settings.state), CoverSize.medium);
  });

  testWidgets('die Seitenleiste lässt sich ordnen', (tester) async {
    await openHome(tester, const Size(1280, 860));
    final settings = tester
        .element(find.byType(HomePage))
        .read<SettingsCubit>();
    await tester.longPress(find.text('Landkarte'));
    await settle(tester);
    expect(find.text('Seitenleiste ordnen'), findsOneWidget);
    await picture(tester, 'seitenleiste');
    final map = find.ancestor(
      of: find.text('Landkarte'),
      matching: find.byType(ListTile),
    );
    await tester.ensureVisible(map);
    await tester.tap(find.descendant(of: map, matching: find.byType(Switch)));
    await settle(tester);
    expect(settings.state.kit.sections, contains('-map'));
    await tester.tap(find.text('Fertig'));
    await settle(tester);
    expect(find.text('Landkarte'), findsNothing);
    // What is in use stays there, whatever the stored order says.
    await settings.changeKit(
      (kit) => kit.copyWith(sections: ['calendar', '-all', 'fremd']),
    );
    await settle(tester);
    expect(find.text('Landkarte'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Kalender')).dy,
      lessThan(tester.getTopLeft(find.text('Tagesseite')).dy),
    );
    expect(NotesSection.plan(settings.state.kit)[1], (NotesSection.all, true));
  });

  testWidgets('ein Schalter nimmt alle Effekte weg und bringt sie zurück', (
    tester,
  ) async {
    await openHome(tester, const Size(1280, 860), books: books);
    final settings = tester
        .element(find.byType(HomePage))
        .read<SettingsCubit>();
    BookView.shelf.choose(settings);
    await settings.addFlag(PageEffect.wear.flag);
    await settle(tester);
    expect(find.byType(WearMarks), findsNWidgets(books.length));
    await picture(tester, 'regal_spuren');
    await settings.addFlag(PageEffect.allOff);
    await settle(tester);
    expect(find.byType(ShelfBook), findsNothing);
    expect(find.byType(WearMarks), findsNothing);
    expect(find.byType(DepthCover), findsNothing);
    expect(find.text('Analysis'), findsOneWidget);
    await picture(tester, 'ohne_effekte');
    await settings.removeFlag(PageEffect.allOff);
    await settle(tester);
    expect(find.byType(ShelfBook), findsNWidgets(books.length));
    expect(find.byType(WearMarks), findsNWidgets(books.length));
  });

  testWidgets('zwei Finger fächern die Seiten eines Notizbuchs auf', (
    tester,
  ) async {
    await openHome(tester, const Size(1280, 860), books: books);
    final settings = tester
        .element(find.byType(HomePage))
        .read<SettingsCubit>();
    BookView.shelf.choose(settings);
    await settle(tester);
    Future<void> spread() async {
      final at = tester.getCenter(
        find.byWidgetPredicate((e) => e is ShelfBook && e.title == 'Physik'),
      );
      final a = await tester.startGesture(at, pointer: 8);
      final b = await tester.startGesture(at + const Offset(20, 0), pointer: 9);
      for (var i = 0; i < 6; i++) {
        await a.moveBy(const Offset(-9, 0));
        await b.moveBy(const Offset(9, 0));
      }
      await a.up();
      await b.up();
      await settle(tester);
    }

    await spread();
    expect(find.byType(PageFan), findsNothing);
    await settings.addFlag(PageEffect.fan.flag);
    await settle(tester);
    await spread();
    expect(find.byType(PageFan), findsOneWidget);
    expect(find.text('Titelblatt (1 von 25)'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await settle(tester);
    await tester.drag(find.byType(PageFan), const Offset(-400, 0));
    await settle(tester);
    await picture(tester, 'faecher');
    expect(find.textContaining('Seite 1 ('), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    expect(find.byType(PageFan), findsNothing);
  });

  testWidgets('die Einführung merkt sich alles', (tester) async {
    final prefs = await openHome(
      tester,
      const Size(1400, 900),
      initialPreferences: {'inkaro_welcome_done': false},
    );
    Future<void> tap(String text) async {
      await tester.ensureVisible(find.text(text).last);
      await tester.tap(find.text(text).last);
      await settle(tester);
    }

    expect(find.text('Willkommen bei Inkaro'), findsOneWidget);
    await tap('Hell');
    await tap('Weiter');
    await tap('Links');
    await tap('Weiter');
    await tap('Nur mit Stift');
    await tap('Rückgängig');
    await tap('Weiter');
    expect(Favorites.current.value.paper.dark, isFalse);
    await tap('Weiter');
    await tap('Tanne');
    await tap('Weiter');
    await tap('Los geht’s');
    final settings = ButterflySettings.fromPrefs(prefs);
    expect(settings.theme, ThemeMode.light);
    expect(settings.navigatorPosition, NavigatorPosition.left);
    expect(settings.penOnlyInput, isTrue);
    expect(settings.inputConfiguration.firstPenButton.preset?.key, 'undo');
    Favorites.load(prefs);
    expect(Favorites.current.value.palette.name, 'Tanne');
    expect(Favorites.current.value.paper.dark, isFalse);
    expect(await Favorites.isWelcomeDone, isTrue);
    expect(find.text('Willkommen bei Inkaro'), findsNothing);
  });

  testWidgets('nach der Einführung kommt auf Wunsch das Tutorial', (
    tester,
  ) async {
    await openHome(tester, const Size(1400, 900));
    await tester.tap(find.byTooltip('Hilfe'));
    await settle(tester);
    await tester.tap(find.text('Einführung'));
    await settle(tester);
    for (var i = 0; i < 5; i++) {
      await tester.tap(find.text('Weiter'));
      await settle(tester);
    }
    await tester.tap(find.text('Tutorial ansehen'));
    await settle(tester);
    expect(find.byType(WelcomeDialog), findsNothing);
    expect(find.byType(TutorialDialog), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('die Suche findet, was in den Heften steht', (tester) async {
    await openHome(
      tester,
      const Size(1280, 860),
      books: books,
      world: ColorWorld.values.first,
      written: {
        'Analysis': [
          'Der Grenzwert einer Folge ist die Zahl, der sie beliebig nahe kommt.',
          'Grenzwert von Funktionen: linksseitig und rechtsseitig',
          'Ableitung als Grenzwert des Differenzenquotienten',
          'Uneigentliche Integrale: erst rechnen, dann den Grenzwert bilden',
          'L’Hospital, wenn beim Grenzwert 0/0 herauskommt',
        ],
        'Statistik': [
          'Zentraler Grenzwertsatz: Mittelwerte sind für große n fast '
              'normalverteilt.',
        ],
        'Recht': ['Die Kündigungsfrist beträgt vier Wochen.'],
      },
    );
    await tester.tap(find.byIcon(PhosphorIconsLight.magnifyingGlass).first);
    await settle(tester);
    await tester.enterText(find.byType(TextField).first, 'grenzwert');
    await settle(tester);
    await picture(tester, 'suche');
    expect(find.text('Auf den Seiten'), findsOneWidget);
    expect(find.text('5 Seiten'), findsOneWidget);
    expect(find.textContaining('Zentraler Grenzwertsatz'), findsOneWidget);
    expect(find.textContaining('Kündigungsfrist'), findsNothing);
    expect(find.textContaining('L’Hospital'), findsNothing);
    await tester.tap(find.text('2 weitere Seiten'));
    await settle(tester);
    expect(find.textContaining('L’Hospital'), findsOneWidget);

    // A name still leads to its notebook, next to what is written elsewhere.
    await tester.enterText(find.byType(TextField).first, 'recht');
    await settle(tester);
    await picture(tester, 'suche_name');
    expect(find.text('Notizbücher'), findsWidgets);
    expect(find.textContaining('rechtsseitig'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'xyz');
    await settle(tester);
    expect(find.text('Nichts gefunden.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

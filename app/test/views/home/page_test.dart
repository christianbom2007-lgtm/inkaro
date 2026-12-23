import 'package:butterfly/api/file_system.dart';
import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/dialogs/welcome.dart';
import 'package:butterfly/services/drive_sync.dart';
import 'package:butterfly/services/favorites.dart';
import 'package:butterfly/services/google_calendar.dart';
import 'package:butterfly/services/google_tasks.dart';
import 'package:butterfly/services/weather.dart';
import 'package:butterfly/services/own_tasks.dart';
import 'package:butterfly/services/pdf_copies.dart';
import 'package:butterfly/services/obsidian_sync.dart';
import 'package:butterfly/settings/home.dart';
import 'package:butterfly/src/generated/i18n/app_localizations.dart';
import 'package:butterfly/views/files/recent.dart';
import 'package:butterfly/views/files/view.dart';
import 'package:butterfly/views/home/day.dart';
import 'package:butterfly/views/home/page.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_leap/l10n/leap_localizations.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/file_system.dart';
import '../../helpers/mocks.dart';

void main() {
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
    final fileSystem = MockButterflyFileSystem(settingsCubit: settings);

    await tester.pumpWidget(
      provideFileSystemTestServices(
        fileSystem: fileSystem,
        child: MultiBlocProvider(
          providers: [
            BlocProvider(create: (_) => DriveSync()),
            BlocProvider(create: (_) => ObsidianSync()),
            BlocProvider(create: (_) => OwnTasks()),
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
          child: const MaterialApp(
            home: HomePage(),
            locale: Locale('en'),
            localizationsDelegates: [
              ...AppLocalizations.localizationsDelegates,
              LeapLocalizations.delegate,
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

  testWidgets('mobile navigation opens Files and Settings and returns home', (
    tester,
  ) async {
    await openHome(tester, const Size(400, 800));
    expect(find.byType(RecentFilesView), findsOneWidget);

    Finder tab(String name) => find.descendant(
      of: find.byType(NavigationBar),
      matching: find.text(name),
    );
    await tester.tap(tab('Files'));
    await tester.pumpAndSettle();
    expect(find.byType(FilesView), findsOneWidget);

    await tester.tap(tab('Settings'));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsPage), findsOneWidget);
    expect(find.byType(FilesView), findsNothing);

    await tester.tap(tab('Home'));
    await tester.pumpAndSettle();
    expect(find.byType(RecentFilesView), findsOneWidget);
  });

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

  testWidgets('Seitenleiste zeigt alle Bereiche', (tester) async {
    await openHome(tester, const Size(1920, 1080));
    for (final name in [
      'Zuletzt bearbeitet',
      'Favoriten',
      'Ungeordnet',
      'Hervorgehoben',
      'Tagesseite',
      'Landkarte',
      'Schreibwaren',
      'Papierkorb',
      'Nur auf diesem Gerät',
    ]) {
      expect(find.text(name), findsOneWidget, reason: name);
    }
    await tester.tap(find.text('Tagesseite'));
    await settle(tester);
    expect(find.byType(DayView), findsOneWidget);
    expect(find.text('Ort wählen'), findsOneWidget);
    expect(find.text('Mit Google verbinden'), findsOneWidget);
    await tester.tap(find.text('Alle ansehen'));
    await settle(tester);
    expect(find.byType(DayView), findsNothing);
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
}

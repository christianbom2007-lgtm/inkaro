import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:archive/archive.dart' show Archive;
import 'package:butterfly/actions/shortcuts.dart';
import 'package:butterfly/api/file_system.dart';
import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/services/font.dart';
import 'package:butterfly/services/quick_note.dart';
import 'package:butterfly/src/generated/i18n/app_localizations.dart';
import 'package:butterfly/theme.dart';
import 'package:butterfly/views/edit.dart';
import 'package:butterfly/views/main.dart';
import 'package:butterfly/views/reader.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:lw_file_system/lw_file_system.dart';
import 'package:lw_sysapi/lw_sysapi.dart';
import 'package:material_leap/material_leap.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/mocks.dart';

/// Knows the note that was opened last.
class _Opened extends BlocObserver {
  DocumentBloc? note;

  @override
  void onCreate(BlocBase<dynamic> bloc) {
    super.onCreate(bloc);
    if (bloc is DocumentBloc) note = bloc;
  }
}

/// A notebook on a phone, where it has a third of the usual width.
void main() {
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

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await keybinder.ready;
    FlutterSecureStorage.setMockInitialValues({});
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

  Future<void> settle(WidgetTester tester, [int times = 12]) async {
    for (var i = 0; i < times; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<DocumentBloc> open(WidgetTester tester, Size size) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1
      // What the system takes at the lower edge.
      ..padding = const FakeViewPadding(bottom: 24);
    addTearDown(tester.view.reset);
    final before = Bloc.observer, opened = _Opened();
    Bloc.observer = opened;
    addTearDown(() => Bloc.observer = before);
    // A phone has no buttons for the window.
    SharedPreferences.setMockInitialValues({
      'inkaro_welcome_done': true,
      'native_title_bar': true,
    });
    final settings = SettingsCubit(await SharedPreferences.getInstance());
    addTearDown(settings.close);
    final window = WindowCubit(fullScreen: false);
    addTearDown(window.close);
    final files = MockButterflyFileSystem(settingsCubit: settings);
    var note = NoteData(Archive()).setMetadata(
      FileMetadata(type: NoteFileType.document, name: 'Kostenrechnung'),
    );
    for (final (index, text) in const [
      'Der Deckungsbeitrag ist die Differenz aus Erlösen und variablen '
          'Kosten.\n\nEr zeigt, wie viel ein Produkt zur Deckung der fixen '
          'Kosten beiträgt.',
      'Die Gewinnschwelle liegt dort, wo die Deckungsbeiträge die fixen '
          'Kosten decken.',
    ].indexed) {
      (note, _) = note.addPage(
        buildQuickPages(text, 'Vorlesung ${index + 1}', quickPaper(true)).first,
        'Seite ${index + 1}',
      );
    }
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => ProjectPage(
            data: note,
            location: AssetLocation.local('Kostenrechnung.bfly'),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      RepaintBoundary(
        key: frame,
        child: MultiRepositoryProvider(
          providers: [
            RepositoryProvider<ButterflyFileSystem>.value(value: files),
            RepositoryProvider(create: (_) => FontService(files)),
            RepositoryProvider<ClipboardManager>.value(
              value: UnsupportedClipboardManager(),
            ),
          ],
          child: MultiBlocProvider(
            providers: [
              BlocProvider.value(value: settings),
              BlocProvider.value(value: window),
            ],
            child: MaterialApp.router(
              debugShowCheckedModeBanner: false,
              routerConfig: router,
              theme: getThemeData(ColorWorld.velvet.design, true),
              locale: const Locale('de'),
              localizationsDelegates: const [
                ...AppLocalizations.localizationsDelegates,
                LeapLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
            ),
          ),
        ),
      ),
    );
    for (var i = 0; i < 40; i++) {
      await settle(tester, 1);
      if (opened.note?.state is DocumentLoadSuccess) break;
    }
    await settle(tester);
    expect(opened.note?.state, isA<DocumentLoadSuccess>());
    return opened.note!;
  }

  for (final size in const [Size(390, 844), Size(320, 568), Size(844, 390)]) {
    testWidgets('ein Notizbuch passt auf $size', (tester) async {
      await open(tester, size);
      if (size.width < 600) {
        expect(
          tester.getRect(find.byTooltip('Eine Seite weiter')).bottom,
          lessThan(tester.getRect(find.byType(EditToolbar)).top),
        );
        expect(find.byTooltip('Foto in diese Notiz'), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
      await picture(tester, 'heft-${size.width.round()}');
      await tester.pumpWidget(const SizedBox());
      await settle(tester, 3);
    });
  }

  testWidgets('aus dem offenen Notizbuch lässt es sich als Text lesen', (
    tester,
  ) async {
    final note = await open(tester, const Size(390, 844));
    final menu = find.byType(MenuAnchor);
    expect(menu, findsWidgets);
    await tester.tap(find.byTooltip('Menü der Notiz'));
    await settle(tester);
    await picture(tester, 'heft-menue');
    for (final entry in find.byType(MenuItemButton).evaluate()) {
      final box = entry.renderObject! as RenderBox;
      expect(box.localToGlobal(Offset(box.size.width, 0)).dx, lessThan(390));
    }
    await tester.ensureVisible(find.text('Als Text lesen'));
    await tester.tap(find.text('Als Text lesen'));
    await settle(tester);
    expect(find.byType(ReaderPage), findsOneWidget);
    expect(find.textContaining('Differenz aus Erlösen'), findsOneWidget);
    await tester.fling(find.byType(PageView), const Offset(-300, 0), 1200);
    await settle(tester);
    await tester.tap(find.byTooltip('Diese Seite öffnen'));
    await settle(tester);
    expect(find.byType(ReaderPage), findsNothing);
    final state = note.state as DocumentLoadSuccess;
    expect(state.pageName, state.data.getPages(true)[1]);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await settle(tester, 3);
  });
}

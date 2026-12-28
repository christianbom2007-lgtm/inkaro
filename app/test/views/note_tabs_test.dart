import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:archive/archive.dart' show Archive;
import 'package:butterfly/actions/shortcuts.dart';
import 'package:butterfly/api/file_system.dart';
import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/services/font.dart';
import 'package:butterfly/services/open_tabs.dart';
import 'package:butterfly/services/quick_note.dart';
import 'package:butterfly/services/trash.dart';
import 'package:butterfly/src/generated/i18n/app_localizations.dart';
import 'package:butterfly/theme.dart';
import 'package:butterfly/views/main.dart';
import 'package:butterfly/views/note_tabs.dart';
import 'package:butterfly/views/view.dart';
import 'package:butterfly/widgets/option_button.dart';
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

/// The usual one cannot list its root.
class _ListedFiles extends MockFileSystem {
  final _paths = <String>{};

  @override
  Future<void> updateFile(
    String path,
    Uint8List data, {
    bool forceSync = false,
  }) {
    _paths.add(normalizePath(path));
    return super.updateFile(path, data, forceSync: forceSync);
  }

  @override
  Future<FileSystemEntity<Uint8List>?> readAsset(
    String path, {
    bool readData = true,
    bool forceRemote = false,
  }) async => path.replaceAll('/', '').isNotEmpty
      ? super.readAsset(path, readData: readData, forceRemote: forceRemote)
      : FileSystemDirectory(
          AssetLocation.local(''),
          assets: [
            for (final path in _paths)
              FileSystemFile(AssetLocation.local(path)),
          ],
        );
}

class _FileSystem extends MockButterflyFileSystem {
  _FileSystem({super.settingsCubit});

  late final _documents = DocumentFileSystem.raw(
    _ListedFiles(),
    onEncode: encodeNoteFile,
    onDecode: decodeNoteFile,
    config: const MockFileSystemConfig(),
  );

  @override
  DocumentFileSystem buildDefaultDocumentSystem({bool forceRecreate = false}) =>
      _documents;

  @override
  DocumentFileSystem buildDocumentSystem([
    ExternalStorage? storage,
    bool forceRecreate = false,
  ]) => _documents;
}

/// Several notebooks open beside each other.
void main() {
  final frame = GlobalKey();
  late SettingsCubit settings;
  late MockButterflyFileSystem files;
  late GoRouter router;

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
    trashOnDisk = false;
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

  NoteData notebook(String name) {
    var note = NoteData(Archive())
        .setMetadata(FileMetadata(type: NoteFileType.document, name: name));
    for (final (index, text) in const [
      'Der Deckungsbeitrag ist die Differenz aus Erlösen und variablen '
          'Kosten.\n\nEr zeigt, wie viel ein Produkt zur Deckung der fixen '
          'Kosten beiträgt.',
      'Die Gewinnschwelle liegt dort, wo die Deckungsbeiträge die fixen '
          'Kosten decken.',
    ].indexed) {
      var page = buildQuickPages(
        text,
        '$name ${index + 1}',
        quickPaper(true),
      ).first;
      page = page.copyWith(
        layers: [
          page.layers.first.copyWith(
            content: [
              PenElement(
                id: 'marker$index',
                points: const [PathPoint(95, 88, 1), PathPoint(470, 88, 1)],
                property: const PenProperty(
                  strokeWidth: 26,
                  paint: ElementPaint.solid(color: SRGBColor(0x80FFEB3B)),
                ),
              ),
              PenElement(
                id: 'ink$index',
                points: const [PathPoint(95, 101, 1), PathPoint(470, 101, 1)],
                property: const PenProperty(
                  strokeWidth: 3,
                  paint: ElementPaint.solid(color: SRGBColor(0xFFE53935)),
                ),
              ),
              ...page.layers.first.content,
            ],
          ),
          ...page.layers.skip(1),
        ],
      );
      (note, _) = note.addPage(page, 'Seite ${index + 1}');
    }
    return note;
  }

  /// The notebook in front. Others may lie below it.
  DocumentBloc? front(WidgetTester tester) =>
      find.byType(MainViewViewport).evaluate().lastOrNull?.read<DocumentBloc>();

  Future<DocumentBloc> loaded(WidgetTester tester, String name) async {
    bool there() =>
        router.state.uri.path.endsWith('$name.bfly') &&
        front(tester)?.state.metadata?.name == name;
    for (var i = 0; i < 60 && !there(); i++) {
      await settle(tester, 1);
    }
    await settle(tester);
    expect(front(tester)?.state.metadata?.name, name);
    return front(tester)!;
  }

  Future<void> start(
    WidgetTester tester, {
    Size size = const Size(1280, 800),
    List<String> flags = const ['floatingEditor'],
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1
      // The clock and the battery.
      ..padding = const FakeViewPadding(top: 24);
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({
      'inkaro_welcome_done': true,
      'native_title_bar': true,
      'flags': flags,
    });
    final prefs = await SharedPreferences.getInstance();
    OpenTabs.load(prefs);
    settings = SettingsCubit(prefs);
    final window = WindowCubit(fullScreen: false);
    addTearDown(window.close);
    files = _FileSystem(settingsCubit: settings);
    final system = files.buildDocumentSystem();
    await tester.runAsync(() async {
      for (final name in ['Mathe', 'BWL', 'Statistik']) {
        await system.createFile('$name.bfly', notebook(name).toFile());
      }
    });
    router = GoRouter(
      initialLocation: '/local/Mathe.bfly',
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: Text('Start')),
          routes: [
            GoRoute(
              name: 'local',
              path: 'local/:path(.*)',
              builder: (_, state) => ProjectPage(
                location: AssetLocation.local(state.pathParameters['path']!),
              ),
            ),
          ],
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
    await loaded(tester, 'Mathe');
  }

  /// From the start page, or by a link in another notebook.
  Future<void> push(WidgetTester tester, String name) async {
    router.pushNamed('local', pathParameters: {'path': '$name.bfly'});
    await loaded(tester, name);
  }

  Future<void> finish(WidgetTester tester) async {
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    // A notebook that was left still gets its picture.
    await settle(tester, 30);
  }

  Finder tab(String name) =>
      find.descendant(of: find.byType(NoteTabs), matching: find.text(name));

  testWidgets('ab zwei Heften wechselt man mit einem Tipp', (tester) async {
    await start(tester);
    expect(find.byType(NoteTabs), findsNothing);
    await push(tester, 'BWL');
    expect(tab('Mathe'), findsOneWidget);
    expect(tab('BWL'), findsOneWidget);

    // Something new on the second page, not saved yet.
    final note = front(tester)!;
    final second = (note.state as DocumentLoadSuccess).data.getPages(true)[1];
    note.add(PageChanged(second));
    await settle(tester);
    note.add(
      ElementsCreated([
        PenElement(
          id: 'neu',
          points: const [PathPoint(100, 500), PathPoint(300, 520)],
        ),
      ]),
    );
    await settle(tester, 2);

    await tester.tap(tab('Mathe'));
    await loaded(tester, 'Mathe');
    await push(tester, 'Statistik');
    await picture(tester, 'tabs');
    await tester.tap(tab('BWL'));
    await loaded(tester, 'BWL');
    // The place and what was written are still there.
    final state = front(tester)!.state as DocumentLoadSuccess;
    expect(state.pageName, second);
    expect(
      state.page.layers.expand((e) => e.content).map((e) => e.id),
      contains('neu'),
    );
    await finish(tester);
  });

  testWidgets('Tabs schließen, auch das offene Heft', (tester) async {
    await start(tester);
    await push(tester, 'BWL');
    await push(tester, 'Statistik');
    Finder close(String name) => find.descendant(
      of: find.ancestor(of: tab(name), matching: find.byType(InkWell)).first,
      matching: find.byTooltip('Tab schließen'),
    );
    await tester.tap(close('Statistik'));
    await loaded(tester, 'BWL');
    expect(tab('Statistik'), findsNothing);
    await tester.tap(close('Mathe'));
    await settle(tester);
    // One notebook alone needs no row.
    expect(find.byType(NoteTabs), findsNothing);
    expect(front(tester)?.state.metadata?.name, 'BWL');
    await finish(tester);
  });

  testWidgets('Strg und Tab geht reihum', (tester) async {
    await start(tester);
    await push(tester, 'BWL');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await loaded(tester, 'Mathe');
    await finish(tester);
  });

  testWidgets('das Plus öffnet ein weiteres Heft', (tester) async {
    await start(tester);
    await push(tester, 'BWL');
    await tester.tap(find.byTooltip('Weiteres Heft öffnen'));
    await settle(tester);
    await picture(tester, 'tabs-plus');
    await tester.tap(find.text('Statistik'));
    await loaded(tester, 'Statistik');
    expect(OpenTabs.list.value, hasLength(3));
    await finish(tester);
  });

  testWidgets('abgeschaltet und auf dem Handy bleibt die Zeile weg', (
    tester,
  ) async {
    await start(tester, size: const Size(390, 844));
    await push(tester, 'BWL');
    expect(find.byType(NoteTabs), findsNothing);
    tester.view.physicalSize = const Size(1280, 800);
    await settle(tester);
    expect(find.byType(NoteTabs), findsOneWidget);
    await settings.setFlags({'ohneTabs': true});
    await settle(tester);
    expect(find.byType(NoteTabs), findsNothing);
    await finish(tester);
  });

  testWidgets('schmales Tablet und feste Leisten', (tester) async {
    await start(tester, size: const Size(800, 1280), flags: []);
    await push(tester, 'BWL');
    await picture(tester, 'tabs-hochkant');
    await finish(tester);
  });

  testWidgets('der Schalter für Marker steht beim Radierer', (tester) async {
    await start(tester);
    await push(tester, 'BWL');
    final note = front(tester)!;
    final tools = (note.state as DocumentLoadSuccess).info.tools;
    final context = tester.element(find.byType(NoteTabs));
    await note.editorController.toolCubit.changeTool(
      note.editorController,
      note,
      index: tools.indexWhere((e) => e is EraserTool),
      context: context,
    );
    await settle(tester);
    expect(settings.state.erasesOnlyMarkers, isFalse);
    await picture(tester, 'radierer-aus');
    await tester.tap(find.text('Nur Marker'));
    await settle(tester);
    expect(settings.state.erasesOnlyMarkers, isTrue);
    expect(
      find.byWidgetPredicate(
        (e) =>
            e is OptionButton &&
            e.tooltip == 'Radierer: ganzer Strich, nur Marker',
      ),
      findsOneWidget,
    );

    // Once across the marking and the line in ink below it.
    List<String?> strokes() => [
      for (final layer in (note.state as DocumentLoadSuccess).page.layers)
        for (final element in layer.content)
          if (element is PenElement) element.id,
    ];
    final page = tester.getTopLeft(find.byType(MainViewViewport).last);
    Offset at(double x, double y) =>
        page +
        note.editorController.transformCubit.state.globalToLocal(Offset(x, y));
    Future<TestGesture> rub() async {
      final pen = await tester.startGesture(
        at(300, 70),
        kind: ui.PointerDeviceKind.stylus,
      );
      for (var y = 75.0; y <= 110; y += 5) {
        await pen.moveTo(at(300, y));
        await tester.pump(const Duration(milliseconds: 16));
      }
      return pen;
    }

    expect(strokes(), ['marker0', 'ink0']);
    final pen = await rub();
    await picture(tester, 'radierer-an');
    await pen.up();
    await settle(tester);
    expect(strokes(), ['ink0']);
    await tester.tap(find.text('Nur Marker'));
    await settle(tester);
    await (await rub()).up();
    await settle(tester);
    expect(strokes(), isEmpty);
    await finish(tester);
  });
}

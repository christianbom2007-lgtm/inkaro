import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:butterfly/api/file_system.dart';
import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly/cubits/editor_controller.dart';
import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/cubits/transform.dart';
import 'package:butterfly/models/viewport.dart';
import 'package:butterfly/services/jump_back.dart';
import 'package:butterfly/views/jump_back.dart';
import 'package:butterfly/views/note_links.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:lw_file_system/lw_file_system.dart';
import 'package:material_leap/material_leap.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers/mocks.dart';

NoteData _book(String name) {
  var data = NoteData(Archive())
      .setMetadata(FileMetadata(type: NoteFileType.document, name: name));
  for (final page in ['Seite 1', 'Seite 2', 'Seite 3']) {
    (data, _) = data.addPage(
      DocumentPage(layers: [DocumentLayer(id: '$name $page')]),
      page,
    );
  }
  return data;
}

class _Books extends Mock implements DocumentFileSystem {
  @override
  Future<FileSystemEntity<NoteFile>?> getAsset(
    String path, {
    int listLevel = oneListLevel,
    bool readData = true,
    bool forceRemote = false,
    bool absolute = false,
  }) async => FileSystemDirectory(
    AssetLocation(path: path, remote: ''),
    assets: [
      for (final path in ['A.bfly', 'Uni/B.bfly'])
        FileSystemFile(AssetLocation(path: path, remote: '')),
    ],
  );
}

class _FileSystem extends MockButterflyFileSystem {
  _FileSystem({super.settingsCubit});

  @override
  DocumentFileSystem buildDocumentSystem([
    ExternalStorage? storage,
    bool forceRecreate = false,
  ]) => _Books();
}

/// An open notebook with nothing but the way back.
class _Notebook extends StatefulWidget {
  final String path;
  const _Notebook(this.path);
  @override
  State<_Notebook> createState() => _NotebookState();
}

class _NotebookState extends State<_Notebook> {
  late final settings = context.read<SettingsCubit>();
  late final controller = EditorController(
    settings,
    TransformCubit(1),
    CameraViewport.unbaked(width: 400, height: 400),
  )..rendererCubit.enableDirectRendering();
  final windowCubit = WindowCubit(fullScreen: false);
  late final bloc = () {
    final data = _book(widget.path);
    final id = data.getPages(true).first;
    return DocumentBloc(
      context.read<ButterflyFileSystem>(),
      controller,
      windowCubit,
      data,
      AssetLocation(path: widget.path),
      null,
      data.getPage(id)!,
      id,
    );
  }();

  @override
  void dispose() {
    bloc.close();
    controller.close();
    windowCubit.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepositoryProvider.value(
    value: controller,
    child: MultiBlocProvider(
      providers: [
        BlocProvider.value(value: bloc),
        BlocProvider.value(value: controller.transformCubit),
        BlocProvider.value(value: controller.rendererCubit),
        BlocProvider.value(value: controller.toolCubit),
        BlocProvider.value(value: controller.inputCubit),
        BlocProvider.value(value: controller.saveCubit),
        BlocProvider.value(value: controller.viewCubit),
      ],
      child: Scaffold(
        body: BlocBuilder<DocumentBloc, DocumentState>(
          builder: (context, state) => Stack(
            children: [
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${widget.path}, ${state is DocumentLoadSuccess ? NoteData.getPageNameFromRealName(state.pageName) : ''}',
                    ),
                    for (final (path, page) in [
                      ('A.bfly', 'Seite 3'),
                      ('Uni/B.bfly', null),
                    ])
                      TextButton(
                        onPressed: () => openNoteLink(context, path, page),
                        child: Text('zu $path'),
                      ),
                  ],
                ),
              ),
              const JumpBackButton(),
            ],
          ),
        ),
      ),
    ),
  );
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    if (Platform.environment['BILDER'] == null) return;
    for (final family in jsonDecode(
      await rootBundle.loadString('FontManifest.json'),
    ) as List) {
      final loader = FontLoader(family['family'] as String);
      for (final font in family['fonts'] as List) {
        loader.addFont(rootBundle.load(font['asset'] as String));
      }
      await loader.load();
    }
  });
  setUp(() => jumpPlaces.value = const []);

  testWidgets('nach einem Link führt derselbe Knopf zurück', (tester) async {
    tester.view
      ..physicalSize = const Size(900, 600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final settings = MockSettingsCubit();
    when(() => settings.state)
        .thenReturn(const ButterflySettings(autosave: false));
    when(() => settings.stream).thenAnswer((_) => const Stream.empty());
    final system = _FileSystem(settingsCubit: settings);
    final frame = GlobalKey();
    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          name: 'home',
          path: '/',
          builder: (context, _) => Scaffold(
            body: TextButton(
              onPressed: () => context.pushNamed(
                'local',
                pathParameters: {'path': 'A.bfly'},
              ),
              child: const Text('Start'),
            ),
          ),
          routes: [
            GoRoute(
              name: 'local',
              path: 'local/:path(.*)',
              builder: (_, state) => _Notebook(state.pathParameters['path']!),
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MultiRepositoryProvider(
        providers: [
          RepositoryProvider<ButterflyFileSystem>.value(value: system),
        ],
        child: BlocProvider<SettingsCubit>.value(
          value: settings,
          child: MaterialApp.router(
            routerConfig: router,
            builder: (_, child) => RepaintBoundary(key: frame, child: child),
            theme: ThemeData(
              brightness: Brightness.dark,
              fontFamily: Platform.environment['BILDER'] == null
                  ? null
                  : 'Comfortaa',
            ),
          ),
        ),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await tester.tap(find.text('Start'));
    await settle();
    expect(find.text('A.bfly, Seite 1'), findsOneWidget);
    expect(find.textContaining('Zurück'), findsNothing);

    // A page of the same notebook.
    await tester.tap(find.text('zu A.bfly'));
    await settle();
    expect(find.text('A.bfly, Seite 3'), findsOneWidget);
    expect(find.text('Zurück zu Seite 1'), findsOneWidget);

    // From there to another notebook, and both ways back.
    await tester.tap(find.text('zu Uni/B.bfly'));
    await settle();
    expect(find.text('Uni/B.bfly, Seite 1'), findsOneWidget);
    expect(find.text('Zurück zu „A“'), findsOneWidget);
    if (Platform.environment['BILDER'] case final to?) {
      await tester.runAsync(() async {
        final boundary =
            frame.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 2);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        File('$to/zurueck.png').writeAsBytesSync(bytes!.buffer.asUint8List());
      });
    }
    await tester.tap(find.text('Zurück zu „A“'));
    await settle();
    expect(find.text('A.bfly, Seite 3'), findsOneWidget);
    await tester.tap(find.text('Zurück zu Seite 1'));
    await settle();
    expect(find.text('A.bfly, Seite 1'), findsOneWidget);
    expect(find.textContaining('Zurück'), findsNothing);

    // Closed in another way, nothing is left of the jump.
    await tester.tap(find.text('zu Uni/B.bfly'));
    await settle();
    router.pop();
    await settle();
    expect(find.text('A.bfly, Seite 1'), findsOneWidget);
    expect(jumpPlaces.value, isEmpty);
    expect(tester.takeException(), isNull);
  });
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:butterfly/dialogs/share_link.dart';
import 'package:butterfly/services/drive_sync.dart';
import 'package:butterfly/services/note_shares.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:notiz_sync/notiz_sync.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Secrets implements SecretStore {
  @override
  Future<String?> read(String key) async => null;
  @override
  Future<void> write(String key, String? value) async {}
}

class _Drive extends DriveSync {
  _Drive()
    : super(
        secrets: _Secrets(),
        client: MockClient((_) async => http.Response('', 500)),
      );
  void show(DriveStatus status) => emit(DriveState(status, email: 'ich'));
}

DriveLink _link(String id, String name) => DriveLink(
  id: id,
  name: '$name.pdf',
  link: Uri.parse('https://drive.google.com/file/d/$id/view'),
  open: true,
  updated: DateTime.now(),
);

/// Answers like Drive, without a cloud and without files.
class _Shares extends NoteShares {
  final notes = <SharedNote>[];
  Completer<void>? waiting;
  Object? failure;
  _Shares(super.drive);

  @override
  Future<List<SharedNote>> load() async =>
      failure == null ? [...notes] : throw failure!;

  @override
  Future<SharedNote> share(
    String path, {
    void Function(double done)? onProgress,
    bool Function()? cancelled,
  }) async {
    onProgress?.call(.4);
    await waiting?.future;
    if (cancelled?.call() ?? false) throw const ShareCancelled();
    final note = SharedNote(_link('neu', NoteShares.titleOf(path)), path: path);
    notes.add(note);
    return note;
  }

  @override
  Future<void> update(
    SharedNote shared, {
    void Function(double done)? onProgress,
    bool Function()? cancelled,
  }) async {
    notes[notes.indexOf(shared)] = SharedNote(shared.link, path: shared.path);
  }

  @override
  Future<void> stop(DriveLink link) async =>
      notes.removeWhere((e) => e.link.id == link.id);
}

void main() {
  final frame = GlobalKey();
  final pictures = Platform.environment['BILDER'];

  /// Only when asked for, to look at it: BILDER=folder
  Future<void> picture(WidgetTester tester, String name) async {
    if (pictures == null) return;
    await tester.runAsync(() async {
      final boundary =
          frame.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$pictures/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  }

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    if (pictures == null) return;
    final fonts = jsonDecode(await rootBundle.loadString('FontManifest.json'));
    for (final family in fonts as List) {
      final loader = FontLoader(family['family'] as String);
      for (final font in family['fonts'] as List) {
        loader.addFont(rootBundle.load(font['asset'] as String));
      }
      await loader.load();
    }
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<_Shares> show(
    WidgetTester tester, {
    String? path = 'Uni/Statistik.bfly',
    DriveStatus status = DriveStatus.idle,
    List<SharedNote> notes = const [],
    Size size = const Size(900, 760),
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final drive = _Drive()..show(status);
    final shares = _Shares(drive)..notes.addAll(notes);
    addTearDown(drive.close);
    addTearDown(shares.close);
    await tester.pumpWidget(
      RepaintBoundary(
        key: frame,
        child: MultiBlocProvider(
          providers: [
            BlocProvider<DriveSync>.value(value: drive),
            BlocProvider<NoteShares>.value(value: shares),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: ThemeData(
              colorScheme: ColorScheme.fromSeed(
                seedColor: const Color(0xFF5B7CF0),
                brightness: Brightness.dark,
              ),
              fontFamily: pictures == null ? null : 'Comfortaa',
            ),
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () => showShareLinkDialog(context, path),
                    child: const Text('Los'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Los'));
    await tester.pumpAndSettle();
    return shares;
  }

  testWidgets('sagt vorher, wer es sehen kann, und beendet es wieder', (
    tester,
  ) async {
    final shares = await show(tester);
    expect(find.textContaining('Jeder, der den Link hat'), findsOneWidget);
    expect(shares.notes, isEmpty);
    await picture(tester, '1-vorher');

    await tester.tap(find.text('Link erstellen'));
    await tester.pumpAndSettle();
    expect(find.textContaining('drive.google.com'), findsOneWidget);
    expect(find.text('Aktualisieren'), findsNothing);
    await picture(tester, '2-geteilt');

    await tester.tap(find.byTooltip('QR-Code zeigen'));
    await tester.pumpAndSettle();
    await picture(tester, '3-qr-code');
    await tester.tap(find.text('Schließen').last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Teilen beenden'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();
    expect(shares.notes, hasLength(1));
    await tester.tap(find.text('Teilen beenden'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Beenden'));
    await tester.pumpAndSettle();
    expect(shares.notes, isEmpty);
    expect(find.text('Link erstellen'), findsOneWidget);
  });

  testWidgets('abbrechen, bevor es öffentlich ist', (tester) async {
    final shares = await show(tester);
    shares.waiting = Completer();
    await tester.tap(find.text('Link erstellen'));
    await tester.pump();
    await tester.tap(find.text('Abbrechen'));
    shares.waiting!.complete();
    await tester.pumpAndSettle();
    expect(shares.notes, isEmpty);
    expect(find.text('Link erstellen'), findsOneWidget);
  });

  testWidgets('neuer Stand nur auf Wunsch, andere Links darunter', (
    tester,
  ) async {
    final shares = await show(
      tester,
      size: const Size(390, 844),
      notes: [
        SharedNote(
          _link('a', 'Statistik'),
          path: 'Uni/Statistik.bfly',
          newer: true,
        ),
        SharedNote(_link('b', 'Analysis')),
      ],
    );
    expect(tester.takeException(), isNull);
    expect(find.textContaining('nicht mehr auf diesem Gerät'), findsOneWidget);
    await picture(tester, '4-handy');
    await tester.tap(find.text('Aktualisieren'));
    await tester.pumpAndSettle();
    expect(shares.notes.first.newer, isFalse);
    expect(find.text('Aktualisieren'), findsNothing);
  });

  testWidgets('Übersicht und fehlende Verbindung', (tester) async {
    final shares = await show(tester, path: null);
    expect(find.textContaining('Zurzeit ist nichts geteilt'), findsOneWidget);
    await tester.tap(find.text('Schließen'));
    await tester.pumpAndSettle();
    shares.failure = const RemoteUnavailableException('weg');
    await tester.tap(find.text('Los'));
    await tester.pumpAndSettle();
    expect(find.textContaining('nicht erreichbar'), findsOneWidget);
    shares.failure = null;
    await tester.tap(find.text('Noch einmal versuchen'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Zurzeit ist nichts geteilt'), findsOneWidget);
  });

  testWidgets('ohne Anmeldung führt der Weg zu Google Drive', (tester) async {
    await show(tester, status: DriveStatus.signedOut);
    expect(find.text('Google Drive verbinden'), findsOneWidget);
    expect(find.text('Link erstellen'), findsNothing);
  });
}

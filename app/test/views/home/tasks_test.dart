import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:butterfly/services/drive_sync.dart';
import 'package:butterfly/services/google_auth.dart';
import 'package:butterfly/services/google_tasks.dart';
import 'package:butterfly/services/obsidian.dart';
import 'package:butterfly/services/obsidian_sync.dart';
import 'package:butterfly/services/own_tasks.dart';
import 'package:butterfly/views/home/tasks.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Secrets implements SecretStore {
  final String? token;
  const _Secrets(this.token);
  @override
  Future<String?> read(String key) async => token;
  @override
  Future<void> write(String key, String? value) async {}
}

void main() {
  String day(int ahead) {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day + ahead).toIso8601String();
  }

  final frame = GlobalKey();

  Future<void> open(
    WidgetTester tester, {
    bool google = false,
    Size size = const Size(1000, 900),
    double text = 1,
    List<Map<String, String>> tasks = const [],
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({'own_tasks': jsonEncode(tasks)});
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider(create: (_) => DriveSync()),
          BlocProvider(create: (_) => ObsidianSync()),
          BlocProvider(create: (_) => OwnTasks()..load()),
          BlocProvider(
            create: (_) => GoogleTasks(
              secrets: _Secrets(google ? 'dauerhaft' : null),
              googleClient: () => const GoogleClient('x', 'y'),
              client: MockClient((request) async {
                Object body = {
                  'items': [
                    {'id': 'g', 'title': 'Aus Google', 'due': day(-2)},
                  ],
                };
                if (request.url.host == 'oauth2.googleapis.com') {
                  body = {'access_token': 'k', 'expires_in': 3600};
                } else if (request.url.path.endsWith('/lists')) {
                  body = {
                    'items': [
                      {'id': 'L', 'title': 'Uni'},
                    ],
                  };
                }
                return http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
              }),
            )..start(),
          ),
        ],
        child: MaterialApp(
          theme: ThemeData(
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF2F5FD0),
              brightness: Brightness.dark,
            ),
            fontFamily: Platform.environment['BILDER'] == null ? null : 'Bild',
          ),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(text)),
            child: RepaintBoundary(key: frame, child: child),
          ),
          home: const Scaffold(body: TasksView()),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(seconds: 1));
  }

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

  OwnTasks own(WidgetTester tester) =>
      tester.element(find.byType(TasksView)).read<OwnTasks>();

  final some = [
    {'id': '1', 'title': 'Übungsblatt 4 abgeben', 'due': day(0)},
    {'id': '2', 'title': 'Skript drucken', 'due': day(1), 'notes': 'Kapitel 3'},
    {'id': '3', 'title': 'Ladekabel suchen'},
  ];

  setUpAll(() async {
    if (Platform.environment['BILDER'] == null) return;
    final loader = FontLoader('Bild')
      ..addFont(
        File(
          '/opt/sdk/flutter/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf',
        ).readAsBytes().then(ByteData.sublistView),
      );
    await loader.load();
  });

  testWidgets('liest den Tag aus einer Aufgabe in Obsidian', (tester) async {
    await open(tester);
    final sync = tester.element(find.byType(TasksView)).read<ObsidianSync>();
    final line = 'Bericht abgeben 📅 ${day(1).substring(0, 10)}';
    sync.emit(
      sync.state.copyWith(
        tasks: [ObsidianTask('Uni.md', 3, '- [ ] $line', line)],
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Bericht abgeben'), findsOneWidget);
    expect(find.text('Ohne Datum'), findsNothing);
    expect(find.text('Morgen'), findsOneWidget);
  });

  testWidgets('ordnet nach Tagen und legt mit getipptem Datum an', (
    tester,
  ) async {
    await open(tester, tasks: some);
    for (final text in ['Heute', 'Morgen', 'Ohne Datum']) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(find.text('Noch eine Aufgabe für heute.'), findsOneWidget);
    await picture(tester, 'aufgaben');

    await tester.enterText(find.byType(TextField), 'Bericht bis morgen');
    await tester.pump(const Duration(milliseconds: 400));
    final chip = tester.widget<ChoiceChip>(
      find.widgetWithText(ChoiceChip, 'Morgen'),
    );
    expect(chip.selected, isTrue);
    await picture(tester, 'aufgaben-eingabe');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final added = own(tester).state.open.last;
    expect(added.title, 'Bericht');
    expect(added.due!.toIso8601String(), day(1));
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );
  });

  testWidgets('abgewähltes Datum bleibt weg', (tester) async {
    await open(tester);
    await tester.enterText(find.byType(TextField), 'Bericht bis morgen');
    // The days unfold first.
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.widgetWithText(ChoiceChip, 'Morgen'));
    await tester.pump();
    await tester.tap(find.byTooltip('Hinzufügen'));
    await tester.pump(const Duration(seconds: 1));
    expect(own(tester).state.open.single.title, 'Bericht bis morgen');
    expect(own(tester).state.open.single.due, isNull);
  });

  testWidgets('abhaken speichert sofort, läuft weich weg und geht zurück', (
    tester,
  ) async {
    await open(tester, tasks: some);
    await tester.tap(find.bySemanticsLabel('„Übungsblatt 4 abgeben“ abhaken'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(own(tester).state.open, hasLength(2));
    expect(find.text('Übungsblatt 4 abgeben'), findsOneWidget);
    await picture(tester, 'aufgaben-abhaken');
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.text('Übungsblatt 4 abgeben'), findsNothing);
    expect(find.text('Für heute alles geschafft.'), findsOneWidget);
    expect(find.text('Heute erledigt: 1'), findsOneWidget);
    await picture(tester, 'aufgaben-geschafft');
    await tester.tap(find.text('Rückgängig'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Übungsblatt 4 abgeben'), findsOneWidget);
    expect(own(tester).state.done, isEmpty);
  });

  testWidgets('antippen öffnet das Bearbeiten', (tester) async {
    await open(tester, tasks: some);
    await tester.tap(find.text('Skript drucken'));
    await tester.pumpAndSettle();
    await picture(tester, 'aufgaben-bearbeiten');
    await tester.enterText(
      find.widgetWithText(TextField, 'Skript drucken'),
      'Skript binden',
    );
    await tester.tap(find.widgetWithText(ChoiceChip, 'Heute').last);
    await tester.pump();
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    final task = own(tester).state.open.singleWhere((e) => e.id == '2');
    expect(task.title, 'Skript binden');
    expect(task.notes, 'Kapitel 3');
    expect(task.due!.toIso8601String(), day(0));
  });

  testWidgets('Google und eigene stehen zusammen, filtern geht', (
    tester,
  ) async {
    await open(tester, google: true, tasks: some);
    expect(find.text('Überfällig'), findsOneWidget);
    expect(find.text('Aus Google'), findsOneWidget);
    await picture(tester, 'aufgaben-google');
    await tester.tap(find.widgetWithText(ChoiceChip, 'Uni'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Aus Google'), findsOneWidget);
    expect(find.text('Ladekabel suchen'), findsNothing);
    // Stops the timer that looks for changes.
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('schmal und mit großer Schrift läuft nichts über', (
    tester,
  ) async {
    await open(
      tester,
      size: const Size(360, 640),
      text: 2,
      google: true,
      tasks: some,
    );
    await tester.enterText(find.byType(TextField), 'Lange Aufgabe morgen');
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
    await picture(tester, 'aufgaben-schmal');
    await tester.pumpWidget(const SizedBox());
  });
}

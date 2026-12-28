import 'dart:io';
import 'dart:ui' as ui;

import 'package:butterfly/dialogs/bug_report.dart';
import 'package:butterfly/services/problem_report.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:talker_flutter/talker_flutter.dart';

void main() {
  final cleaner = ReportCleaner([
    '/Uni/Mathe Blatt 3.bfly',
    'Tagebuch/Liebeskummer.bfly',
  ]);

  test('Namen, Pfade, Konten und Adressen verschwinden', () {
    for (final text in [
      'Uni/Mathe Blatt 3.bfly ist nicht lesbar',
      'Begriffe in Tagebuch/Liebeskummer.bfly',
      'PDF in Drive, Uni/Mathe Blatt 3.bfly: keine Verbindung',
      'liebeskummer geöffnet',
      'Das Notizbuch „Liebeskummer“ ist nicht lesbar.',
      'Anmeldung bei Google Drive: ada.muster@example.com',
      r'Datei C:\Users\Ada Muster\Dokumente\geheim fehlt',
      'PathNotFoundException: Cannot open file, path = '
          "'/data/user/0/inkaro/Geheimes Heft' (OS Error: No such file)",
      'Server https://nas.muster.example/remote.php/dav antwortet nicht',
      'Failed host lookup: nas.muster.local',
      'Unerwartet: {"text": "Geheimes"}',
      'Neuer Import Geheimes Heft.pdf',
      'Schlüssel ya29a0AfB_byC1234567890abcdefgh',
      'Offene Anführung „Geheimes Heft',
    ]) {
      final line = cleaner.line(text);
      for (final secret in [
        'Mathe', 'Blatt 3', 'Uni', 'ebeskummer', 'Tagebuch', 'uster', 'Ada',
        'eheim', 'nas', 'dav', 'ya29', 'example', //
      ]) {
        expect(line, isNot(contains(secret)), reason: text);
      }
    }
  });

  test('was beim Suchen hilft, bleibt', () {
    expect(
      cleaner.line("type 'String' is not a subtype of type 'int' in type cast"),
      "type 'String' is not a subtype of type 'int' in type cast",
    );
    expect(
      cleaner.line('Abgleich: 3 hoch, 2 geladen'),
      'Abgleich: 3 hoch, 2 geladen',
    );
    expect(
      ReportCleaner.trace(
        '#0      Foo.bar (package:butterfly/a.dart:3:4)\n'
        '#1      main (file:///home/ada/x.dart:1:1)\n'
        'Geheimes\n',
      ),
      ['#0      Foo.bar (package:butterfly/a.dart:3:4)', '#1      main'],
    );
  });

  test('zitierte Daten hinter einem Fehler kommen nicht mit', () {
    final logs = describeLogs([
      TalkerLog('Gelesen: Geheimes', logLevel: LogLevel.info),
      for (var i = 0; i < 3; i++)
        TalkerLog(
          'Notiz öffnen',
          logLevel: LogLevel.error,
          exception: const FormatException('Unexpected character', 'Geheimes'),
        ),
      // This is how it looks after the next start.
      TalkerLog(
        'Vorlage öffnen\nFormatException: Unexpected end\nGeheimes\n^\n'
        '#0      load (package:butterfly/b.dart:1:1)',
        logLevel: LogLevel.error,
      ),
      // Nothing but the error itself.
      TalkerLog(
        const FormatException('Bad', 'Geheimes').toString(),
        logLevel: LogLevel.warning,
      ),
    ], cleaner);
    final text = logs.join('\n');
    expect(text, isNot(contains('Geheimes')));
    expect(logs, hasLength(3));
    expect(text, contains('(3-mal) Notiz öffnen'));
    expect(text, contains('FormatException: Unexpected end'));
    expect(text, contains('package:butterfly/b.dart'));
  });

  test('nur die letzten Meldungen, die neueste zuerst', () {
    final logs = describeLogs([
      for (var i = 0; i < 40; i++)
        TalkerLog(
          'Fehler $i',
          logLevel: LogLevel.error,
          time: DateTime(2026, 1, 1, 0, i),
        ),
    ], cleaner);
    expect(logs, hasLength(15));
    expect(logs.first, endsWith('Fehler 39'));
  });

  test('ohne Notizbücher und ohne Protokoll', () {
    final report = buildReport(
      time: DateTime(2026, 12, 28, 15, 4),
      system: 'Inkaro 1',
      state: ['Stufe: Alles'],
      message: 'Kaputt\nGeheimes',
      logs: const [],
      cleaner: ReportCleaner(),
    );
    expect(report, startsWith('Problembericht vom 28.12.2026, 15:04'));
    expect(report, contains('Fehler: Kaputt'));
    expect(report, isNot(contains('Geheimes')));
    expect(report, contains('Keine Warnungen'));
  });

  testWidgets('das Fenster passt auch auf ein Handy', (tester) async {
    addTearDown(tester.view.reset);
    final folder = Platform.environment['BILDER'];
    if (folder != null) {
      final bytes = File('fonts/Roboto-Variable.ttf').readAsBytesSync();
      await (FontLoader(
        'Roboto',
      )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
    }
    final report = buildReport(
      time: DateTime(2026, 12, 28, 15, 4),
      system:
          'Inkaro 0.1.0+212\nPlatform: Android\nOS: Android 16 (API 36)\n'
          'Device: Amazon Tablet\nRAM: 7800 MiB',
      state: [
        'Fenster: 1280 × 800, Pixeldichte 2.00, Schriftgröße 100 %',
        'Sprache: de, dunkel',
        'Stufe: Einfach',
        'Abgleich: Google Drive, in Ordnung',
        'Notizbücher: 14',
      ],
      logs: describeLogs([
        TalkerLog(
          'Uni/Mathe Blatt 3.bfly ist nicht lesbar',
          logLevel: LogLevel.error,
          time: DateTime(2026, 12, 28, 15, 3),
          exception: const FormatException('Unexpected end of input', 'x'),
          stackTrace: StackTrace.fromString(
            '#0      NoteFile.load (package:butterfly_api/src/models/data.dart:712:9)',
          ),
        ),
      ], cleaner),
      cleaner: cleaner,
    );
    final key = GlobalKey();
    for (final (name, size) in [
      ('handy', const Size(390, 800)),
      ('tablet', const Size(1000, 760)),
    ]) {
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: ThemeData(
              fontFamily: 'Roboto',
              colorScheme: ColorScheme.fromSeed(
                seedColor: const Color(0xFF5B7CF0),
                brightness: Brightness.dark,
              ),
            ),
            home: Scaffold(body: ProblemReportDialog(report: report)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Bericht kopieren'), findsOneWidget);
      expect(tester.takeException(), isNull);
      if (folder == null) continue;
      await tester.runAsync(() async {
        final image =
            await (key.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary)
                .toImage(pixelRatio: 2);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        await File('$folder/bericht_$name.png')
            .writeAsBytes(data!.buffer.asUint8List());
      });
    }
  });
}

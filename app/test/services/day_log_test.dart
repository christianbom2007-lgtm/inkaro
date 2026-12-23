import 'dart:io';
import 'dart:ui' as ui;

import 'package:butterfly/services/day_log.dart';
import 'package:butterfly/views/home/diary.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory folder;
  var time = DateTime(2026, 12, 23, 9);

  setUp(() async {
    folder = await Directory.systemTemp.createTemp('tagebuch');
    time = DateTime(2026, 12, 23, 9);
  });
  tearDown(() => folder.delete(recursive: true));

  Future<DayLog> device(String id) async {
    SharedPreferences.setMockInitialValues({'geraet_kennung': id});
    final log = DayLog(folder: () async => folder, now: () => time);
    await log.start();
    return log;
  }

  final day = DateTime(2026, 12, 23);

  test(
    'zwei Geräte schreiben nie in dieselbe Datei, das Neueste zählt',
    () async {
      final tablet = await device('aaaaaaaa');
      await tablet.addHabit(' Vokabeln ');
      final habit = tablet.state.habits.single;
      expect(habit.name, 'Vokabeln');
      await tablet.setDone(habit.id, day, true);
      await tablet.setMood(day, Mood.good);
      await tablet.setText(day, 'Klausur geschrieben');

      // The clock of the computer is behind, its change counts all the same.
      time = DateTime(2026, 12, 23, 8);
      final computer = await device('bbbbbbbb');
      expect(computer.state.isDone(habit.id, day), isTrue);
      await computer.setMood(day, Mood.great);
      await computer.nameHabit(habit.id, null);
      expect(computer.state.habits, isEmpty);

      final files = folder.listSync().map((e) => e.path).toList();
      expect(files, hasLength(2));
      expect(files.every(DayLog.isOurFile), isTrue);
      expect(DayLog.isOurFile('Inkaro Tagebuch.bfly'), isFalse);

      final again = await device('aaaaaaaa');
      expect(again.state.moodOf(day), Mood.great);
      expect(again.state.textOf(day), 'Klausur geschrieben');
      // The days of a removed habit are kept for the case it comes back.
      await again.nameHabit(habit.id, 'Vokabeln');
      expect(again.state.entryOf(day).habits, ['Vokabeln']);
    },
  );

  test('eine kaputte Datei wird aufgehoben statt überschrieben', () async {
    final file = File('${folder.path}/Inkaro Tagebuch aaaaaaaa.json');
    await file.writeAsString('kaputt');
    final log = await device('aaaaaaaa');
    await log.setMood(day, Mood.low);
    expect(await File('${file.path}.defekt').readAsString(), 'kaputt');
    expect(log.state.moodOf(day), Mood.low);
  });

  test('Serien zählen auch, solange heute noch offen ist', () {
    ({Object? value, int changed}) done = (value: true, changed: 1);
    final state = DayLogState({
      't:2026-12-20:a': done,
      't:2026-12-21:a': done,
      't:2026-12-22:a': done,
    });
    expect(state.streak('a', day), 3);
    expect(state.streak('a', DateTime(2026, 12, 24)), 0);
    expect(yearBefore(DateTime(2028, 2, 29)), DateTime(2027, 2, 28));
    expect(yearBefore(DateTime(2028, 2, 29), 4), DateTime(2024, 2, 29));
  });

  testWidgets('Abhaken, Stimmung und der Blick zurück', (tester) async {
    await tester.binding.setSurfaceSize(const Size(560, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    Future<void> settle([bool Function()? until]) async {
      for (var i = 0; i < 24 || i < 300 && !(until?.call() ?? true); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    final log = (await tester.runAsync(() async {
      final log = await device('aaaaaaaa');
      await log.addHabit('Vokabeln');
      time = time.add(const Duration(seconds: 1));
      await log.addHabit('Sport');
      for (var ago = 1; ago < 5; ago++) {
        await log.setDone(
          log.state.habits.first.id,
          DateTime(2026, 12, 23 - ago),
          true,
        );
      }
      await log.setText(DateTime(2025, 12, 23), 'Erster Schnee');
      await log.setMood(DateTime(2025, 12, 23), Mood.great);
      return log;
    }))!;
    DateTime? opened;
    await tester.pumpWidget(
      BlocProvider.value(
        value: log,
        child: MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: RepaintBoundary(
              key: const Key('bild'),
              child: ListView(
                children: [
                  HabitsPanel(day: day),
                  DiaryPanel(
                    day: day,
                    sheets: const {'23.12.2025'},
                    onSheet: (day) => opened = day,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await settle();
    expect(find.text('4 Tage in Folge'), findsOneWidget);
    expect(find.text('Erster Schnee'), findsOneWidget);
    await tester.tap(find.text('Vokabeln'));
    await settle(() => find.text('5 Tage in Folge').evaluate().isNotEmpty);
    expect(find.text('5 Tage in Folge'), findsOneWidget);
    expect(find.text('1 von 2'), findsOneWidget);
    await tester.tap(find.byTooltip('Gut'));
    await settle(() => log.state.moodOf(day) != null);
    expect(log.state.moodOf(day), Mood.good);
    await tester.enterText(find.byType(TextField), 'Viel geschafft');
    final folderPath = Platform.environment['BILDER'];
    if (folderPath != null) {
      await tester.runAsync(() async {
        final image = await tester
            .renderObject<RenderRepaintBoundary>(find.byKey(const Key('bild')))
            .toImage();
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        File('$folderPath/tagebuch.png')
            .writeAsBytesSync(data!.buffer.asUint8List());
      });
    }
    await tester.tap(find.textContaining('Seite vom'));
    expect(opened, DateTime(2025, 12, 23));
    // Leaving the page right after typing must not lose the sentence.
    await tester.pumpWidget(const SizedBox());
    await settle();
    expect(log.state.textOf(day), 'Viel geschafft');
    expect(tester.takeException(), isNull);
  });
}

import 'dart:io';

import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/models/own_event.dart';
import 'package:butterfly/models/repeat.dart';
import 'package:butterfly/services/all_events.dart';
import 'package:butterfly/services/drive_sync.dart';
import 'package:butterfly/services/google_auth.dart';
import 'package:butterfly/services/google_calendar.dart';
import 'package:butterfly/services/google_mirror.dart';
import 'package:butterfly/services/google_tasks.dart';
import 'package:butterfly/services/obsidian_sync.dart';
import 'package:butterfly/services/other_calendars.dart';
import 'package:butterfly/services/own_events.dart';
import 'package:butterfly/services/own_tasks.dart';
import 'package:butterfly/services/task_text.dart';
import 'package:butterfly/services/task_widget.dart';
import 'package:butterfly/views/home/calendar.dart';
import 'package:butterfly/widgets/calendar_pages.dart';
import 'package:butterfly/widgets/time_grid.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Secrets implements SecretStore {
  const _Secrets();
  @override
  Future<String?> read(String key) async => null;
  @override
  Future<void> write(String key, String? value) async {}
}

void main() {
  final folder = Directory.systemTemp.createTempSync('kalender');
  tearDownAll(() => folder.deleteSync(recursive: true));
  final today = dayOf(DateTime.now());
  final monday = DateTime(
    today.year,
    today.month,
    today.day - today.weekday + 1,
  );
  late OwnEvents own;

  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(1200, 1000),
    double text = 1,
  }) async {
    await tester.pumpWidget(const SizedBox());
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({'geraet_kennung': 'aaaaaaaa'});
    final settings = SettingsCubit(await SharedPreferences.getInstance());
    final client = MockClient((_) async => http.Response('{}', 200));
    GoogleClient keys() => const GoogleClient('x', 'y');
    await tester.runAsync(() async {
      for (final file in folder.listSync()) {
        file.deleteSync();
      }
      own = OwnEvents(folder: () async => folder);
      await own.put([
        OwnEvent(
          id: 'mathe',
          title: 'Mathe',
          kind: EventKind.lesson,
          start: wallOf(monday.add(const Duration(hours: 9))),
          minutes: 90,
          repeat: Repeat.parse('FREQ=WEEKLY;BYDAY=MO'),
        ),
      ]);
    });
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider(create: (_) => settings),
          BlocProvider(create: (_) => DriveSync()),
          BlocProvider(create: (_) => ObsidianSync()),
          BlocProvider(create: (_) => OwnTasks()..load()),
          BlocProvider.value(value: own),
          BlocProvider(
            create: (_) => OtherCalendars(
              secrets: const _Secrets(),
              client: client,
              folder: () async => folder,
            ),
          ),
          BlocProvider(
            create: (_) => GoogleMirror(
              own: own,
              secrets: const _Secrets(),
              client: client,
              googleClient: keys,
            ),
          ),
          BlocProvider(
            create: (_) => GoogleCalendar(
              secrets: const _Secrets(),
              googleClient: keys,
              client: client,
            ),
          ),
          BlocProvider(
            create: (_) => GoogleTasks(
              secrets: const _Secrets(),
              googleClient: keys,
              client: client,
            ),
          ),
        ],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(text)),
            child: child!,
          ),
          home: const Scaffold(body: CalendarView()),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
  }

  /// The file is written outside of the clock of the test.
  Future<void> settle(WidgetTester tester, [bool Function()? until]) async {
    for (var i = 0; i < 25 || i < 500 && !(until?.call() ?? true); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 4)),
      );
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  testWidgets('alle Ansichten, auch schmal und mit großer Schrift', (
    tester,
  ) async {
    for (final (size, text) in const [
      (Size(1200, 1000), 1.0),
      (Size(420, 900), 1.0),
      (Size(420, 900), 1.6),
    ]) {
      await open(tester, size: size, text: text);
      for (final mode in ['Tag', 'Woche', 'Monat', 'Liste']) {
        await tester.tap(
          find.text(mode).evaluate().isEmpty
              ? find.byTooltip(mode)
              : find.text(mode).first,
        );
        await tester.pump(const Duration(seconds: 1));
        expect(tester.takeException(), isNull, reason: '$mode $size $text');
      }
      expect(find.text('Mathe'), findsWidgets);
    }
  });

  testWidgets('einen Termin anlegen und einen einzelnen löschen', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.text('Termin'));
    await tester.pump(const Duration(seconds: 1));
    await tester.enterText(find.byType(TextField).first, 'Sprechstunde');
    await tester.tap(find.text('Speichern'));
    await settle(
      tester,
      () => own.state.events.any((e) => e.title == 'Sprechstunde'),
    );
    expect(own.state.events.map((e) => e.title), contains('Sprechstunde'));

    // The new one may be late in the evening, with the morning scrolled away.
    await tester.ensureVisible(find.text('Mathe').first);
    await tester.pump();
    await tester.tap(find.text('Mathe').first);
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Löschen'));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Nur diesen'));
    await settle(
      tester,
      () => own.state.events.any((e) => e.skipped.isNotEmpty),
    );
    final lesson = own.state.events.firstWhere((e) => e.id == 'mathe');
    expect(lesson.skipped, {dayKey(wallOf(monday))});
    expect(tester.takeException(), isNull);
  });

  testWidgets('Wischen blättert eine Woche weiter und zurück', (tester) async {
    await open(tester);
    final week = find.textContaining('Woche ');
    final before = tester.widget<Text>(week).data;
    await tester.fling(find.byType(TimeGrid), const Offset(-300, 0), 1200);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(tester.widget<Text>(week).data, isNot(before));
    await tester.fling(find.byType(TimeGrid), const Offset(300, 0), 1200);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(tester.widget<Text>(week).data, before);
  });

  testWidgets('die Woche hängt am Finger und rastet ein', (tester) async {
    await open(tester);
    final week = find.textContaining('Woche ');
    final before = tester.widget<Text>(week).data;
    final hand = await tester.startGesture(const Offset(700, 500));
    Offset place() => tester.getTopLeft(find.byType(TimeGrid).first);
    await hand.moveBy(const Offset(-30, 0));
    await tester.pump();
    final start = place().dx;
    await hand.moveBy(const Offset(-100, 0));
    await tester.pump();
    expect(place().dx, closeTo(start - 100, 1));
    // The next week can already be seen beside it.
    expect(find.byType(TimeGrid), findsAtLeast(2));
    // Not far enough: it goes back where it was.
    await hand.moveBy(Offset.zero, timeStamp: const Duration(seconds: 1));
    await hand.up(timeStamp: const Duration(seconds: 1));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(tester.widget<Text>(week).data, before);
  });

  testWidgets('zwei Finger gehen vom Monat bis zum Tag und zurück', (
    tester,
  ) async {
    await open(tester);
    Future<void> pinch(double by) async {
      final a = await tester.startGesture(const Offset(500, 500), pointer: 11);
      final b = await tester.startGesture(const Offset(600, 500), pointer: 12);
      await a.moveBy(Offset(-by, 0));
      await b.moveBy(Offset(by, 0));
      await tester.pump();
      await a.up();
      await b.up();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    CalendarMode mode() => CalendarMode.of(
      tester.element(find.byType(CalendarView)).read<SettingsCubit>().state,
    );
    await pinch(60);
    expect(mode(), CalendarMode.day);
    await pinch(-30);
    expect(mode(), CalendarMode.week);
    await pinch(-30);
    expect(mode(), CalendarMode.month);
    await pinch(-30);
    expect(mode(), CalendarMode.month);
    expect(tester.takeException(), isNull);

    // The month goes on below without an end.
    final weeks = find.byType(EndlessWeeks);
    final title = tester.widget<Text>(
      find.textContaining(RegExp(r'^\S+ 20\d\d$')).first,
    );
    await tester.drag(weeks, const Offset(0, -900));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(find.text(title.data!), findsNothing);
    await tester.tap(find.text('Heute'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(find.text(title.data!), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('die Verwaltung geht auf', (tester) async {
    await open(tester);
    await tester.tap(find.byTooltip('Mehr zum Kalender'));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Kalender verwalten'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Auch in Google Kalender zeigen'), findsOneWidget);
    await tester.tap(find.text('Aus Link'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.enterText(find.byType(TextField), 'ftp://nein');
    await tester.tap(find.text('Hinzufügen'));
    await settle(tester);
    expect(find.textContaining('https'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  test('das Widget bekommt die nächsten Termine der Reihe nach', () {
    final events = widgetEvents([
      ownOn(
        OwnEvent(
          id: 'k',
          title: 'Klausur',
          kind: EventKind.deadline,
          start: DateTime.utc(2027, 3, 2, 10),
        ),
        DateTime.utc(2027, 3, 2, 10),
      ),
      ownOn(
        OwnEvent(
          id: 'w',
          title: 'Wandertag',
          allDay: true,
          minutes: 1440,
          start: DateTime.utc(2027, 3, 1),
        ),
        DateTime.utc(2027, 3, 1),
      ),
    ]);
    expect(events.map((e) => (e['title'], e['day'], e['from'], e['to'])), [
      ('Wandertag', '2027-03-01', null, null),
      ('Klausur', '2027-03-02', '10:00', '11:00'),
    ]);
    expect(events.last['deadline'], isTrue);
    // Java reads whole numbers with a sign.
    expect(events.last['color'], lessThan(0));
  });
}

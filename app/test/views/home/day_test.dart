import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/services/drive_sync.dart';
import 'package:butterfly/services/page_effects.dart';
import 'package:butterfly/services/google_auth.dart';
import 'package:butterfly/services/google_calendar.dart';
import 'package:butterfly/services/google_tasks.dart';
import 'package:butterfly/services/obsidian_sync.dart';
import 'package:butterfly/services/other_calendars.dart';
import 'package:butterfly/services/own_events.dart';
import 'package:butterfly/services/own_tasks.dart';
import 'package:butterfly/services/weather.dart';
import 'package:butterfly/views/home/day.dart';
import 'package:butterfly/views/home/sky.dart';
import 'package:butterfly/views/home/weather.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/weather.dart';

class _Secrets implements SecretStore {
  final String? token;
  const _Secrets(this.token);
  @override
  Future<String?> read(String key) async => token;
  @override
  Future<void> write(String key, String? value) async {}
}

void main() {
  final today = DateTime.now();
  DateTime at(int hour, [int minute = 0, int ahead = 0]) =>
      DateTime(today.year, today.month, today.day + ahead, hour, minute);
  final frame = GlobalKey();
  final folder = Directory.systemTemp.createTempSync('tag');
  tearDownAll(() => folder.deleteSync(recursive: true));
  var sheets = 0, lists = 0;

  Future<http.Response> answer(http.Request request) async {
    Object event(String id, String title, DateTime from, DateTime to) => {
      'id': id,
      'summary': title,
      'start': {'dateTime': from.toUtc().toIso8601String()},
      'end': {'dateTime': to.toUtc().toIso8601String()},
      'location': id == 'a' ? 'Hörsaal 3' : '',
    };
    final url = request.url;
    final body = switch (url.host) {
      'oauth2.googleapis.com' => {'access_token': 'k', 'expires_in': 3600},
      'api.open-meteo.com' => forecastJson(today),
      'geocoding-api.open-meteo.com' => {
        'results': [
          {'name': 'Kiel', 'latitude': 54.3, 'longitude': 10.1},
        ],
      },
      _ when url.path.endsWith('calendarList') => {
        'items': [
          {
            'id': 'u',
            'summary': 'Uni',
            'selected': true,
            'backgroundColor': '#33b679',
          },
        ],
      },
      _ when url.path.endsWith('/events') => {
        'items': [
          event('a', 'Vorlesung Statistik', at(8, 15), at(9, 45)),
          event('b', 'Lerngruppe', at(10), at(11, 30)),
          event('c', 'Sprechstunde', at(14), at(14, 30)),
          event('d', 'Prüfung', at(9, 0, 1), at(11, 0, 1)),
          {
            'id': 'e',
            'summary': 'Geburtstag Oma',
            'start': {'date': at(0).toIso8601String().substring(0, 10)},
            'end': {'date': at(0, 0, 1).toIso8601String().substring(0, 10)},
          },
        ],
      },
      _ => {'items': []},
    };
    return http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
  }

  Future<void> open(
    WidgetTester tester, {
    bool google = true,
    bool place = true,
    bool effects = true,
    int hour = 10,
    Size size = const Size(1000, 1100),
    double text = 1,
    Brightness brightness = Brightness.dark,
  }) async {
    sheets = lists = 0;
    await tester.pumpWidget(const SizedBox());
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({
      if (place)
        'weather_place': jsonEncode(
          const WeatherPlace('Kiel', 'Schleswig-Holstein', 54.3, 10.1).toJson(),
        ),
      'own_tasks': jsonEncode([
        {'id': '1', 'title': 'Übungsblatt abgeben', 'due': '${at(0)}'},
        {'id': '2', 'title': 'Skript drucken', 'due': '${at(0, 0, 1)}'},
        {'id': '3', 'title': 'Ladekabel suchen'},
      ]),
    });
    final settings = SettingsCubit(await SharedPreferences.getInstance());
    if (!effects) await settings.addFlag(PageEffect.allOff);
    final client = MockClient(answer);
    GoogleClient keys() => const GoogleClient('x', 'y');
    final secrets = _Secrets(google ? 'dauerhaft' : null);
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider(create: (_) => settings),
          BlocProvider(create: (_) => DriveSync()),
          BlocProvider(create: (_) => ObsidianSync()),
          BlocProvider(create: (_) => OwnTasks()..load()),
          BlocProvider(create: (_) => OwnEvents(folder: () async => folder)),
          BlocProvider(
            create: (_) => OtherCalendars(
              secrets: const _Secrets(null),
              client: client,
              folder: () async => folder,
            ),
          ),
          BlocProvider(create: (_) => Weather(client: client)..start()),
          BlocProvider(
            create: (_) => GoogleCalendar(
              secrets: secrets,
              googleClient: keys,
              client: client,
            )..start(),
          ),
          BlocProvider(
            create: (_) => GoogleTasks(
              secrets: const _Secrets(null),
              googleClient: keys,
              client: client,
            ),
          ),
        ],
        child: MaterialApp(
          theme: ThemeData(
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF2F5FD0),
              brightness: brightness,
            ),
            fontFamily: Platform.environment['BILDER'] == null
                ? null
                : 'Comfortaa',
          ),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(text)),
            child: RepaintBoundary(key: frame, child: child),
          ),
          home: Scaffold(
            body: DayView(
              now: () => at(hour, 40),
              onTasks: () => lists++,
              onSheet: () => sheets++,
              recent: [
                for (final name in ['Mathe', 'Statistik', 'Ideen'])
                  Card(child: Center(child: Text(name))),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(seconds: 1));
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

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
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

  testWidgets('zeigt Termine, Aufgaben und Wetter des Tages', (tester) async {
    await open(tester);
    expect(find.text('Guten Morgen'), findsOneWidget);
    expect(find.text('„Lerngruppe“ noch bis 11:30'), findsOneWidget);
    expect(find.text('Geburtstag Oma'), findsOneWidget);
    expect(find.text('Hörsaal 3'), findsOneWidget);
    expect(find.text('Prüfung'), findsNothing);
    expect(find.text('Übungsblatt abgeben'), findsOneWidget);
    expect(find.text('Ab 15 Uhr Regen.'), findsOneWidget);
    // What has no date waits on the page with all tasks.
    expect(find.text('Ladekabel suchen'), findsNothing);
    await picture(tester, 'tag_breit');
    await tester.tap(find.text('Tagesnotiz'));
    await tester.ensureVisible(find.text('Alle ansehen, 1 mehr'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Alle ansehen, 1 mehr'));
    expect((sheets, lists), (1, 1));
  });

  testWidgets('ein anderer Tag gilt für Wetter und Kalender', (tester) async {
    await open(tester);
    await tester.tap(find.text('12°'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Prüfung'), findsOneWidget);
    expect(find.text('Lerngruppe'), findsNothing);
    expect(find.text('nachts 3°'), findsOneWidget);
    await picture(tester, 'tag_morgen');
  });

  testWidgets('eine Stunde lässt sich antippen und wieder lösen', (
    tester,
  ) async {
    await open(tester);
    final chart = find.byWidgetPredicate(
      (e) => e is Semantics && (e.properties.label ?? '').contains('15 Uhr'),
    );
    final box = tester.getRect(chart);
    final spot = Offset(box.left + box.width * 16 / 23, box.center.dy);
    await tester.tapAt(spot);
    await tester.pump();
    expect(find.text('16 Uhr, Regen'), findsOneWidget);
    expect(find.text('Regen 61 %, Wind 16 km/h'), findsOneWidget);
    await picture(tester, 'tag_stunde');
    await tester.tapAt(spot);
    await tester.pump();
    expect(find.text('Ab 15 Uhr Regen.'), findsOneWidget);
  });

  testWidgets('die Felder lassen sich ordnen und ausblenden', (tester) async {
    await open(tester);
    expect(find.text('Fristen'), findsNothing);
    final settings = tester.element(find.byType(DayView)).read<SettingsCubit>();
    await settings.changeKit(
      (kit) => kit.copyWith(dayParts: ['deadlines', 'tasks', '-weather', 'x']),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(WeatherPanel), findsNothing);
    expect(find.text('Fristen'), findsOneWidget);
    expect(find.text('Tag'), findsOneWidget);
    expect(DayPart.plan(settings.state.kit).map((e) => e.$1), [
      DayPart.deadlines,
      DayPart.tasks,
      DayPart.weather,
      DayPart.calendar,
      DayPart.recent,
      DayPart.favorites,
      DayPart.cards,
      DayPart.habits,
      DayPart.diary,
    ]);
    await picture(tester, 'tag_geordnet');
    await tester.scrollUntilVisible(
      find.text('Tagesseite ordnen'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Tagesseite ordnen'));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Wie am Anfang'));
    await tester.pump(const Duration(seconds: 1));
    expect(settings.state.kit.dayParts, isEmpty);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('erklärt sich ohne Google und ohne Ort', (tester) async {
    await open(tester, google: false, place: false);
    expect(find.text('Mit Google verbinden'), findsOneWidget);
    await picture(tester, 'tag_leer');
    await tester.tap(find.text('Ort wählen'));
    await tester.pump(const Duration(seconds: 1));
    await tester.enterText(find.byType(TextField).last, 'Kiel');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.widgetWithText(ListTile, 'Kiel'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Ab 15 Uhr Regen.'), findsOneWidget);
  });

  testWidgets('passt auf schmale Fenster und zu großer Schrift', (
    tester,
  ) async {
    await open(tester, size: const Size(500, 2200));
    await picture(tester, 'tag_schmal');
    expect(tester.takeException(), isNull);
    await open(
      tester,
      size: const Size(400, 2600),
      text: 1.6,
      brightness: Brightness.light,
    );
    await picture(tester, 'tag_gross');
    expect(tester.takeException(), isNull);
  });

  testWidgets('der Himmel folgt der Uhrzeit und lässt sich abschalten', (
    tester,
  ) async {
    for (final hour in [2, 7, 13, 16, 19]) {
      await open(tester, hour: hour);
      expect(find.byType(LivingSky), findsOneWidget);
      await picture(tester, 'himmel_$hour');
    }
    for (final day in ['9°', '1°', '17°']) {
      await tester.tap(find.text(day).first);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      await picture(tester, 'himmel_tag_$day');
    }
    await open(tester, effects: false);
    expect(find.byType(LivingSky), findsNothing);
    expect(find.text('Guten Morgen'), findsOneWidget);
  });

  test('sagt, wie lange es noch dauert', () {
    expect(untilText(const Duration(minutes: 1)), 'in 1 Minute');
    expect(untilText(const Duration(minutes: 25)), 'in 25 Minuten');
    expect(untilText(const Duration(minutes: 130)), 'in 2 Stunden');
  });
}

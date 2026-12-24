import 'dart:convert';

import 'package:butterfly/services/weather.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/weather.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  var now = DateTime(2027, 3, 1, 9, 30);
  const place = WeatherPlace('Kiel', 'Schleswig-Holstein', 54.32133, 10.13489);
  var offline = false;
  final asked = <Uri>[];

  Weather weather() {
    final result = Weather(
      now: () => now,
      client: MockClient((request) async {
        asked.add(request.url);
        if (offline) throw http.ClientException('kein Netz');
        final body = request.url.host.startsWith('geocoding')
            ? {
                if (request.url.queryParameters['name'] == 'Kiel')
                  'results': [
                    {
                      'name': 'Kiel',
                      'admin1': 'Schleswig-Holstein',
                      'country': 'Deutschland',
                      'latitude': 54.32133,
                      'longitude': 10.13489,
                    },
                  ],
              }
            : forecastJson(now);
        return http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
      }),
    );
    addTearDown(result.close);
    return result;
  }

  setUp(() {
    offline = false;
    asked.clear();
    SharedPreferences.setMockInitialValues({});
  });

  test('ohne Ort wird nichts gefragt', () async {
    final cubit = weather();
    await cubit.start();
    await cubit.refresh();
    expect(asked, isEmpty);
  });

  test('sucht Orte und zeigt jede Stunde', () async {
    final cubit = weather();
    expect(await cubit.search('Nirgendwo'), isEmpty);
    final found = (await cubit.search('Kiel')).single;
    expect(found.region, 'Schleswig-Holstein, Deutschland');
    await cubit.choose(found);
    // The exact place is nobody's business.
    expect(asked.last.queryParameters['latitude'], '54.32');
    final forecast = cubit.state.forecast!;
    expect(forecast.hoursOf(now), hasLength(24));
    expect(forecast.days, hasLength(Weather.days));
    expect(forecast.hint(now), 'Ab 15 Uhr Regen.');
    expect(forecast.hint(DateTime(2027, 3, 1, 16)), 'Regen bis etwa 19 Uhr.');
    expect(forecast.hint(DateTime(2027, 3, 1, 20)), 'Es bleibt trocken.');
    expect(forecast.dayAt(now)!.sunrise, DateTime(2027, 3, 1, 6, 42));
  });

  test('ohne Netz bleibt der letzte Stand, auch nach einem Neustart', () async {
    await weather().choose(place);
    offline = true;
    final again = weather();
    await again.start();
    expect(again.state.place!.name, 'Kiel');
    expect(again.state.forecast!.hoursOf(now), hasLength(24));
    expect(again.state.message, contains('nicht erreichbar'));
    // Asks again soon, not only after the usual half hour.
    addTearDown(() => now = DateTime(2027, 3, 1, 9, 30));
    const usual = Duration(minutes: 30);
    final before = asked.length;
    await again.refresh(usual);
    expect(asked, hasLength(before));
    now = now.add(const Duration(minutes: 3));
    offline = false;
    await again.refresh(usual);
    expect(again.state.message, isNull);
    now = now.add(const Duration(minutes: 3));
    await again.refresh(usual);
    expect(asked, hasLength(before + 1));
    await again.choose(null);
    expect(again.state.place, isNull);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys(), isEmpty);
  });

  test('fehlende Werte am Ende stören nicht', () {
    final json = jsonDecode(jsonEncode(forecastJson(now)));
    for (final list in (json['hourly'] as Map).values) {
      if (list.first is! String) list[list.length - 1] = null;
    }
    (json['daily']['temperature_2m_max'] as List).last = null;
    final forecast = Forecast.fromJson(json as Map<String, dynamic>);
    expect(forecast.hours, hasLength(24 * 7 - 1));
    expect(forecast.days, hasLength(6));
  });

  test('die Uhr geht nach dem Ort', () {
    const forecast = Forecast([], [], offset: Duration(hours: 9));
    expect(
      forecast.clock(DateTime.utc(2027, 3, 1, 20)),
      DateTime(2027, 3, 2, 5),
    );
  });

  /// One answer for all services, each with its own shift in temperature.
  Map<String, dynamic> several(Map<WeatherSource, double> shifts) {
    final one = jsonDecode(jsonEncode(forecastJson(now))) as Map;
    Map<String, dynamic> spread(String part) => {
      'time': one[part]['time'],
      for (final MapEntry(key: source, value: shift) in shifts.entries)
        for (final MapEntry(:key, :value) in (one[part] as Map).entries)
          if (key != 'time')
            '${key}_${source.model}': key.toString().startsWith('temperature')
                ? [for (final e in value) e + shift]
                : key == 'precipitation_probability' && source == .france
                ? [for (final _ in value) null]
                : value,
    };
    return {
      'utc_offset_seconds': one['utc_offset_seconds'],
      'hourly': spread('hourly'),
      'daily': spread('daily'),
    };
  }

  test('bildet den Durchschnitt aus mehreren Diensten', () {
    final forecast = Forecast.fromJson(
      several({.dwd: 0, .ecmwf: 1, .france: 2}),
    );
    final alone = Forecast.fromJson(forecastJson(now));
    expect(forecast.parts.keys, [
      WeatherSource.dwd,
      WeatherSource.ecmwf,
      WeatherSource.france,
    ]);
    final hour = forecast.hourAt(now)!, own = alone.hourAt(now)!;
    expect(hour.temperature, closeTo(own.temperature + 1, .001));
    expect(hour.range!.$1, closeTo(own.temperature, .001));
    expect(hour.range!.$2, closeTo(own.temperature + 2, .001));
    // Who gives no number for the rain does not pull it down.
    expect(hour.chance, own.chance);
    expect(forecast.dayAt(now)!.high, closeTo(15, .001));
    expect(forecast.days, hasLength(7));
    expect(forecast.doubt(now), isNull);
  });

  test('sagt es, wenn die Dienste auseinanderliegen', () {
    final json = several({.dwd: 0, .ecmwf: 1, .noaa: 6});
    (json['hourly'] as Map)['weather_code_gfs_seamless'] = List.filled(168, 0);
    final forecast = Forecast.fromJson(json);
    expect(
      forecast.doubt(now),
      'Tagsüber sind 14° bis 20° möglich. '
      '2 von 3 Diensten erwarten Regen oder Schnee.',
    );
    // Two of three say rain, so it is rain.
    expect(forecast.hourAt(DateTime(2027, 3, 1, 16))!.sky, Sky.rain);
  });

  test('ein Dienst, der nur ein paar Tage weit sieht, stört nicht', () {
    final json = several({.dwd: 0, .france: 4});
    final hourly = json['hourly'] as Map, daily = json['daily'] as Map;
    (hourly['temperature_2m_meteofrance_seamless'] as List).fillRange(
      48,
      168,
      null,
    );
    for (final name in ['min', 'max']) {
      (daily['temperature_2m_${name}_meteofrance_seamless'] as List).fillRange(
        2,
        7,
        null,
      );
    }
    final forecast = Forecast.fromJson(json);
    expect(forecast.hours, hasLength(168));
    expect(forecast.days.first.high, 16);
    expect(forecast.days.last.high, 13);
  });

  test('die gewählte Quelle bleibt', () async {
    SharedPreferences.setMockInitialValues({
      'weather_place': jsonEncode(place.toJson()),
      'weather_answer': jsonEncode(several({.dwd: 0, .ecmwf: 2})),
    });
    offline = true;
    final cubit = weather();
    await cubit.start();
    expect(cubit.state.forecast!.dayAt(now)!.high, 15);
    await cubit.prefer(.ecmwf);
    expect(cubit.state.forecast!.dayAt(now)!.high, 16);
    final again = weather();
    await again.start();
    expect(again.state.source, WeatherSource.ecmwf);
    expect(again.state.forecast!.dayAt(now)!.high, 16);
  });

  test('findet Stadtteile und die richtige Postleitzahl', () async {
    final cubit = Weather(
      client: MockClient((request) async {
        final body = switch (request.url.queryParameters['name']) {
          'Altona' => [
            for (final (land, lat) in [('Hamburg', 53.5), ('New York', 44.8)])
              {
                'name': 'Altona',
                'admin1': land,
                'country': 'X',
                'latitude': lat,
                'longitude': 1,
              },
          ],
          '10115' => [
            {
              'name': 'New York City',
              'postcodes': ['10001'],
              'latitude': 1,
              'longitude': 1,
            },
          ],
          _ => null,
        };
        return http.Response(jsonEncode({'results': ?body}), 200);
      }),
    );
    addTearDown(cubit.close);
    final found = await cubit.search('Hamburg Altona');
    expect(found.single.latitude, 53.5);
    expect(await cubit.search('10115'), isEmpty);
  });
}

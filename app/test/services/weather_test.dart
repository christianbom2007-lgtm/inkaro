import 'dart:convert';

import 'package:butterfly/services/weather.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/weather.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final now = DateTime(2027, 3, 1, 9, 30);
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
}

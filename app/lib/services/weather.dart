import 'dart:async';
import 'dart:convert';

import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/task_text.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:http/http.dart' as http;
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum Sky {
  clear('klar'),
  fair('leicht bewölkt'),
  cloudy('bedeckt'),
  fog('Nebel'),
  rain('Regen'),
  snow('Schnee'),
  storm('Gewitter');

  final String label;
  const Sky(this.label);

  /// The numbers of the World Meteorological Organization.
  static Sky of(int code) => switch (code) {
    0 || 1 => clear,
    2 => fair,
    3 => cloudy,
    45 || 48 => fog,
    >= 71 && <= 77 || 85 || 86 => snow,
    >= 95 => storm,
    >= 51 => rain,
    _ => cloudy,
  };

  bool get isWet => this == rain || this == snow || this == storm;

  IconData icon({bool day = true}) => switch (this) {
    clear => day ? PhosphorIconsLight.sun : PhosphorIconsLight.moonStars,
    fair => day ? PhosphorIconsLight.cloudSun : PhosphorIconsLight.cloudMoon,
    cloudy => PhosphorIconsLight.cloud,
    fog => PhosphorIconsLight.cloudFog,
    rain => PhosphorIconsLight.cloudRain,
    snow => PhosphorIconsLight.cloudSnow,
    storm => PhosphorIconsLight.cloudLightning,
  };
}

class WeatherPlace {
  final String name, region;
  final double latitude, longitude;
  const WeatherPlace(this.name, this.region, this.latitude, this.longitude);

  WeatherPlace.fromJson(Map<String, dynamic> json)
    : name = json['name'] as String,
      region =
          json['region'] as String? ??
          [json['admin1'], json['country']].whereType<String>().join(', '),
      latitude = (json['latitude'] as num).toDouble(),
      longitude = (json['longitude'] as num).toDouble();

  Map<String, dynamic> toJson() => {
    'name': name,
    'region': region,
    'latitude': latitude,
    'longitude': longitude,
  };
}

/// All times are those of the clocks at the place itself.
class WeatherHour {
  final DateTime time;
  final double temperature, wind;

  /// How likely it gets wet, in percent.
  final int chance;
  final Sky sky;
  final bool day;
  const WeatherHour({
    required this.time,
    required this.temperature,
    required this.chance,
    required this.sky,
    this.wind = 0,
    this.day = true,
  });
}

class WeatherDay {
  final DateTime day;
  final double low, high;
  final Sky sky;
  final DateTime? sunrise, sunset;
  const WeatherDay({
    required this.day,
    required this.low,
    required this.high,
    required this.sky,
    this.sunrise,
    this.sunset,
  });
}

class Forecast {
  final List<WeatherHour> hours;
  final List<WeatherDay> days;

  /// How far the clocks at the place are ahead of the world time.
  final Duration? offset;
  const Forecast(this.hours, this.days, {this.offset});

  /// What the clocks at the place show.
  DateTime clock(DateTime now) {
    final offset = this.offset;
    if (offset == null) return now;
    final there = now.toUtc().add(offset);
    return DateTime(
      there.year,
      there.month,
      there.day,
      there.hour,
      there.minute,
    );
  }

  factory Forecast.fromJson(Map<String, dynamic> json) {
    List<T?> column<T>(String part, String name) =>
        ((json[part] as Map)[name] as List).cast<T?>();
    final times = column<String>('hourly', 'time');
    final degrees = column<num>('hourly', 'temperature_2m');
    final chances = column<num>('hourly', 'precipitation_probability');
    final codes = column<num>('hourly', 'weather_code');
    final winds = column<num>('hourly', 'wind_speed_10m');
    final light = column<num>('hourly', 'is_day');
    final days = column<String>('daily', 'time');
    final lows = column<num>('daily', 'temperature_2m_min');
    final highs = column<num>('daily', 'temperature_2m_max');
    final skies = column<num>('daily', 'weather_code');
    final up = column<String>('daily', 'sunrise');
    final down = column<String>('daily', 'sunset');
    return Forecast(
      [
        for (final (i, time) in times.indexed)
          // The last hours can still be missing.
          if (degrees[i] case final degree?)
            WeatherHour(
              time: DateTime.parse(time!),
              temperature: degree.toDouble(),
              chance: chances[i]?.round() ?? 0,
              sky: Sky.of(codes[i]?.toInt() ?? 3),
              wind: winds[i]?.toDouble() ?? 0,
              day: light[i] != 0,
            ),
      ],
      [
        for (final (i, day) in days.indexed)
          if ((lows[i], highs[i]) case (final low?, final high?))
            WeatherDay(
              day: DateTime.parse(day!),
              low: low.toDouble(),
              high: high.toDouble(),
              sky: Sky.of(skies[i]?.toInt() ?? 3),
              sunrise: DateTime.tryParse(up[i] ?? ''),
              sunset: DateTime.tryParse(down[i] ?? ''),
            ),
      ],
      offset: switch (json['utc_offset_seconds']) {
        final num seconds => Duration(seconds: seconds.toInt()),
        _ => null,
      },
    );
  }

  List<WeatherHour> hoursOf(DateTime day) =>
      hours.where((e) => dayOf(e.time) == dayOf(day)).toList();

  WeatherDay? dayAt(DateTime day) =>
      days.where((e) => e.day == dayOf(day)).firstOrNull;

  WeatherHour? hourAt(DateTime time) => hours
      .where((e) => dayOf(e.time) == dayOf(time) && e.time.hour == time.hour)
      .firstOrNull;

  /// The next change that decides about the umbrella, for the rest of today.
  String? hint(DateTime now) {
    final rest = hoursOf(now).where((e) => e.time.hour >= now.hour).toList();
    if (rest.isEmpty) return null;
    bool wet(WeatherHour e) => e.sky.isWet && e.chance >= 40;
    final change = rest.where((e) => wet(e) != wet(rest.first)).firstOrNull;
    if (wet(rest.first)) {
      final what = rest.first.sky.label;
      return change == null
          ? '$what bis in die Nacht.'
          : '$what bis etwa ${change.time.hour} Uhr.';
    }
    return change == null
        ? 'Es bleibt trocken.'
        : 'Ab ${change.time.hour} Uhr ${change.sky.label}.';
  }
}

class WeatherState {
  final WeatherPlace? place;
  final Forecast? forecast;
  final bool loading;
  final String? message;
  const WeatherState({
    this.place,
    this.forecast,
    this.loading = false,
    this.message,
  });
}

/// The weather at a place that was chosen by hand. The app never asks where
/// the device is, and asks for the weather only while somebody looks at it.
class Weather extends Cubit<WeatherState> {
  static const _place = 'weather_place', _answer = 'weather_answer';
  static const days = 7;

  final http.Client client;
  final DateTime Function() now;
  DateTime? _asked;
  Future<void>? _loading;

  Weather({required this.client, this.now = DateTime.now})
    : super(const WeatherState());

  Future<void> start() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final place = prefs.getString(_place);
      if (place == null || isClosed) return;
      Forecast? forecast;
      try {
        // Yesterday's answer still knows something about today.
        forecast = Forecast.fromJson(
          jsonDecode(prefs.getString(_answer)!) as Map<String, dynamic>,
        );
      } catch (_) {
        // Nothing there yet.
      }
      emit(
        WeatherState(
          place: WeatherPlace.fromJson(
            jsonDecode(place) as Map<String, dynamic>,
          ),
          forecast: forecast,
        ),
      );
      await refresh();
    } catch (error, stackTrace) {
      talker.warning('Wetter', error, stackTrace);
    }
  }

  Future<Map<String, dynamic>> _ask(Uri uri) async {
    final response = await client.get(uri).timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) {
      throw http.ClientException('Antwort ${response.statusCode}', uri);
    }
    return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
  }

  Future<List<WeatherPlace>> search(String name) async {
    final json = await _ask(
      Uri.https('geocoding-api.open-meteo.com', '/v1/search', {
        'name': name,
        'count': '6',
        'language': 'de',
        'format': 'json',
      }),
    );
    return [
      for (final e in json['results'] as List? ?? const [])
        WeatherPlace.fromJson(e as Map<String, dynamic>),
    ];
  }

  Future<void> choose(WeatherPlace? place) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_answer);
    place == null
        ? await prefs.remove(_place)
        : await prefs.setString(_place, jsonEncode(place.toJson()));
    _asked = null;
    if (isClosed) return;
    emit(WeatherState(place: place));
    // An answer for the last place may still be on its way.
    await _loading;
    await refresh();
  }

  Future<void> refresh([Duration age = Duration.zero]) async {
    final asked = _asked;
    if (state.place == null) return;
    if (asked != null && now().difference(asked).abs() < age) return;
    await (_loading ??= _load().whenComplete(() => _loading = null));
  }

  Future<void> _load() async {
    final place = state.place!;
    _asked = now();
    emit(WeatherState(place: place, forecast: state.forecast, loading: true));
    try {
      final json = await _ask(
        Uri.https('api.open-meteo.com', '/v1/forecast', {
          // Two digits are about a kilometre. Nobody needs to know more.
          'latitude': place.latitude.toStringAsFixed(2),
          'longitude': place.longitude.toStringAsFixed(2),
          'hourly':
              'temperature_2m,precipitation_probability,weather_code,'
              'wind_speed_10m,is_day',
          'daily':
              'weather_code,temperature_2m_max,temperature_2m_min,'
              'sunrise,sunset',
          'timezone': 'auto',
          'forecast_days': '$days',
        }),
      );
      final forecast = Forecast.fromJson(json);
      if (isClosed || state.place != place) return;
      emit(WeatherState(place: place, forecast: forecast));
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _answer,
        jsonEncode({
          for (final key in ['hourly', 'daily', 'utc_offset_seconds'])
            key: json[key],
        }),
      );
    } catch (error, stackTrace) {
      talker.warning('Wetter', error, stackTrace);
      if (isClosed || state.place != place) return;
      emit(
        WeatherState(
          place: place,
          forecast: state.forecast,
          message: 'Das Wetter ist gerade nicht erreichbar.',
        ),
      );
    }
  }
}

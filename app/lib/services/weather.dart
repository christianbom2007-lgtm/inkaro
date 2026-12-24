import 'dart:async';
import 'dart:convert';

import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/task_text.dart';
import 'package:collection/collection.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:http/http.dart' as http;
import 'package:butterfly/widgets/symbol.dart';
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

/// The weather services whose forecasts are compared. Open-Meteo hands them out
/// under the names in [model].
enum WeatherSource {
  dwd('Deutscher Wetterdienst', 'icon_seamless'),
  ecmwf('Europäisches Zentrum (ECMWF)', 'ecmwf_ifs025'),
  france('Météo-France', 'meteofrance_seamless'),
  noaa('NOAA, USA', 'gfs_seamless');

  final String label, model;
  const WeatherSource(this.label, this.model);
}

class WeatherPlace {
  final String name, region;
  final double latitude, longitude;
  const WeatherPlace(this.name, this.region, this.latitude, this.longitude);

  WeatherPlace.fromJson(Map<String, dynamic> json)
    : name = json['name'] as String,
      region =
          json['region'] as String? ??
          [
            // A part of a town says little without the town.
            if (json['feature_code'] == 'PPLX') json['admin3'],
            json['admin1'],
            json['country'],
          ].whereType<String>().join(', '),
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

  /// Null if the service gives no number for it.
  final int? known;
  final Sky sky;
  final bool day;

  /// What the coolest and the warmest of several services expect.
  final (double, double)? range;
  const WeatherHour({
    required this.time,
    required this.temperature,
    required this.chance,
    required this.sky,
    this.wind = 0,
    this.day = true,
    this.range,
    this.known,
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

  /// The forecasts of the single services this one was made from.
  final Map<WeatherSource, Forecast> parts;
  const Forecast(this.hours, this.days, {this.offset, this.parts = const {}});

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
    final parts = <WeatherSource, Forecast>{};
    for (final source in WeatherSource.values) {
      if ((json['hourly'] as Map)['temperature_2m_${source.model}'] == null) {
        continue;
      }
      final part = Forecast._of(json, '_${source.model}');
      if (part.hours.isNotEmpty && part.days.isNotEmpty) parts[source] = part;
    }
    return parts.isEmpty ? Forecast._of(json, '') : Forecast.average(parts);
  }

  /// Temperature, rain and wind in the middle of all, and the sky that most of
  /// them expect. When they are split, the first one decides, because the
  /// services are sorted by how closely they look at this part of the world.
  factory Forecast.average(Map<WeatherSource, Forecast> parts) {
    double mean(Iterable<double> values) => values.sum / values.length;
    Sky most(List<Sky> skies) {
      final wet = skies.where((e) => e.isWet).length * 2 > skies.length;
      final left = skies.where((e) => e.isWet == wet).toList();
      final count = groupBy(left, (e) => e).values;
      final top = count.map((e) => e.length).max;
      return count.firstWhere((e) => e.length == top).first;
    }

    final hours = groupBy(parts.values.expand((e) => e.hours), (e) => e.time);
    final days = groupBy(parts.values.expand((e) => e.days), (e) => e.day);
    return Forecast(
      [
        for (final time in hours.keys.sorted((a, b) => a.compareTo(b)))
          if (hours[time] case final all?)
            WeatherHour(
              time: time,
              temperature: mean(all.map((e) => e.temperature)),
              // Not every service says how likely the rain is.
              chance: switch (all.map((e) => e.known).nonNulls.toList()) {
                [] =>
                  (100 * all.where((e) => e.sky.isWet).length / all.length)
                      .round(),
                final known => known.average.round(),
              },
              sky: most([for (final e in all) e.sky]),
              wind: mean(all.map((e) => e.wind)),
              day: all.first.day,
              range: (
                all.map((e) => e.temperature).min,
                all.map((e) => e.temperature).max,
              ),
            ),
      ],
      [
        for (final day in days.keys.sorted((a, b) => a.compareTo(b)))
          if (days[day] case final all?)
            WeatherDay(
              day: day,
              low: mean(all.map((e) => e.low)),
              high: mean(all.map((e) => e.high)),
              sky: most([for (final e in all) e.sky]),
              sunrise: all.map((e) => e.sunrise).nonNulls.firstOrNull,
              sunset: all.map((e) => e.sunset).nonNulls.firstOrNull,
            ),
      ],
      offset: parts.values.first.offset,
      parts: parts,
    );
  }

  factory Forecast._of(Map<String, dynamic> json, String ending) {
    List<T?> column<T>(String part, String name) {
      final columns = json[part] as Map;
      final values = columns['$name$ending'] ?? columns[name];
      return values is List
          ? values.cast<T?>()
          : List.filled((columns['time'] as List).length, null);
    }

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
              known: chances[i]?.round(),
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

  /// Says when the services expect different things for [day].
  String? doubt(DateTime day) {
    final all = [
      for (final part in parts.values)
        if (part.dayAt(day) case final e?) (e, part.hoursOf(day)),
    ];
    if (all.length < 2) return null;
    final highs = [for (final (e, _) in all) e.high];
    final low = highs.min.round(), high = highs.max.round();
    // A single wet hour is a shower that anybody can miss.
    final wet = all
        .where((e) => e.$2.where((hour) => hour.sky.isWet).length >= 2)
        .length;
    final dry = all.where((e) => e.$2.every((hour) => !hour.sky.isWet)).length;
    final hints = [
      if (high - low >= 4) 'Tagsüber sind $low° bis $high° möglich.',
      if (wet > 0 && dry > 0 && wet < all.length)
        '$wet von ${all.length} Diensten erwarten Regen oder Schnee.',
    ];
    return hints.isEmpty ? null : hints.join(' ');
  }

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
  final bool loading;
  final String? message;

  /// Null for the average of all services.
  final WeatherSource? source;
  final Forecast? _all;
  const WeatherState({
    this.place,
    this._all,
    this.loading = false,
    this.message,
    this.source,
  });

  /// The forecast of the chosen service, or the average as long as it has none
  /// for this place.
  Forecast? get forecast => _all?.parts[source] ?? _all;
  Forecast? get average => _all;
}

/// The weather at a place that was chosen by hand. The app never asks where
/// the device is, and asks for the weather only while somebody looks at it.
class Weather extends Cubit<WeatherState> {
  static const _place = 'weather_place',
      _answer = 'weather_answer',
      _source = 'weather_source';
  static const days = 7;
  static const _retry = Duration(minutes: 2);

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
          all: forecast,
          source: WeatherSource.values.asNameMap()[prefs.getString(_source)],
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
    Future<List<Map<String, dynamic>>> ask(String word, int count) async {
      final json = await _ask(
        Uri.https('geocoding-api.open-meteo.com', '/v1/search', {
          'name': word,
          'count': '$count',
          'language': 'de',
          'format': 'json',
        }),
      );
      return (json['results'] as List? ?? const []).cast();
    }

    final digits = RegExp(r'^\d+$').hasMatch(name);
    var found = await ask(name, digits ? 30 : 6);
    if (digits) {
      // For a number, similar numbers from all over the world come back too.
      found = [
        for (final e in found)
          if ((e['postcodes'] as List? ?? const []).contains(name)) e,
      ];
    }
    final words = name.split(RegExp(r'[\s,]+')).where((e) => e.isNotEmpty);
    if (found.isEmpty && words.length > 1) {
      // "Kiel Gaarden" is only known as "Gaarden", which lies in Kiel.
      final places = await ask(words.last, 30);
      found = [
        for (final e in places)
          if (words
              .take(words.length - 1)
              .every(
                (word) => [
                  for (var i = 1; i <= 4; i++) e['admin$i'],
                  e['country'],
                ].join(' ').toLowerCase().contains(word.toLowerCase()),
              ))
            e,
      ];
    }
    return found.take(6).map(WeatherPlace.fromJson).toList();
  }

  Future<void> prefer(WeatherSource? source) async {
    emit(
      WeatherState(
        place: state.place,
        all: state.average,
        loading: state.loading,
        message: state.message,
        source: source,
      ),
    );
    final prefs = await SharedPreferences.getInstance();
    source == null
        ? await prefs.remove(_source)
        : await prefs.setString(_source, source.name);
  }

  Future<void> choose(WeatherPlace? place) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_answer);
    place == null
        ? await prefs.remove(_place)
        : await prefs.setString(_place, jsonEncode(place.toJson()));
    _asked = null;
    if (isClosed) return;
    emit(WeatherState(place: place, source: state.source));
    // An answer for the last place may still be on its way.
    await _loading;
    await refresh();
  }

  Future<void> refresh([Duration age = Duration.zero]) async {
    final asked = _asked;
    if (state.place == null) return;
    // After a hiccup the next try comes soon.
    final wait = state.message == null || age < _retry ? age : _retry;
    if (asked != null && now().difference(asked).abs() < wait) return;
    await (_loading ??= _load().whenComplete(() => _loading = null));
  }

  Future<void> _load() async {
    final place = state.place!;
    _asked = now();
    emit(
      WeatherState(
        place: place,
        all: state.average,
        loading: true,
        source: state.source,
      ),
    );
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
          'models': WeatherSource.values.map((e) => e.model).join(','),
          'timezone': 'auto',
          'forecast_days': '$days',
        }),
      );
      final forecast = Forecast.fromJson(json);
      if (isClosed || state.place != place) return;
      emit(WeatherState(place: place, all: forecast, source: state.source));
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
          all: state.average,
          source: state.source,
          message: 'Das Wetter ist gerade nicht erreichbar.',
        ),
      );
    }
  }
}

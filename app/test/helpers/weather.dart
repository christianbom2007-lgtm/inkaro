import 'dart:math';

/// An answer like that of Open-Meteo: cold night, rain in the afternoon.
Map<String, Object> forecastJson(DateTime today) {
  String two(int n) => '$n'.padLeft(2, '0');
  String date(int ahead) {
    final day = DateTime(today.year, today.month, today.day + ahead);
    return '${day.year}-${two(day.month)}-${two(day.day)}';
  }

  final hours = [for (var i = 0; i < 24 * 7; i++) i];
  bool rains(int hour) => hour % 24 >= 15 && hour % 24 < 19;
  return {
    'utc_offset_seconds': today.timeZoneOffset.inSeconds,
    'hourly': {
      'time': [for (final i in hours) '${date(i ~/ 24)}T${two(i % 24)}:00'],
      'temperature_2m': [
        for (final i in hours) 9 - 5 * cos((i % 24 - 3) / 24 * 2 * pi),
      ],
      'precipitation_probability': [
        for (final i in hours) rains(i) ? 45 + i % 24 : 5,
      ],
      'weather_code': [
        for (final i in hours) rains(i) ? 61 : (i % 24 < 11 ? 0 : 2),
      ],
      'wind_speed_10m': [for (final i in hours) 8 + i % 24 / 2],
      'is_day': [for (final i in hours) i % 24 > 6 && i % 24 < 19 ? 1 : 0],
    },
    'daily': {
      'time': [for (var i = 0; i < 7; i++) date(i)],
      'weather_code': [61, 3, 0, 45, 71, 95, 2],
      'temperature_2m_min': [4, 3, 2, 1, -2, 5, 6],
      'temperature_2m_max': [14, 12, 15, 9, 1, 17, 13],
      'sunrise': [for (var i = 0; i < 7; i++) '${date(i)}T06:42'],
      'sunset': [for (var i = 0; i < 7; i++) '${date(i)}T18:55'],
    },
  };
}

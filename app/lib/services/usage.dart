import 'dart:async';
import 'dart:convert';

import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/models/kit.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Counts on this device which buttons are pressed, so that the ones that are
/// used come first and the others can go. Nothing of it is ever sent.
class Usage {
  static const _key = 'inkaro_nutzung', _max = 200;

  /// Four weeks, and not only one afternoon of them.
  static const waiting = Duration(days: 28), leastDays = 8;

  static DateTime Function() now = DateTime.now;
  static final counts = ValueNotifier<Map<String, int>>(const {});
  static DateTime? _since, _asked;
  static int _days = 0;
  static String _lastDay = '';

  static void load(SharedPreferences prefs) {
    Object? json;
    try {
      json = jsonDecode(prefs.getString(_key) ?? '');
    } catch (_) {}
    if (json is! Map) json = const {};
    DateTime? date(Object? value) =>
        value is String ? DateTime.tryParse(value) : null;
    _since = date(json['since']);
    _asked = date(json['asked']);
    _days = json['days'] is int ? json['days'] as int : 0;
    _lastDay = json['last'] is String ? json['last'] as String : '';
    counts.value = {
      if (json['counts'] case final Map map)
        for (final MapEntry(:key, :value) in map.entries)
          if (key is String && value is int && value > 0) key: value,
    };
  }

  static Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key,
      jsonEncode({
        'since': ?_since?.toIso8601String(),
        'asked': ?_asked?.toIso8601String(),
        'days': _days,
        'last': _lastDay,
        'counts': counts.value,
      }),
    );
  }

  static void _today() {
    final time = now();
    _since ??= time;
    final day = '${time.year}-${time.month}-${time.day}';
    if (day == _lastDay) return;
    _lastDay = day;
    _days++;
  }

  static void press(String what) {
    _today();
    var next = {...counts.value, what: (counts.value[what] ?? 0) + 1};
    if (next.length > _max) {
      // What was pressed least is forgotten first.
      final kept = next.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      next = Map.fromEntries(kept.take(_max ~/ 2));
    }
    counts.value = next;
    unawaited(_save());
  }

  /// Counts the day, when a notebook is opened.
  static void open() {
    _today();
    unawaited(_save());
  }

  static String ofButton(TitleButton button) => 'titel:${button.name}';

  /// The buttons beside the title that nobody needed for weeks. Empty as long
  /// as it is too early to tell, or if the answer was no not long ago.
  static List<TitleButton> unused(ButterflySettings settings) {
    final since = _since, asked = _asked;
    if (since == null ||
        _days < leastDays ||
        now().difference(since) < waiting ||
        asked != null && now().difference(asked) < waiting * 3) {
      return const [];
    }
    return [
      for (final button in settings.titleButtons)
        if (button.isOn(settings) && counts.value[ofButton(button)] == null)
          button,
    ];
  }

  static void answered() {
    _asked = now();
    unawaited(_save());
  }
}

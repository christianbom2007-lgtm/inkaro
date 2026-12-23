import 'dart:async';
import 'dart:io' show HttpException;

import 'package:butterfly/models/own_event.dart';
import 'package:butterfly/services/drive_sync.dart';
import 'package:butterfly/services/google_api.dart';
import 'package:butterfly/services/google_auth.dart';
import 'package:butterfly/services/google_tasks.dart';
import 'package:butterfly/services/logger.dart';
import 'package:butterfly/services/task_text.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:http/http.dart' as http;
import 'package:notiz_sync/notiz_sync.dart';

class CalendarEvent {
  final String id, title, place, calendar;

  /// In the time of this device. The end is not part of the event any more.
  final DateTime start, end;
  final bool allDay;
  final Color? color;
  final Uri? link;

  /// The same for all days of a repeated event and on every device.
  final String key;

  /// Set if it belongs to this app and can be changed here.
  final OwnEvent? own;
  const CalendarEvent({
    required this.id,
    required this.title,
    required this.start,
    required this.end,
    this.place = '',
    this.calendar = '',
    this.allDay = false,
    this.color,
    this.link,
    this.key = '',
    this.own,
  });

  bool isOn(DateTime day) {
    final from = dayOf(day);
    final to = DateTime(from.year, from.month, from.day + 1);
    // Something without a duration still belongs to its day.
    return start.isBefore(to) &&
        (end.isAfter(from) || end == start && !start.isBefore(from));
  }

  bool isRunning(DateTime now) =>
      !allDay && !start.isAfter(now) && end.isAfter(now);
}

typedef _Calendar = ({String id, String name, Color? color});

/// Reads Google Calendar. This app never changes anything there.
class GoogleCalendarApi {
  final http.Client client;
  final GoogleToken token;
  const GoogleCalendarApi(this.client, this.token);

  Future<List<Map<String, dynamic>>> _all(
    List<String> path, [
    Map<String, String> query = const {},
  ]) => allPages(
    (page) => askGoogle(
      client,
      token,
      'Google Calendar',
      'GET',
      // Names of calendars contain "@" and "#".
      Uri(
        scheme: 'https',
        host: 'www.googleapis.com',
        pathSegments: ['calendar', 'v3', ...path],
        queryParameters: {...query, 'maxResults': '250', 'pageToken': ?page},
      ),
    ),
  );

  static Color? _color(Object? value) {
    final number = value is String && value.length == 7
        ? int.tryParse(value.substring(1), radix: 16)
        : null;
    return number == null ? null : Color(0xFF000000 | number);
  }

  /// The calendars that are ticked in Google Calendar.
  Future<List<_Calendar>> calendars() async => [
    for (final e in await _all(['users', 'me', 'calendarList']))
      if (e['selected'] == true || e['primary'] == true)
        (
          id: e['id'] as String,
          name: (e['summaryOverride'] ?? e['summary'] ?? '') as String,
          color: _color(e['backgroundColor']),
        ),
  ];

  Future<List<CalendarEvent>> events(
    _Calendar calendar,
    DateTime from,
    DateTime to,
  ) async {
    final found = await _all(
      ['calendars', calendar.id, 'events'],
      {
        'singleEvents': 'true',
        'orderBy': 'startTime',
        'timeMin': from.toUtc().toIso8601String(),
        'timeMax': to.toUtc().toIso8601String(),
      },
    );
    return [for (final json in found) ?_event(json, calendar)];
  }

  static CalendarEvent? _event(Map<String, dynamic> json, _Calendar calendar) {
    if (json['status'] == 'cancelled') return null;
    // Somebody who said no does not want to be reminded.
    final declined = (json['attendees'] as List? ?? const []).any(
      (e) => e['self'] == true && e['responseStatus'] == 'declined',
    );
    if (declined) return null;
    DateTime? time(String key) {
      final value = json[key] as Map<String, dynamic>?;
      return DateTime.tryParse(
        (value?['dateTime'] ?? value?['date'] ?? '') as String,
      )?.toLocal();
    }

    final start = time('start');
    if (start == null) return null;
    final title = (json['summary'] as String? ?? '').trim();
    return CalendarEvent(
      id: json['id'] as String,
      title: title.isEmpty ? 'Ohne Titel' : title,
      start: start,
      end: time('end') ?? start,
      allDay: (json['start'] as Map)['date'] != null,
      place: (json['location'] as String? ?? '').trim(),
      calendar: calendar.name,
      color: calendar.color,
      // Nothing but a web page is ever opened from an answer.
      key: 'google:${json['recurringEventId'] ?? json['id']}',
      link: switch (Uri.tryParse(json['htmlLink'] as String? ?? '')) {
        final link? when link.isScheme('https') => link,
        _ => null,
      },
    );
  }
}

class CalendarState {
  final bool connected, loading;

  /// Null as long as Google has not answered.
  final List<CalendarEvent>? events;
  final String? message;

  /// Only signing in again helps.
  final bool expired;

  /// Where the owner of the Google project can switch the calendar on.
  final Uri? switchOn;

  /// The time that [events] stands for.
  final DateTime? from, to;
  const CalendarState({
    this.connected = false,
    this.loading = false,
    this.events,
    this.message,
    this.expired = false,
    this.switchOn,
    this.from,
    this.to,
  });

  bool covers(DateTime first, DateTime last) =>
      from != null && !from!.isAfter(first) && !to!.isBefore(last);

  /// What is on [day], whole days first.
  List<CalendarEvent> on(DateTime day) =>
      (events ?? const []).where((e) => e.isOn(day)).toList()..sort((a, b) {
        if (a.allDay != b.allDay) return a.allDay ? -1 : 1;
        return a.start.compareTo(b.start);
      });
}

/// The events of the next days. Only asks while somebody looks at them, so it
/// costs nothing in the background.
class GoogleCalendar extends Cubit<CalendarState> {
  static const _token = 'calendar_token';

  /// Today and the days that the weather is known for.
  static const days = 7;

  final SecretStore secrets;
  final http.Client client;
  final GoogleClient Function() googleClient;
  final DateTime Function() now;

  GoogleCalendarApi? _api;
  Future<void>? _loading;
  DateTime? _asked;

  GoogleCalendar({
    required this.secrets,
    required this.client,
    required this.googleClient,
    this.now = DateTime.now,
  }) : super(const CalendarState());

  Future<void> start() async {
    try {
      final token = await secrets.read(_token);
      if (token == null || isClosed) return;
      _connect(GoogleAccount('', token));
      await refresh();
    } catch (error, stackTrace) {
      talker.warning('Google Kalender', error, stackTrace);
    }
  }

  Future<void> adopt(GoogleAccount account) async {
    await secrets.write(_token, account.refreshToken);
    _connect(account);
    unawaited(refresh());
  }

  Future<void> signOut() async {
    _api = null;
    _wanted = null;
    _asked = null;
    await secrets.write(_token, null);
    if (!isClosed) emit(const CalendarState());
  }

  void _connect(GoogleAccount account) {
    final auth = GoogleAuth(
      googleClient: googleClient(),
      client: client,
      access: GoogleAuth.calendarScope,
    );
    _api = GoogleCalendarApi(
      client,
      ({bool refresh = false}) => auth.token(account, refresh: refresh),
    );
    _asked = null;
    emit(const CalendarState(connected: true));
  }

  (DateTime, DateTime)? _wanted;

  /// Somebody looks at other days than the next ones. Asks for them unless
  /// they are there already.
  Future<void> show(DateTime from, DateTime to) async {
    _wanted = (from, to);
    if (_api == null || state.covers(from, to)) {
      return refresh(const Duration(minutes: 5));
    }
    // An answer that is on its way does not know these days.
    await _loading;
    if (_wanted != (from, to) || isClosed) return;
    if (!state.covers(from, to)) await refresh();
  }

  /// Today and the next days, and what somebody looks at beside them. Something
  /// far away is asked for alone, together with the days around it.
  (DateTime, DateTime) _span() {
    final today = dayOf(now());
    final end = DateTime(today.year, today.month, today.day + days);
    final wanted = _wanted;
    if (wanted == null) return (today, end);
    var (from, to) = wanted;
    from = DateTime(from.year, from.month, from.day - 7);
    to = DateTime(to.year, to.month, to.day + 7);
    if (from.isAfter(today)) from = today;
    if (to.isBefore(end)) to = end;
    return (from, to);
  }

  /// Asks Google again unless the last answer is younger than [age].
  Future<void> refresh([Duration age = Duration.zero]) async {
    final asked = _asked, time = now();
    if (_api == null) return;
    // A new day needs a new answer, however young the last one is.
    if (asked != null &&
        dayOf(asked) == dayOf(time) &&
        time.difference(asked).abs() < age) {
      return;
    }
    await (_loading ??= _load().whenComplete(() => _loading = null));
  }

  Future<void> _load() async {
    final api = _api!;
    _asked = now();
    final before = state.events;
    final (from, to) = _span();
    emit(
      CalendarState(
        connected: true,
        loading: true,
        events: before,
        from: state.from,
        to: state.to,
      ),
    );
    var events = before;
    String? message;
    var expired = false, failed = false;
    Uri? switchOn;
    try {
      final found = <CalendarEvent>[];
      final calendars = await api.calendars();
      var broken = 0;
      for (final calendar in calendars) {
        try {
          found.addAll(await api.events(calendar, from, to));
        } on RemoteUnavailableException {
          if (++broken == calendars.length) rethrow;
          message = 'Nicht alle Kalender ließen sich lesen.';
        }
      }
      // An invitation can be in two calendars.
      final seen = <(String, DateTime)>{};
      events = [
        for (final event in found)
          if (seen.add((event.id, event.start))) event,
      ];
    } on RemoteAuthException {
      expired = true;
      failed = true;
      message = 'Bitte melde dich für den Kalender neu an.';
    } catch (error, stackTrace) {
      talker.warning('Google Kalender', error, stackTrace);
      failed = true;
      if (error is GoogleApiOff) switchOn = error.page;
      message = error is HttpException
          ? error.message
          : 'Google Kalender ist gerade nicht erreichbar.';
    }
    if (isClosed || api != _api) return;
    emit(
      CalendarState(
        connected: true,
        events: events,
        message: message,
        expired: expired,
        switchOn: switchOn,
        // Without an answer the old events stand for the old time.
        from: failed ? state.from : from,
        to: failed ? state.to : to,
      ),
    );
  }
}

/// Signs in once for the calendar and, unless they are there already, for the
/// tasks. Returns what is still missing because its box was not ticked.
Future<String?> connectGoogle({
  required GoogleTasks tasks,
  required GoogleCalendar calendar,
  required Future<bool> Function(Uri url) open,
  Future<void>? cancelled,
}) async {
  final both = !tasks.state.connected;
  final account = await GoogleAuth(
    googleClient: calendar.googleClient(),
    client: calendar.client,
    access: [
      GoogleAuth.calendarScope,
      if (both) GoogleAuth.tasksScope,
    ].join(' '),
  ).signIn(open, cancelled: cancelled);
  final hasCalendar = account.granted.contains(GoogleAuth.calendarScope);
  final hasTasks = both && account.granted.contains(GoogleAuth.tasksScope);
  if (hasCalendar) await calendar.adopt(account);
  if (hasTasks) await tasks.adopt(account);
  if (!hasCalendar) {
    return 'Die Aufgaben sind verbunden. Beim Kalender fehlte das Häkchen.';
  }
  return both && !hasTasks
      ? 'Der Kalender ist verbunden. Bei den Aufgaben fehlte das Häkchen.'
      : null;
}
